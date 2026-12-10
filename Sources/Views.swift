import SwiftUI
import WebKit
import UIKit
import QuickLook

// MARK: - List

struct DownloadListView: View {
    @EnvironmentObject private var engine: DownloadEngine
    @State private var showAdd = false
    @State private var previewTarget: PreviewTarget?
    @State private var filesFailed = false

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
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if item.status == .completed {
                                    Button {
                                        previewTarget = PreviewTarget(url: engine.localFileURL(for: item))
                                    } label: {
                                        Label("Open", systemImage: "play.rectangle")
                                    }
                                    .tint(.blue)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .sheet(item: $previewTarget) { target in
                        QuickLookSheet(url: target.url)
                            .ignoresSafeArea()
                    }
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
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { openFiles() } label: {
                        Image(systemName: "folder")
                    }
                    Button { showAdd = true } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddDownloadView().environmentObject(engine)
            }
            .alert("Couldn't open Files", isPresented: $filesFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Open Files → Browse → On My iPhone → ADM → Downloads.")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func openFiles() {
        FilesApp.openDownloads { success in
            if !success {
                DispatchQueue.main.async { filesFailed = true }
            }
        }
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
                    Text("·").foregroundStyle(.secondary)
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
                        Text("·")
                        Text(Fmt.speed(item.speed))
                        Text("·")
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
    @State private var showPreview = false
    @State private var filesFailed = false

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
                                showPreview = true
                            } label: {
                                Label("Open / Preview", systemImage: "play.rectangle")
                            }
                            Button {
                                showShare = true
                            } label: {
                                Label("Share / Open In Another App", systemImage: "square.and.arrow.up")
                            }
                            Button {
                                openFiles()
                            } label: {
                                Label("Show in Files", systemImage: "folder")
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
                .sheet(isPresented: $showPreview) {
                    QuickLookSheet(url: engine.localFileURL(for: item))
                        .ignoresSafeArea()
                }
                .alert("Couldn't open Files", isPresented: $filesFailed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Open Files → Browse → On My iPhone → ADM → Downloads.")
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
            HStack(spacing: 8) {
                Button { showPreview = true } label: {
                    Label("Open", systemImage: "play.rectangle")
                }.buttonStyle(.borderedProminent)
                Button { engine.remove(id: item.id, deleteFile: true) } label: {
                    Label("Delete", systemImage: "trash")
                }.buttonStyle(.bordered).tint(.red)
            }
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

    private func openFiles() {
        FilesApp.openDownloads { success in
            if !success {
                DispatchQueue.main.async { filesFailed = true }
            }
        }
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
                    SelectAllTextField(text: $url, placeholder: "https://example.com/file.mp4")
                        .frame(height: 30)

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
    @State private var filesFailed = false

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
                        FilesApp.openDownloads { success in
                            if !success {
                                DispatchQueue.main.async { filesFailed = true }
                            }
                        }
                    } label: {
                        Label("Open in Files app", systemImage: "folder")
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
                    Text("Files are saved in On My iPhone → ADM → Downloads so you can open them from the Files app at any time.")
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3.2")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("About")
                }
            }
            .navigationTitle("Settings")
            .alert("Couldn't open Files", isPresented: $filesFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Open Files → Browse → On My iPhone → ADM → Downloads.")
            }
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

// MARK: - Share sheet


struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

// MARK: - Files & Quick Look

enum FilesApp {
    static func openDownloads(completion: @escaping (Bool) -> Void) {
        var components = URLComponents(url: Paths.downloads, resolvingAgainstBaseURL: false)
        components?.scheme = "shareddocuments"
        guard let url = components?.url else {
            completion(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { success in
            completion(success)
        }
    }
}

struct PreviewTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct QuickLookSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            QuickLookPreview(url: url)
                .ignoresSafeArea()

            Button {
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Back")
                }
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .padding(.leading, 12)
            .padding(.top, 8)
        }
    }
}

struct SelectAllTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var font: UIFont
    var borderStyle: UITextField.BorderStyle
    var returnKey: UIReturnKeyType
    var onSubmit: (() -> Void)?
    var onBeginEditing: (() -> Void)?
    var onEndEditing: (() -> Void)?

    init(text: Binding<String>,
         placeholder: String,
         font: UIFont = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular),
         borderStyle: UITextField.BorderStyle = .none,
         returnKey: UIReturnKeyType = .done,
         onSubmit: (() -> Void)? = nil,
         onBeginEditing: (() -> Void)? = nil,
         onEndEditing: (() -> Void)? = nil) {
        self._text = text
        self.placeholder = placeholder
        self.font = font
        self.borderStyle = borderStyle
        self.returnKey = returnKey
        self.onSubmit = onSubmit
        self.onBeginEditing = onBeginEditing
        self.onEndEditing = onEndEditing
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.text = text
        field.keyboardType = .URL
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = returnKey
        field.borderStyle = borderStyle
        field.clearButtonMode = .whileEditing
        field.font = font
        field.textColor = .label
        field.overrideUserInterfaceStyle = .dark
        field.keyboardAppearance = .dark
        field.delegate = context.coordinator
        field.addTarget(context.coordinator,
                        action: #selector(Coordinator.textChanged(_:)),
                        for: .editingChanged)
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
        uiView.font = font
        uiView.borderStyle = borderStyle
        uiView.returnKeyType = returnKey
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text,
                    onSubmit: onSubmit,
                    onBeginEditing: onBeginEditing,
                    onEndEditing: onEndEditing)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        private var text: Binding<String>
        private let onSubmit: (() -> Void)?
        private let onBeginEditing: (() -> Void)?
        private let onEndEditing: (() -> Void)?

        init(text: Binding<String>,
             onSubmit: (() -> Void)?,
             onBeginEditing: (() -> Void)?,
             onEndEditing: (() -> Void)?) {
            self.text = text
            self.onSubmit = onSubmit
            self.onBeginEditing = onBeginEditing
            self.onEndEditing = onEndEditing
        }

        @objc func textChanged(_ sender: UITextField) {
            text.wrappedValue = sender.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            textField.selectAll(nil)
            onBeginEditing?()
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            onEndEditing?()
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            if let onSubmit {
                onSubmit()
            } else {
                textField.resignFirstResponder()
            }
            return true
        }
    }
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        private let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController,
                               previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
