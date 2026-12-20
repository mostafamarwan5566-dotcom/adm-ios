import SwiftUI

@main
struct JBLiteApp: App {
    @StateObject private var model = JBModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                AccessView()
                    .tabItem { Label("Access", systemImage: "lock.open") }
                FilesView()
                    .tabItem { Label("Files", systemImage: "folder") }
                AppsView()
                    .tabItem { Label("Apps", systemImage: "square.grid.2x2") }
                LogView()
                    .tabItem { Label("Log", systemImage: "terminal") }
            }
            .environmentObject(model)
            .preferredColorScheme(.dark)
        }
    }
}

struct LogView: View {
    @EnvironmentObject private var model: JBModel

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
            }
            .navigationTitle("Log")
            .toolbar {
                Button("Clear") { model.log.removeAll() }
            }
        }
        .navigationViewStyle(.stack)
    }
}