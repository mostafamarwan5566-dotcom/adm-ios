import SwiftUI

struct AccessView: View {
    @EnvironmentObject private var model: JBModel

    var body: some View {
        NavigationView {
            List {
                Section("Device") {
                    Text(model.identity.isEmpty ? "Not connected" : model.identity)
                        .font(.footnote.monospaced())
                    Button("Connect to VoiceShortcuts.xpc") { model.connect() }
                }

                Section {
                    Button("Containers — other apps' data") {
                        model.grant("/private/var/mobile/Containers/Data/Application", kind: "photos")
                    }
                    Button("Media — DCIM, downloads") {
                        model.grant("/private/var/mobile/Media", kind: "photos")
                    }
                    Button("Library — Mail, Messages, Safari") {
                        model.grant("/private/var/mobile/Library", kind: "fid")
                    }
                } header: {
                    Text("Grant access")
                } footer: {
                    Text("hotd0g sandbox escape (iOS 15–27.3). No root, no kernel exploit.")
                }

                Section("Granted paths") {
                    if model.granted.isEmpty {
                        Text("Nothing granted yet").foregroundStyle(.secondary)
                    }
                    ForEach(model.granted.keys.sorted(), id: \.self) { p in
                        HStack {
                            Text(p)
                                .font(.system(.caption2, design: .monospaced))
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: model.granted[p] == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(model.granted[p] == true ? .green : .red)
                        }
                    }
                }
            }
            .navigationTitle("Access")
        }
        .navigationViewStyle(.stack)
    }
}