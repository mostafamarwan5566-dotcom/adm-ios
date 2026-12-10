import SwiftUI
import WebKit

// MARK: - Tab

/// تبويب واحد = WKWebView دائم يملكه هذا الكائن.
/// لأن الـ WKWebView مش بيتعمل من جديد مع كل إعادة رسم، الصفحة بتفضل مفتوحة
/// حتى لو بدّلت تاب أو رجعت للتاب تاني.
final class BrowserTab: NSObject, ObservableObject, Identifiable {

    let id: UUID
    let webView: WKWebView

    @Published var title: String = ""
    @Published var urlString: String = ""
    @Published var progress: Double = 0
    @Published var isLoading: Bool = false
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false

    var onDownload: ((String) -> Void)?

    private var observations: [NSKeyValueObservation] = []

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let home = URL(string: "https://www.google.com")!

    init(url: URL?) {
        self.id = UUID()

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = WKWebsiteDataStore.default()          // كوكيز دائمة
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true // JS مفعّل
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        cfg.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []

        self.webView = WKWebView(frame: .zero, configuration: cfg)

        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.customUserAgent = Self.userAgent
        if #available(iOS 16.4, *) { webView.isInspectable = true }

        observe()

        if let u = url { load(u) }
    }

    // MARK: Actions

    func load(_ url: URL) {
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        urlString = url.absoluteString
        webView.load(req)
    }

    func loadString(_ raw: String) {
        guard let u = Self.normalize(raw) else { return }
        if u.absoluteString == urlString {
            webView.reload()
        } else {
            load(u)
        }
    }

    func goBack()    { if webView.canGoBack { webView.goBack() } }
    func goForward() { if webView.canGoForward { webView.goForward() } }
    func reload()    { webView.reload() }
    func stop()      { webView.stopLoading() }

    static func normalize(_ raw: String) -> URL? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let lower = t.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            if t.contains(" ") || !t.contains(".") {
                let q = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? t
                t = "https://www.google.com/search?q=\(q)"
            } else {
                t = "https://" + t
            }
        }
        return URL(string: t)
    }

    // MARK: KVO

    private func observe() {
        observations.append(webView.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
            let v = w.estimatedProgress
            DispatchQueue.main.async { self?.progress = v }
        })
        observations.append(webView.observe(\.isLoading, options: [.new]) { [weak self] w, _ in
            let v = w.isLoading
            DispatchQueue.main.async { self?.isLoading = v }
        })
        observations.append(webView.observe(\.canGoBack, options: [.new]) { [weak self] w, _ in
            let v = w.canGoBack
            DispatchQueue.main.async { self?.canGoBack = v }
        })
        observations.append(webView.observe(\.canGoForward, options: [.new]) { [weak self] w, _ in
            let v = w.canGoForward
            DispatchQueue.main.async { self?.canGoForward = v }
        })
        observations.append(webView.observe(\.url, options: [.new]) { [weak self] w, _ in
            guard let s = w.url?.absoluteString else { return }
            DispatchQueue.main.async { self?.urlString = s }
        })
        observations.append(webView.observe(\.title, options: [.new]) { [weak self] w, _ in
            guard let t = w.title, !t.isEmpty else { return }
            DispatchQueue.main.async { self?.title = t }
        })
    }
}

// MARK: - Delegates

extension BrowserTab: WKNavigationDelegate, WKUIDelegate {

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

        if (isAttachment || cannotShow), navigationResponse.isForMainFrame, let url = resp.url {
            decisionHandler(.cancel)
            let link = url.absoluteString
            DispatchQueue.main.async { self.onDownload?(link) }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = false
            if let t = webView.title, !t.isEmpty { self.title = t }
            if let s = webView.url?.absoluteString { self.urlString = s }
        }
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }
        DispatchQueue.main.async { self.isLoading = false }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }
        DispatchQueue.main.async { self.isLoading = false }
    }

    /// target="_blank" / window.open
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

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

// MARK: - Store

/// يدير التابات ويحفظ الجلسة بين التشغيلات.
final class BrowserStore: ObservableObject {

    @Published private(set) var tabs: [BrowserTab] = []
    @Published var selectedID: UUID?

    private let urlsKey  = "adm.browser.urls"
    private let indexKey = "adm.browser.index"
    private let maxTabs  = 12

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: urlsKey) ?? []
        if saved.isEmpty {
            tabs = [BrowserTab(url: BrowserTab.home)]
        } else {
            tabs = saved.prefix(maxTabs).map { BrowserTab(url: URL(string: $0)) }
        }
        let idx = UserDefaults.standard.integer(forKey: indexKey)
        selectedID = tabs.indices.contains(idx) ? tabs[idx].id : tabs.first?.id
    }

    var selected: BrowserTab? {
        guard let id = selectedID else { return tabs.first }
        return tabs.first { $0.id == id } ?? tabs.first
    }

    var selectedIndex: Int {
        guard let id = selectedID else { return 0 }
        return tabs.firstIndex { $0.id == id } ?? 0
    }

    @discardableResult
    func addTab(_ url: URL? = nil) -> BrowserTab {
        let t = BrowserTab(url: url ?? BrowserTab.home)
        tabs.append(t)
        selectedID = t.id
        persist()
        return t
    }

    func close(_ tab: BrowserTab) {
        guard let i = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tabs.remove(at: i)
        if tabs.isEmpty {
            tabs = [BrowserTab(url: BrowserTab.home)]
            selectedID = tabs[0].id
        } else if selectedID == tab.id {
            selectedID = tabs[min(i, tabs.count - 1)].id
        }
        persist()
    }

    func select(_ tab: BrowserTab) {
        selectedID = tab.id
        persist()
    }

    func closeAll() {
        tabs = [BrowserTab(url: BrowserTab.home)]
        selectedID = tabs[0].id
        persist()
    }

    func persist() {
        let urls = tabs.compactMap { $0.urlString.isEmpty ? nil : $0.urlString }
        UserDefaults.standard.set(urls, forKey: urlsKey)
        UserDefaults.standard.set(selectedIndex, forKey: indexKey)
    }
}

// MARK: - WebView container

/// بيرجّع نفس الـ WKWebView من غير ما يعيد إنشاءه.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) { }
}

// MARK: - Browser UI

struct BrowserView: View {
    @EnvironmentObject private var engine: DownloadEngine
    @StateObject private var store = BrowserStore()
    @State private var pendingDownload: String?
    @State private var showTabGrid = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                tabStrip

                Divider()

                if let tab = store.selected {
                    BrowserPane(tab: tab,
                                canClose: store.tabs.count > 1,
                                onDownload: { pendingDownload = $0 },
                                onClose: { store.close(tab) },
                                onNewTab: { store.addTab() },
                                onPersist: { store.persist() })
                        .id(tab.id)
                } else {
                    EmptyView()
                }
            }
            .navigationTitle(store.tabs.count > 1 ? "\(store.selectedIndex + 1)/\(store.tabs.count)" : "Browser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { store.addTab() } label: { Image(systemName: "plus") }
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
        .onChange(of: scenePhase) { phase in
            if phase != .active { store.persist() }
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.tabs) { tab in
                    HStack(spacing: 6) {
                        Text(tab.title.isEmpty ? "New Tab" : tab.title)
                            .font(.caption)
                            .lineLimit(1)
                            .frame(maxWidth: 150, alignment: .leading)

                        if store.tabs.count > 1 {
                            Button {
                                store.close(tab)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tab.id == store.selectedID
                                ? Color.accentColor.opacity(0.28)
                                : Color.secondary.opacity(0.12))
                    .foregroundStyle(tab.id == store.selectedID ? Color.accentColor : Color.secondary)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                    .onTapGesture { store.select(tab) }
                }

                Button { store.addTab() } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(Color(uiColor: .secondarySystemBackground))
    }
}

// MARK: - Pane

struct BrowserPane: View {
    @ObservedObject var tab: BrowserTab
    let canClose: Bool
    var onDownload: (String) -> Void
    var onClose: () -> Void
    var onNewTab: () -> Void
    var onPersist: () -> Void

    @State private var address: String = ""
    @State private var editing = false

    var body: some View {
        VStack(spacing: 0) {
            if tab.isLoading {
                ProgressView(value: min(1, max(0.03, tab.progress)))
                    .progressViewStyle(.linear)
                    .animation(.linear(duration: 0.15), value: tab.progress)
            }

            WebViewContainer(webView: tab.webView)
                .background(Color.black)

            Divider()

            HStack(spacing: 10) {
                Button { tab.goBack() } label: { Image(systemName: "chevron.backward") }
                    .disabled(!tab.canGoBack)
                    .frame(width: 28)

                Button { tab.goForward() } label: { Image(systemName: "chevron.forward") }
                    .disabled(!tab.canGoForward)
                    .frame(width: 28)

                SelectAllTextField(
                    text: $address,
                    placeholder: "Search or enter address",
                    font: .systemFont(ofSize: 15),
                    borderStyle: .roundedRect,
                    returnKey: .go,
                    onSubmit: { submit() },
                    onBeginEditing: { editing = true },
                    onEndEditing: { editing = false }
                )
                .frame(height: 32)

                Button {
                    if tab.isLoading { tab.stop() } else { tab.reload() }
                } label: {
                    Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
                }
                .frame(width: 28)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onAppear {
            tab.onDownload = onDownload
            address = tab.urlString
        }
        .onChange(of: tab.urlString) { newValue in
            if !editing { address = newValue }
            onPersist()
        }
        .onChange(of: tab.title) { _ in
            onPersist()
        }
        .onChange(of: tab.isLoading) { loading in
            if !loading {
                editing = false
                if !tab.urlString.isEmpty { address = tab.urlString }
                onPersist()
            }
        }
    }

    private func submit() {
        editing = false
        tab.loadString(address)
        onPersist()
    }
}