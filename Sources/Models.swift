import Foundation

// MARK: - Status

enum TaskStatus: String, Codable {
    case queued, probing, running, paused, completed, failed

    var label: String {
        switch self {
        case .queued: return "Queued"
        case .probing: return "Connecting…"
        case .running: return "Downloading"
        case .paused: return "Paused"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }
}

// MARK: - Segment

struct Segment: Codable, Identifiable {
    var id: Int
    var start: Int64
    var end: Int64            // inclusive
    var received: Int64       // bytes already written for this segment

    var length: Int64 { max(0, end - start + 1) }
    var done: Bool { received >= length }
    var nextOffset: Int64 { start + received }

    var progress: Double {
        guard length > 0 else { return 0 }
        return min(1.0, Double(received) / Double(length))
    }
}

// MARK: - Download item

struct DownloadItem: Codable, Identifiable {
    var id: UUID = UUID()
    var urlString: String = ""
    var filename: String = ""
    var totalBytes: Int64 = 0
    var supportsRange: Bool = false
    var segments: [Segment] = []
    var status: TaskStatus = .queued
    var errorMessage: String?
    var headers: [String: String] = [:]
    var desiredSegments: Int = 8
    var createdAt: Date = Date()
    var finishedAt: Date?
    var mimeType: String?

    // مؤقتة — لا تُحفظ
    var speed: Double = 0            // bytes/sec
    var isPausedByUser: Bool = false

    var receivedBytes: Int64 {
        segments.reduce(0) { $0 + $1.received }
    }

    var progress: Double {
        if totalBytes > 0 { return min(1.0, Double(receivedBytes) / Double(totalBytes)) }
        if !segments.isEmpty {
            let total = segments.reduce(Int64(0)) { $0 + $1.length }
            guard total > 0 else { return 0 }
            return min(1.0, Double(receivedBytes) / Double(total))
        }
        return 0
    }

    var eta: Double? {
        guard speed > 1, totalBytes > 0 else { return nil }
        let remaining = Double(totalBytes - receivedBytes)
        guard remaining > 0 else { return 0 }
        return remaining / speed
    }

    enum CodingKeys: String, CodingKey {
        case id, urlString, filename, totalBytes, supportsRange, segments,
             status, errorMessage, headers, desiredSegments, createdAt,
             finishedAt, mimeType
    }
}

// MARK: - Settings

struct AppSettings: Codable {
    var maxConcurrentDownloads: Int = 3
    var defaultSegments: Int = 8
    var userAgent: String = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    var wifiOnly: Bool = false
    var autoRetry: Bool = true
    var maxRetries: Int = 3

    static let `default` = AppSettings()
}

// MARK: - Paths

enum Paths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var downloads: URL {
        let newDir = documents.appendingPathComponent("Downloads", isDirectory: true)
        let oldDir = documents.appendingPathComponent("ADM", isDirectory: true)
        if !FileManager.default.fileExists(atPath: newDir.path),
           FileManager.default.fileExists(atPath: oldDir.path) {
            try? FileManager.default.moveItem(at: oldDir, to: newDir)
        }
        try? FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true)
        return newDir
    }

    static var parts: URL {
        let u = downloads.appendingPathComponent(".parts", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static var stateFile: URL {
        let newFile = documents.appendingPathComponent(".adm-state.json")
        let oldFile = documents.appendingPathComponent("adm-state.json")
        if !FileManager.default.fileExists(atPath: newFile.path),
           FileManager.default.fileExists(atPath: oldFile.path) {
            try? FileManager.default.moveItem(at: oldFile, to: newFile)
        }
        return newFile
    }

    static func partFile(for id: UUID) -> URL {
        parts.appendingPathComponent("\(id.uuidString).part")
    }

    static func finalFile(named name: String) -> URL {
        var candidate = downloads.appendingPathComponent(name)
        var i = 1
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        while FileManager.default.fileExists(atPath: candidate.path) {
            let newName = ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)"
            candidate = downloads.appendingPathComponent(newName)
            i += 1
        }
        return candidate
    }
}

// MARK: - Store

final class Store {
    static func loadItems() -> [DownloadItem] {
        guard let data = try? Data(contentsOf: Paths.stateFile) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([DownloadItem].self, from: data)) ?? []
    }

    static func saveItems(_ items: [DownloadItem]) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        // لا نحفظ الحقول المؤقتة القابلة للتغيير
        let clean = items
        guard let data = try? enc.encode(clean) else { return }
        try? data.write(to: Paths.stateFile, options: .atomic)
    }

    static func loadSettings() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: "adm.settings"),
              let s = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return .default
        }
        return s
    }

    static func saveSettings(_ s: AppSettings) {
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: "adm.settings")
        }
    }
}

// MARK: - Formatters

enum Fmt {
    static func bytes(_ value: Int64) -> String {
        bytes(Double(value))
    }

    static func bytes(_ value: Double) -> String {
        var v = value
        let units = ["B", "KB", "MB", "GB", "TB"]
        var i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        return i == 0 ? "\(Int(v)) \(units[i])" : String(format: "%.1f %@", v, units[i])
    }

    static func speed(_ bps: Double) -> String {
        guard bps > 1 else { return "—" }
        return bytes(bps) + "/s"
    }

    static func percent(_ p: Double) -> String {
        String(format: "%.0f%%", max(0, min(1, p)) * 100)
    }

    static func etaText(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s > 0 else { return "—" }
        let t = Int(s)
        if t < 60 { return "\(t)s" }
        if t < 3600 { return String(format: "%dm %02ds", t / 60, t % 60) }
        return String(format: "%dh %02dm", t / 3600, (t % 3600) / 60)
    }

    static func sanitize(_ name: String) -> String {
        var n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        n = n.replacingOccurrences(of: "\"", with: "")
        n = n.replacingOccurrences(of: "/", with: "_")
        n = n.replacingOccurrences(of: ":", with: "-")
        n = n.replacingOccurrences(of: "\u{0000}", with: "")
        if n.isEmpty { n = "file-\(Int(Date().timeIntervalSince1970))" }
        if n.count > 180 { n = String(n.prefix(180)) }
        return n
    }

    static func filename(from url: URL) -> String {
        let last = url.lastPathComponent
        if !last.isEmpty { return sanitize(last) }
        return sanitize(url.host ?? "download")
    }
}
