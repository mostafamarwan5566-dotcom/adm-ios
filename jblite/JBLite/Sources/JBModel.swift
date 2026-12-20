import SwiftUI
import Foundation

struct Entry: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let isDir: Bool
    let size: UInt64
    let writable: Bool
    let mode: String
}

struct AppContainer: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let bundleID: String
}

final class JBModel: ObservableObject {
    @Published var connected = false
    @Published var log: [String] = []
    @Published var identity = ""
    @Published var granted: [String: Bool] = [:]

    init() {
        hd_set_logger { [weak self] line in
            let s = line ?? ""
            DispatchQueue.main.async { self?.log.append(s) }
        }
    }

    func connect() {
        let r = asDict(hd_connect())
        connected = r.bool("ok")
        let id = asDict(hd_identity())
        let os = id.str("os")
        let mach = id.str("machine")
        let uid = id["uid"] as? Int ?? -1
        identity = "\(mach) · iOS \(os) · uid \(uid)"
        log.append("connect: ok=\(connected) \(r.str("error"))")
    }

    func grant(_ path: String, kind: String) {
        if !connected { connect() }
        let r: [AnyHashable: Any]
        switch kind {
        case "photos": r = asDict(hd_photos_grant(path))
        case "fid":    r = asDict(hd_fid_grant(path))
        default:       r = asDict(hd_grant(path))
        }
        let ok = r.bool("ok")
        granted[path] = ok
        log.append("grant[\(kind)] \(path) -> \(ok) \(r.str("error"))")
    }

    func list(_ path: String) -> [Entry] {
        let r = asDict(hd_list(path))
        let raw = r["entries"] as? [[AnyHashable: Any]] ?? []
        return raw.map { e in
            Entry(name: e.str("name"),
                  path: e.str("path"),
                  isDir: e.bool("isDir") || e.bool("linkIsDir"),
                  size: UInt64(e["size"] as? Int ?? 0),
                  writable: e.bool("writable"),
                  mode: e.str("modeString"))
        }.sorted { a, b in
            if a.isDir != b.isDir { return a.isDir }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    func read(_ path: String, max: UInt64 = 2_000_000) -> Data? {
        let r = asDict(hd_read(path, 0, max))
        return r["data"] as? Data
    }

    func write(_ path: String, data: Data) -> Bool {
        do {
            try data.write(to: URL(fileURLWithPath: path))
            log.append("write ok: \(path) (\(data.count) B)")
            return true
        } catch {
            log.append("write failed: \(error.localizedDescription)")
            return false
        }
    }

    func delete(_ path: String) -> Bool {
        do {
            try FileManager.default.removeItem(atPath: path)
            log.append("delete ok: \(path)")
            return true
        } catch {
            log.append("delete failed: \(error.localizedDescription)")
            return false
        }
    }

    func mkdir(_ path: String) -> Bool {
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            return true
        } catch {
            log.append("mkdir failed: \(error.localizedDescription)")
            return false
        }
    }

    func appContainers() -> [AppContainer] {
        let base = "/private/var/mobile/Containers/Data/Application"
        let entries = list(base).filter { $0.isDir }
        var out: [AppContainer] = []
        for e in entries {
            let meta = e.path + "/.com.apple.mobile_container_manager.metadata.plist"
            var bundle = ""
            if let data = read(meta, max: 200_000),
               let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
               let pl = obj as? [String: Any],
               let id = pl["MCMMetadataIdentifier"] as? String {
                bundle = id
            }
            out.append(AppContainer(name: e.name, path: e.path, bundleID: bundle))
        }
        return out.sorted {
            let a = $0.bundleID.isEmpty ? $0.name : $0.bundleID
            let b = $1.bundleID.isEmpty ? $1.name : $1.bundleID
            return a < b
        }
    }
}

func asDict(_ v: Any?) -> [AnyHashable: Any] {
    v as? [AnyHashable: Any] ?? [:]
}

extension Dictionary where Key == AnyHashable {
    func str(_ k: String) -> String { self[k] as? String ?? "" }
    func bool(_ k: String) -> Bool { self[k] as? Bool ?? false }
}