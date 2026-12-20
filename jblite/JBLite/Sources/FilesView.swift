import SwiftUI

struct FilesView: View {
    @EnvironmentObject private var model: JBModel
    var root: String = "/private/var/mobile/Containers/Data/Application"

    var body: some View {
        NavigationView {
            FolderList(path: root)
                .navigationTitle("Files")
        }
        .navigationViewStyle(.stack)
    }
}

struct FolderList: View {
    @EnvironmentObject private var model: JBModel
    let path: String

    @State private var entries: [Entry] = []
    @State private var showNewFolder = false
    @State private var newName = ""
    @State private var refresh = 0

    var body: some View {
        List(entries) { e in
            if e.isDir {
                NavigationLink(destination: FolderList(path: e.path)) {
                    row(e)
                }
            } else {
                NavigationLink(destination: FileView(path: e.path, name: e.name)) {
                    row(e)
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("Refresh") { reload() }
                    Button("New folder") { newName = ""; showNewFolder = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .alert("New folder", isPresented: $showNewFolder) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let n = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !n.isEmpty { _ = model.mkdir(path + "/" + n); reload() }
            }
        }
        .onAppear { reload() }
        .id(refresh)
    }

    private var title: String {
        let t = (path as NSString).lastPathComponent
        return t.isEmpty ? "/" : t
    }

    private func reload() {
        entries = model.list(path)
        refresh += 1
    }

    private func row(_ e: Entry) -> some View {
        HStack {
            Image(systemName: e.isDir ? "folder.fill" : "doc")
                .foregroundStyle(e.isDir ? .yellow : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name).font(.footnote)
                if !e.isDir {
                    Text("\(e.size) B").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !e.writable {
                Image(systemName: "lock").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct FileView: View {
    @EnvironmentObject private var model: JBModel
    let path: String
    let name: String

    @State private var text = ""
    @State private var isText = false
    @State private var loaded = false
    @State private var hex = ""
    @State private var saved = false

    var body: some View {
        Group {
            if isText {
                TextEditor(text: $text)
                    .font(.system(.caption, design: .monospaced))
            } else {
                ScrollView {
                    Text(hex)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if isText {
                    Button("Save") {
                        saved = model.write(path, data: Data(text.utf8))
                    }
                }
            }
        }
        .onAppear { load() }
        .alert("Saved", isPresented: $saved) {
            Button("OK", role: .cancel) {}
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let data = model.read(path) else {
            hex = "cannot read"
            return
        }
        if let s = String(data: data, encoding: .utf8), !s.contains("\u{0}") {
            isText = true
            text = s
        } else {
            hex = data.prefix(4096).map { String(format: "%02x", $0) }.joined(separator: " ")
        }
    }
}