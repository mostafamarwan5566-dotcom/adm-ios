import SwiftUI

@main
struct ADMApp: App {
    @StateObject private var engine = DownloadEngine()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var engine: DownloadEngine

    var body: some View {
        TabView {
            DownloadListView()
                .tabItem { Label("Downloads", systemImage: "arrow.down.circle") }

            BrowserView()
                .tabItem { Label("Browser", systemImage: "safari") }

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(Color(red: 0.20, green: 0.62, blue: 1.0))
    }
}
