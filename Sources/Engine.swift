import Foundation
import Combine
import Network

// MARK: - Engine

final class DownloadEngine: NSObject, ObservableObject {

    @Published private(set) var items: [DownloadItem] = []
    @Published var settings: AppSettings = Store.loadSettings()

    // Ø­Ø§Ù„Ø© Ù…Ø´ØªØ±ÙƒØ© Ø¨ÙŠÙ† Ø§Ù„Ù€ delegate queue ÙˆØ§Ù„Ù€ main
    private let lock = NSLock()
    private var receivedMap: [UUID: [Int: Int64]] = [:]
    private var fileHandles: [UUID: FileHandle] = [:]
    private var completedSegments: [UUID: Set<Int>] = [:]

    private struct Run {
        let itemID: UUID
        let segID: Int
        let segStart: Int64
    }
    private var runs: [Int: Run] = [:]

    private var session: URLSession!
    private var ticker: Timer?
    private var lastSample: [UUID: Int64] = [:]
    private var lastSave = Date.distantPast
    private let monitor = NWPathMonitor()
    private var isWiFi = true

    override init() {
        super.init()

        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .utility

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 60 * 60 * 24
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.waitsForConnectivity = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: q)

        items = Store.loadItems()
        for i in items.indices where items[i].status == .running || items[i].status == .probing || items[i].status == .queued {
            items[i].status = .paused
        }
        // Ø§Ø³ØªØ±Ø¬Ø§Ø¹ Ø§Ù„ØªÙ‚Ø¯Ù‘Ù… Ø§Ù„Ù…Ø­ÙÙˆØ¸
        for i in items.indices {
            var map: [Int: Int64] = [:]
            for s in items[i].segments { map[s.id] = s.received }
            receivedMap[items[i].id] = map
        }

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            self.isWiFi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
        }
        monitor.start(queue: DispatchQueue(label: "adm.network"))

        let t = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    deinit {
        ticker?.invalidate()
        monitor.cancel()
    }

    // MARK: - Public API

    func add(urlString: String,
             filename: String? = nil,
             headers: [String: String] = [:],
             segments: Int? = nil) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return }

        var item = DownloadItem(urlString: url.absoluteString)
        item.filename = Fmt.sanitize(filename ?? Fmt.filename(from: url))
        item.headers = headers
        item.desiredSegments = max(1, min(16, segments ?? settings.defaultSegments))
        item.status = .probing

        items.insert(item, at: 0)
        save(force: true)
        probe(item.id)
    }

    func start(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[idx].status == .paused || items[idx].status == .failed else { return }
        if settings.wifiOnly && !isWiFi {
            items[idx].errorMessage = "Wi-Fi only is enabled"
            return
        }
        items[idx].status = .queued
        items[idx].errorMessage = nil
        items[idx].isPausedByUser = false
        save(force: true)
        schedule()
    }

    func pause(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].status = .paused
        items[idx].isPausedByUser = true
        items[idx].speed = 0
        syncProgress(for: id)
        cancelTasks(for: id)
        save(force: true)
    }

    /// ينسخ آخر تقدّم من المرايا إلى النموذج قبل الحفظ/الإغلاق
    private func syncProgress(for id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        lock.lock()
        let map = receivedMap[id] ?? [:]
        lock.unlock()
        for s in items[idx].segments.indices {
            let sid = items[idx].segments[s].id
            if let r = map[sid], r > items[idx].segments[s].received {
                items[idx].segments[s].received = r
            }
        }
    }

    func resume(id: UUID) { start(id: id) }

    func cancel(id: UUID) {
        cancelTasks(for: id)
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items[idx].status = .paused
            items[idx].speed = 0
        }
        save(force: true)
    }

    func remove(id: UUID, deleteFile: Bool) {
        cancelTasks(for: id)

        var savedName: String?
        if let idx = items.firstIndex(where: { $0.id == id }) {
            savedName = items[idx].filename
            items.remove(at: idx)
        }

        lock.lock()
        fileHandles[id]?.closeFile()
        fileHandles[id] = nil
        receivedMap[id] = nil
        completedSegments[id] = nil
        lock.unlock()

        lastSample[id] = nil
        try? FileManager.default.removeItem(at: Paths.partFile(for: id))
        if deleteFile, let name = savedName {
            try? FileManager.default.removeItem(at: Paths.downloads.appendingPathComponent(name))
        }
        save(force: true)
    }

    func localFileURL(for item: DownloadItem) -> URL {
        Paths.downloads.appendingPathComponent(item.filename)
    }

    func persistSettings() { Store.saveSettings(settings) }

    func clearCompleted() {
        let done = items.filter { $0.status == .completed }.map { $0.id }
        for id in done { remove(id: id, deleteFile: false) }
    }

    // MARK: - Probe

    private func probe(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }),
              let url = URL(string: item.urlString) else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        applyHeaders(&req, item: item)

        session.dataTask(with: req) { [weak self] _, resp, _ in
            guard let self = self else { return }
            let http = resp as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            let length = http?.expectedContentLength ?? -1
            let acceptsRanges = (http?.value(forHTTPHeaderField: "Accept-Ranges") ?? "")
                .lowercased().contains("bytes")

            if status >= 200, status < 400, length > 0 {
                var name: String?
                if let cd = http?.value(forHTTPHeaderField: "Content-Disposition") {
                    name = Self.filenameFromDisposition(cd)
                }
                let mime = http?.mimeType
                DispatchQueue.main.async {
                    if let n = name { self.rename(id: id, to: n) }
                    self.beginSegments(id: id, total: length,
                                       supportsRange: acceptsRanges, mime: mime)
                }
                return
            }

            // HEAD ØºÙŠØ± Ù…Ø¯Ø¹ÙˆÙ… â†’ GET Ù…Ø¹ Range 0-0
            var req2 = URLRequest(url: url)
            req2.httpMethod = "GET"
            self.applyHeaders(&req2, item: item)
            req2.setValue("bytes=0-0", forHTTPHeaderField: "Range")

            self.session.dataTask(with: req2) { [weak self] _, resp2, _ in
                guard let self = self else { return }
                let h2 = resp2 as? HTTPURLResponse
                let s2 = h2?.statusCode ?? 0
                let total = Self.totalFromContentRange(h2?.value(forHTTPHeaderField: "Content-Range"))
                    ?? (h2?.expectedContentLength ?? 0)
                DispatchQueue.main.async {
                    if total > 0, s2 == 200 || s2 == 206 {
                        self.beginSegments(id: id, total: total,
                                           supportsRange: s2 == 206, mime: h2?.mimeType)
                    } else {
                        self.fail(id: id, message: "Cannot reach file (HTTP \(s2))")
                    }
                }
            }.resume()
        }.resume()
    }

    private func applyHeaders(_ req: inout URLRequest, item: DownloadItem) {
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(settings.userAgent, forHTTPHeaderField: "User-Agent")
        }
        for (k, v) in item.headers { req.setValue(v, forHTTPHeaderField: k) }
    }

    private static func filenameFromDisposition(_ cd: String) -> String? {
        for part in cd.components(separatedBy: ";") {
            let p = part.trimmingCharacters(in: .whitespaces)
            let lower = p.lowercased()
            if lower.hasPrefix("filename*=") {
                var v = String(p.dropFirst("filename*=".count))
                if let r = v.range(of: "''") { v = String(v[r.upperBound...]) }
                if let d = v.removingPercentEncoding { return Fmt.sanitize(d) }
            }
            if lower.hasPrefix("filename=") {
                var v = String(p.dropFirst("filename=".count))
                v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                return Fmt.sanitize(v)
            }
        }
        return nil
    }

    private static func totalFromContentRange(_ value: String?) -> Int64? {
        guard let v = value, let slash = v.lastIndex(of: "/") else { return nil }
        let tail = v[v.index(after: slash)...]
        return Int64(tail)
    }

    private func rename(id: UUID, to name: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].filename = name
    }

    // MARK: - Segments

    private func beginSegments(id: UUID, total: Int64, supportsRange: Bool, mime: String?) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        if items[idx].status == .paused && items[idx].isPausedByUser { return }

        items[idx].totalBytes = total
        items[idx].supportsRange = supportsRange
        items[idx].mimeType = mime

        let count = supportsRange ? max(1, min(16, items[idx].desiredSegments)) : 1
        items[idx].segments = Self.plan(total: total, count: count)

        let partURL = Paths.partFile(for: id)
        if !FileManager.default.fileExists(atPath: partURL.path) {
            FileManager.default.createFile(atPath: partURL.path, contents: nil)
        }
        if let fh = try? FileHandle(forWritingTo: partURL) {
            try? fh.truncate(atOffset: UInt64(max(0, total)))
            lock.lock(); fileHandles[id] = fh; lock.unlock()
        }

        lock.lock()
        var map: [Int: Int64] = [:]
        for s in items[idx].segments { map[s.id] = 0 }
        receivedMap[id] = map
        completedSegments[id] = []
        lock.unlock()

        items[idx].status = .queued
        save(force: true)
        schedule()
    }

    static func plan(total: Int64, count: Int) -> [Segment] {
        guard total > 0 else { return [] }
        let n = max(1, count)
        if n == 1 {
            return [Segment(id: 0, start: 0, end: total - 1, received: 0)]
        }
        let chunk = max(1, total / Int64(n))
        var out: [Segment] = []
        var start: Int64 = 0
        var i = 0
        while start < total {
            let end = min(total - 1, start + chunk - 1)
            out.append(Segment(id: i, start: start, end: end, received: 0))
            start = end + 1
            i += 1
        }
        return out
    }

    // MARK: - Scheduling

    private func schedule() {
        let running = items.filter { $0.status == .running }.count
        let capacity = max(1, settings.maxConcurrentDownloads) - running
        guard capacity > 0 else { return }

        var started = 0
        for idx in items.indices where items[idx].status == .queued {
            if started >= capacity { break }
            if settings.wifiOnly && !isWiFi { continue }
            startSegmentTasks(index: idx)
            started += 1
        }
    }

    /// يفتح ملف الأجزاء ويجهّز مرايا التقدّم.
    /// ضروري بعد إعادة تشغيل التطبيق: من غيره البيانات بتتقرأ وتترمي.
    private func ensurePartFile(index: Int) {
        let itemID = items[index].id
        let partURL = Paths.partFile(for: itemID)
        let fileMissing = !FileManager.default.fileExists(atPath: partURL.path)

        if fileMissing {
            // الملف ضاع → ابدأ من الصفر بدل ما نكتب في الفراغ
            for s in items[index].segments.indices {
                items[index].segments[s].received = 0
            }
            FileManager.default.createFile(atPath: partURL.path, contents: nil)
            lock.lock()
            var map: [Int: Int64] = [:]
            for s in items[index].segments { map[s.id] = 0 }
            receivedMap[itemID] = map
            completedSegments[itemID] = []
            lock.unlock()
        }

        lock.lock()
        let hasHandle = fileHandles[itemID] != nil
        if !hasHandle {
            if let fh = try? FileHandle(forWritingTo: partURL) {
                if items[index].totalBytes > 0 {
                    try? fh.truncate(atOffset: UInt64(items[index].totalBytes))
                }
                fileHandles[itemID] = fh
            }
        }
        // استرجع مرايا التقدّم من القيم المحفوظة
        var map: [Int: Int64] = [:]
        for s in items[index].segments { map[s.id] = s.received }
        receivedMap[itemID] = map
        completedSegments[itemID] = Set(
            items[index].segments.filter { $0.received >= $0.length && $0.length > 0 }.map { $0.id }
        )
        lock.unlock()
    }

    private func startSegmentTasks(index: Int) {
        guard let url = URL(string: items[index].urlString) else { return }
        let itemID = items[index].id

        ensurePartFile(index: index)

        let item = items[index]
        items[index].status = .running
        items[index].errorMessage = nil

        for seg in item.segments {
            if seg.received >= seg.length { continue }
            var req = URLRequest(url: url)
            applyHeaders(&req, item: item)
            let from = seg.start + seg.received
            req.setValue("bytes=\(from)-\(seg.end)", forHTTPHeaderField: "Range")

            let task = session.dataTask(with: req)
            lock.lock()
            runs[task.taskIdentifier] = Run(itemID: itemID, segID: seg.id, segStart: seg.start)
            lock.unlock()
            task.resume()
        }
        save(force: true)
    }

    private func cancelTasks(for id: UUID) {
        lock.lock()
        let ids = runs.filter { $0.value.itemID == id }.map { $0.key }
        for k in ids { runs.removeValue(forKey: k) }
        lock.unlock()

        session.getAllTasks { tasks in
            for t in tasks where ids.contains(t.taskIdentifier) { t.cancel() }
        }
    }

    // MARK: - Tick

    private func tick() {
        var changed = false
        var finished: [UUID] = []

        for i in items.indices {
            let id = items[i].id
            guard items[i].status == .running else { continue }

            lock.lock()
            let map = receivedMap[id] ?? [:]
            lock.unlock()

            var total: Int64 = 0
            for s in items[i].segments.indices {
                let sid = items[i].segments[s].id
                let r = map[sid] ?? items[i].segments[s].received
                if r != items[i].segments[s].received {
                    items[i].segments[s].received = r
                    changed = true
                }
                total += items[i].segments[s].received
            }

            let prev = lastSample[id] ?? 0
            let delta = Double(total - prev)
            if delta >= 0 {
                let instant = delta / 0.4
                items[i].speed = items[i].speed > 0
                    ? items[i].speed * 0.6 + instant * 0.4
                    : instant
            }
            lastSample[id] = total

            if items[i].totalBytes > 0, total >= items[i].totalBytes {
                finished.append(id)
            }
        }

        for id in finished { finalize(id: id) }
        if changed { save() }
    }

    private func finalize(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }

        lock.lock()
        let fh = fileHandles[id]
        fileHandles[id] = nil
        lock.unlock()
        try? fh?.synchronize()
        fh?.closeFile()

        let part = Paths.partFile(for: id)
        let dest = Paths.finalFile(named: items[idx].filename)

        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: part, to: dest)
            items[idx].status = .completed
            items[idx].filename = dest.lastPathComponent
            items[idx].finishedAt = Date()
            items[idx].speed = 0
            items[idx].errorMessage = nil
            items[idx].segments = items[idx].segments.map { (seg: Segment) -> Segment in
                var s = seg; s.received = s.length; return s
            }
        } catch {
            items[idx].status = .failed
            items[idx].errorMessage = error.localizedDescription
        }

        lock.lock(); receivedMap[id] = nil; lock.unlock()
        lastSample[id] = nil
        save(force: true)
        schedule()
    }

    private func fail(id: UUID, message: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].status = .failed
        items[idx].errorMessage = message
        items[idx].speed = 0
        save(force: true)
        schedule()
    }

    private func save(force: Bool = false) {
        let now = Date()
        guard force || now.timeIntervalSince(lastSave) > 1.5 else { return }
        lastSave = now
        Store.saveItems(items)
    }
}

// MARK: - URLSession delegate

extension DownloadEngine: URLSessionDataDelegate {

    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        // Ù„Ùˆ Ø§Ù„Ø³ÙŠØ±ÙØ± ØªØ¬Ø§Ù‡Ù„ Range ÙˆØ±Ø¬Ù‘Ø¹ 200 Ù„Ø·Ù„Ø¨ Ø¬Ø²Ø¦ÙŠ â†’ Ù†ÙˆÙ‚Ù ÙˆÙ†Ø³Ø¬Ù‘Ù„ Ø§Ù„Ø®Ø·Ø£
        if let http = response as? HTTPURLResponse,
           http.statusCode == 200,
           let segRun = run(for: dataTask),
           segRun.segStart > 0 {
            completionHandler(.cancel)
            DispatchQueue.main.async {
                self.fail(id: segRun.itemID, message: "Server ignored range request")
            }
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard let rid = runs[dataTask.taskIdentifier],
              let fh = fileHandles[rid.itemID] else {
            lock.unlock()
            return
        }
        let current = receivedMap[rid.itemID]?[rid.segID] ?? 0
        let offset = rid.segStart + current
        lock.unlock()

        do {
            try fh.seek(toOffset: UInt64(max(0, offset)))
            try fh.write(contentsOf: data)
        } catch {
            return
        }

        lock.lock()
        receivedMap[rid.itemID]?[rid.segID] = current + Int64(data.count)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let rid = runs.removeValue(forKey: task.taskIdentifier)
        lock.unlock()

        guard let rid = rid else { return }

        if let err = error as NSError? {
            if err.domain == NSURLErrorDomain && err.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async {
                guard let idx = self.items.firstIndex(where: { $0.id == rid.itemID }) else { return }
                guard self.items[idx].status == .running else { return }
                self.items[idx].status = .failed
                self.items[idx].errorMessage = err.localizedDescription
                self.items[idx].speed = 0
                self.save(force: true)
            }
            return
        }

        lock.lock()
        completedSegments[rid.itemID, default: []].insert(rid.segID)
        let doneCount = completedSegments[rid.itemID]?.count ?? 0
        let segCount = receivedMap[rid.itemID]?.count ?? 0
        lock.unlock()

        if segCount > 0 && doneCount >= segCount {
            DispatchQueue.main.async { self.finalize(id: rid.itemID) }
        }
    }

    private func run(for task: URLSessionTask) -> Run? {
        lock.lock(); defer { lock.unlock() }
        return runs[task.taskIdentifier]
    }
}
