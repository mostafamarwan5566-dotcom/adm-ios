import SwiftUI
import WebKit
import UIKit

// MARK: - List

struct DownloadListView: View {
    @EnvironmentObject private var engine: DownloadEngine
    @State private var showAdd = false

    var body: some View {
        NavigationView {
            Group {
                if engine.items.isEmpty {
                    EmptyStateView { showAdd = true }
                } else {
                    List {
                        ForEach(engine.items) { item in
                            NavigationLink(destination: DownloadDetailView(itemID: item.id)) {
                                DownloadRow(item: item)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    engine.remove(id: item.id, deleteFile: true)
                                } label: { Label("Delete", systemImage: "trash") }

                                if item.status == .running {
                                    Button { engine.pause(id: item.id) } label: {
                                        Label("Pause", systemImage: "pause")
                                    }.tint(.orange)
                                } else if item.status == .paused || item.status == .failed {
                                    Button { engine.start(id: item.id) } label: {
                                        Label("Resume", systemImage: "play")
                                    }.tint(.green)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("ADM")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !engine.items.isEmpty {
                        Menu {
                            Button("Clear completed") { engine.clearCompleted() }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showAdd = true } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddDownloadView().environmentObject(engine)
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct EmptyStateView: View {
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.secondary)
            Text("No downloads yet")
                .font(.title3.weight(.semibold))
            Text("Paste a link or browse to a file, then tap + to start a multi-connection download.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 40)
            Button(action: onAdd) {
                Label("New Download", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.18))
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Row

struct DownloadRow: View {
    let item: DownloadItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .frame(width: 22)
                Text(item.filename)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(Fmt.percent(item.progress))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if item.status == .completed {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(Fmt.bytes(item.totalBytes))
                    Text("Â·").foregroundStyle(.secondary)
                    Text(item.finishedAt.map { shortDate($0) } ?? "")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                ProgressView(value: item.progress)
                    .tint(tint)
                HStack(spacing: 6) {
                    Text(item.status.label)
                    if item.status == .running {
                        Text("Â·")
                        Text(Fmt.speed(item.speed))
                        Text("Â·")
                        Text(Fmt.etaText(item.eta) + " left")
                    }
                    Spacer()
                    Text("\(Fmt.bytes(item.receivedBytes)) / \(Fmt.bytes(item.totalBytes))")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            if let err = item.errorMessage {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }

    private var icon: String {
        switch item.status {
        case .completed: return "checkmark.seal.fill"
        case .running: return "arrow.down.circle.fill"
        case .paused: return "pause.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .probing: return "antenna.radiowaves.left.and.right"
        case .queued: return "clock.fill"
        }
    }

    private var tint: Color {
        switch item.status {
        case .completed: return .green
        case .running: return .accentColor
        case .paused: return .orange
        case .failed: return .red
        default: return .secondary
        }
    }

    private func shortDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "d MMM HH:mm"
        return f.string(from: d)
    }
}

// MARK: - Detail

struct DownloadDetailView: View {
    let itemID: UUID
    @EnvironmentObject private var engine: DownloadEngine
    @State private var showShare = false

    private var item: DownloadItem? {
        engine.items.first { $0.id == itemID }
    }

    var body: some View {
        Group {
            if let item {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(item.filename).font(.headline)
                            ProgressView(value: item.progress).tint(.accentColor)
                            HStack {
                                Text(Fmt.percent(item.progress)).bold()
                                Spacer()
                                Text("\(Fmt.bytes(item.receivedBytes)) / \(Fmt.bytes(item.totalBytes))")
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                            HStack(spacing: 12) {
                                actionButton(item)
                            }
                            .padding(.top, 4)
                        }
                        .padding(.vertical, 6)
                    }

                    Section("Details") {
                        row("Status", item.status.label)
                        row("Size", item.totalBytes > 0 ? Fmt.bytes(item.totalBytes) : "unknown")
                        row("Speed", Fmt.speed(item.speed))
                        row("ETA", Fmt.etaText(item.eta))
                        row("Range support", item.supportsRange ? "yes" : "no (single stream)")
                        row("Connections", "\(item.segments.count)")
                        if let m = item.mimeType { row("Type", m) }
                    }

                    if !item.segments.isEmpty {
                        Section("Segments") {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 6) {
                                ForEach(item.segments) { seg in
                                    VStack(spacing: 2) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(seg.done ? Color.green : Color.accentColor.opacity(0.35 + 0.65 * seg.progress))
                                            .frame(height: 26)
                                        Text("\(Int(seg.progress * 100))%")
                                            .font(.system(size: 8))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    Section("Source") {
                        Text(item.urlString)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        if !item.headers.isEmpty {
                            ForEach(Array(item.headers.keys.sorted()), id: \.self) { k in
                                row(k, item.headers[k] ?? "")
                            }
                        }
                    }

                    if item.status == .completed {
                        Section {
                            Button {
                                showShare = true
                            } label: {
                                Label("Share / Save to Files", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Download")
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $showShare) {
                    ShareSheet(items: [engine.localFileURL(for: item)])
                }
            } else {
                Text("Removed").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func actionButton(_ item: DownloadItem) -> some View {
        switch item.status {
        case .running:
            Button { engine.pause(id: item.id) } label: {
                Label("Pause", systemImage: "pause.fill")
            }.buttonStyle(.bordered)
        case .paused, .failed:
            Button { engine.start(id: item.id) } label: {
                Label("Resume", systemImage: "play.fill")
            }.buttonStyle(.borderedProminent)
        case .completed:
            Button { engine.remove(id: item.id, deleteFile: true) } label: {
                Label("Delete", systemImage: "trash")
            }.buttonStyle(.bordered).tint(.red)
        default:
            ProgressView()
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing)
        }
        .font(.footnote)
    }
}

// MARK: - Add

struct AddDownloadView: View {
    @EnvironmentObject private var engine: DownloadEngine
    @Environment(\.dismiss) private var dismiss

    @State private var url = ""
    @State private var filename = ""
    @State private var segments = 8
    @State private var headers: [(String, String)] = [("", "")]

    var body: some View {
        NavigationView {
            Form {
                Section("URL") {
                    TextField("https://example.com/file.mp4", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())

                    Button {
                        if let s = UIPasteboard.general.string { url = s }
                    } label: {
                        Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                    }
                }

                Section("Options") {
                    TextField("Filename (optional)", text: $filename)
                        .autocorrectionDisabled()
                    Stepper("Connections: \(segments)", value: $segments, in: 1...16)
                }

                Section {
                    ForEach(headers.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            TextField("Header", text: Binding(
                                get: { headers[i].0 },
                                set: { headers[i].0 = $0 }
                            ))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            TextField("Value", text: Binding(
                                get: { headers[i].1 },
                                set: { headers[i].1 = $0 }
                            ))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }
                        .font(.caption.monospaced())
                    }
                    .onDelete { idx in
                        headers.remove(atOffsets: idx)
                        if headers.isEmpty { headers = [("", "")] }
                    }

                    Button {
                        headers.append(("", ""))
                    } label: {
                        Label("Add header", systemImage: "plus")
                    }
                } header: {
                    Text("Custom headers")
                } footer: {
                    Text("Use for Cookie, Referer or Authorization when a site blocks plain requests.")
                }
            }
            .navigationTitle("New Download")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        var h: [String: String] = [:]
                        for (k, v) in headers where !k.isEmpty { h[k] = v }
                        engine.add(urlString: url,
                                   filename: filename.isEmpty ? nil : filename,
                                   headers: h,
                                   segments: segments)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear { segments = engine.settings.defaultSegments }
        }
        .navigationViewStyle(.stack)
    }

    private var isValid: Bool {
        let t = url.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://")
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var engine: DownloadEngine

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Stepper("Max concurrent downloads: \(engine.settings.maxConcurrentDownloads)",
                            value: Binding(
                                get: { engine.settings.maxConcurrentDownloads },
                                set: { engine.settings.maxConcurrentDownloads = $0; engine.persistSettings() }
                            ), in: 1...8)

                    Stepper("Default connections: \(engine.settings.defaultSegments)",
                            value: Binding(
                                get: { engine.settings.defaultSegments },
                                set: { engine.settings.defaultSegments = $0; engine.persistSettings() }
                            ), in: 1...16)

                    Toggle("Wi-Fi only", isOn: Binding(
                        get: { engine.settings.wifiOnly },
                        set: { engine.settings.wifiOnly = $0; engine.persistSettings() }
                    ))
                } header: {
                    Text("Downloads")
                }

                Section {
                    TextField("User-Agent", text: Binding(
                        get: { engine.settings.userAgent },
                        set: { engine.settings.userAgent = $0; engine.persistSettings() }
                    ), axis: .vertical)
                    .font(.caption.monospaced())
                    .lineLimit(3...6)
                } header: {
                    Text("HTTP")
                }

                Section {
                    HStack {
                        Text("Saved files")
                        Spacer()
                        Text(Fmt.bytes(folderSize()))
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        UIPasteboard.general.string = Paths.downloads.path
                    } label: {
                        Label("Copy folder path", systemImage: "doc.on.doc")
                    }
                    Button {
                        engine.clearCompleted()
                    } label: {
                        Label("Clear completed", systemImage: "trash")
                    }
                    .tint(.red)
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Files are stored in Documents/ADM and visible in the Files app (On My iPhone â†’ ADM).")
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("About")
                }
            }
            .navigationTitle("Settings")
        }
        .navigationViewStyle(.stack)
    }

    private func folderSize() -> Int64 {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: Paths.downloads, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let u as URL in en {
            if let v = try? u.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize {
                total += Int64(s)
            }
        }
        return total
    }
}

// MARK: - Browser

enum BrowserCommand: Equatable {
    case back, forward, reload, stop
}

struct BrowserView: View {
    @EnvironmentObject private var engine: DownloadEngine

    @State private var address = "https://www.google.com"
    @State private var pendingURL = "https://www.google.com"
    @State private var loadTrigger = 0
    @State private var currentURL = ""
    @State private var progress: Double = 0
    @State private var isLoading = false
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var command: BrowserCommand?
    @State private var pendingDownload: String?

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if isLoading {
                    ProgressView(value: min(1, max(0.03, progress)))
                        .progressViewStyle(.linear)
                        .animation(.linear(duration: 0.15), value: progress)
                }

                WebView(loadTrigger: $loadTrigger,
                        pendingURL: pendingURL,
                        address: $address,
                        currentURL: $currentURL,
                        progress: $progress,
                        isLoading: $isLoading,
                        canGoBack: $canGoBack,
                        canGoForward: $canGoForward,
                        command: $command,
                        onDownload: { link in pendingDownload = link })
                    .background(Color.black)

                Divider()

                bottomBar
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        if !currentURL.isEmpty { pendingDownload = currentURL }
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                    }
                    .disabled(currentURL.isEmpty)
                }
            }
            .alert("Download this file?",
                   isPresented: Binding(get: { pendingDownload != nil },
                                        set: { if !$0 { pendingDownload = nil } })) {
                Button("Cancel", role: .cancel) { pendingDownload = nil }
                Button("Download") {
                    if let p = pendingDownload { engine.add(urlString: p) }
                    pendingDownload = nil
                }
            } message: {
                Text(pendingDownload ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private var title: String {
        guard !currentURL.isEmpty, let h = URL(string: currentURL)?.host else { return "Browser" }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button { command = .back } label: { Image(systemName: "chevron.backward") }
                .disabled(!canGoBack)
                .frame(width: 30)

            Button { command = .forward } label: { Image(systemName: "chevron.forward") }
                .disabled(!canGoForward)
                .frame(width: 30)

            TextField("Search or enter address", text: $address)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { navigate() }

            Button {
                navigate()
            } label: {
                Image(systemName: isLoading ? "xmark" : "arrow.clockwise")
            }
            .frame(width: 30)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func navigate() {
        var t = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }

        let lower = t.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            if t.contains(" ") || !t.contains(".") {
                let q = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? t
                t = "https://www.google.com/search?q=\(q)"
            } else {
                t = "https://" + t
            }
        }
        address = t
        if t == pendingURL {
            command = .reload
        } else {
            pendingURL = t
            loadTrigger += 1
        }
    }
}

// MARK: - WebView

struct WebView: UIViewRepresentable {

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    @Binding var loadTrigger: Int
    let pendingURL: String
    @Binding var address: String
    @Binding var currentURL: String
    @Binding var progress: Double
    @Binding var isLoading: Bool
    @Binding var canGoBack: Bool
    @Binding var canGoForward: Bool
    @Binding var command: BrowserCommand?
    var onDownload: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()

        // كوكيز وتخزين دائم — ضروري لتحدي Cloudflare والجلسات
        cfg.websiteDataStore = WKWebsiteDataStore.default()

        // تفعيل JavaScript صريحًا
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        // خلي الـ UA يبان Safari حقيقي (CF بيرفض غير كده)
        cfg.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"

        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.suppressesIncrementalRendering = false

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = true
        wv.customUserAgent = Self.userAgent
        if #available(iOS 16.4, *) { wv.isInspectable = true }

        context.coordinator.attach(wv)

        if let u = URL(string: pendingURL) {
            var req = URLRequest(url: u)
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            wv.load(req)
        }
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator

        // حمّل فقط عند تغيّر الـ trigger — مش كل إعادة رسم
        if c.lastLoadTrigger != loadTrigger {
            c.lastLoadTrigger = loadTrigger
            if let u = URL(string: pendingURL) {
                var req = URLRequest(url: u)
                req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
                wv.load(req)
            }
        }

        if let cmd = command {
            switch cmd {
            case .back:    if wv.canGoBack { wv.goBack() }
            case .forward: if wv.canGoForward { wv.goForward() }
            case .reload:  wv.reload()
            case .stop:    wv.stopLoading()
            }
            DispatchQueue.main.async { self.command = nil }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: WebView
        var lastLoadTrigger = 0
        private var observations: [NSKeyValueObservation] = []

        init(_ parent: WebView) { self.parent = parent }

        func attach(_ wv: WKWebView) {
            observations.append(wv.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
                let v = w.estimatedProgress
                DispatchQueue.main.async { self?.parent.progress = v }
            })
            observations.append(wv.observe(\.isLoading, options: [.new]) { [weak self] w, _ in
                let v = w.isLoading
                DispatchQueue.main.async { self?.parent.isLoading = v }
            })
            observations.append(wv.observe(\.canGoBack, options: [.new]) { [weak self] w, _ in
                let v = w.canGoBack
                DispatchQueue.main.async { self?.parent.canGoBack = v }
            })
            observations.append(wv.observe(\.canGoForward, options: [.new]) { [weak self] w, _ in
                let v = w.canGoForward
                DispatchQueue.main.async { self?.parent.canGoForward = v }
            })
            observations.append(wv.observe(\.url, options: [.new]) { [weak self] w, _ in
                guard let url = w.url?.absoluteString else { return }
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.parent.currentURL = url
                    self.parent.address = url
                }
            })
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
                decisionHandler(.allow)
                return
            }
            let allowed = ["http", "https", "about", "data", "blob", "file", "javascript"]
            if !allowed.contains(scheme) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            let resp = navigationResponse.response
            let cd = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
            let isAttachment = cd.lowercased().contains("attachment")
            let cannotShow = !navigationResponse.canShowMIMEType

            if (isAttachment || cannotShow), let url = resp.url,
               navigationResponse.isForMainFrame {
                decisionHandler(.cancel)
                let link = url.absoluteString
                DispatchQueue.main.async { self.parent.onDownload(link) }
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.parent.isLoading = false }
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            let e = error as NSError
            if e.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async { self.parent.isLoading = false }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let e = error as NSError
            if e.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async { self.parent.isLoading = false }
        }

        // MARK: WKUIDelegate

        /// target="_blank" و window.open — نفتحهم في نفس الـ WebView بدل ما يضيعوا
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        /// alert/confirm/prompt بتاعة JS — من غيرها الصفحات بتعلّق
        func webView(_ webView: WKWebView,
                     runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping () -> Void) {
            completionHandler()
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (Bool) -> Void) {
            completionHandler(true)
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {
            completionHandler(defaultText)
        }
    }
}

// MARK: - Share sheet


struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
