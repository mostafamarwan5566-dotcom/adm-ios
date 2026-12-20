import SwiftUI

struct AppsView: View {
    @EnvironmentObject private var model: JBModel
    @State private var apps: [AppContainer] = []
    @State private var loaded = false

    var body: some View {
        NavigationView {
            List(apps) { a in
                NavigationLink(destination: FolderList(path: a.path)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.bundleID.isEmpty ? a.name : a.bundleID)
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(1)
                        Text(a.name)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .navigationTitle("App Data")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Refresh") { apps = model.appContainers() }
                }
            }
            .onAppear {
                if !loaded {
                    loaded = true
                    apps = model.appContainers()
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}