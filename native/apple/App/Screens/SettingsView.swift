import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmErase = false
    @State private var showLicenses = false
    @State private var notice: String?

    private let privacyURL = URL(string: "https://toolkit.love/privacy")!
    private let supportURL = URL(string: "https://toolkit.love/contact")!

    var body: some View {
        List {
            Section("Privacy") {
                Text("Most tools process files on this device. The HTTP client makes a network request only when you run it. There is no account and no analytics.")
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
                Text("Stored on this device: favorites, recent tool names, and settings.")
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
                Link(destination: privacyURL) {
                    Label("Privacy policy", systemImage: "hand.raised")
                }
                Link(destination: supportURL) {
                    Label("Support", systemImage: "questionmark.circle")
                }
            }

            Section("Appearance") {
                LabeledContent {
                    Text("Follows system")
                        .foregroundStyle(TKTheme.mutedForeground)
                } label: {
                    Label("Theme", systemImage: "circle.lefthalf.filled")
                }
                Text("Light and dark are supported. Motion follows the system Reduce Motion setting.")
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
            }

            Section("Data") {
                Button {
                    model.clearRecents()
                    notice = "Recent tools cleared."
                } label: {
                    Label("Clear recent tools", systemImage: "clock.arrow.circlepath")
                }
                Button(role: .destructive) {
                    confirmErase = true
                } label: {
                    Label("Erase all local data", systemImage: "trash")
                }
                if let notice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(TKTheme.mutedForeground)
                }
            }

            Section("About") {
                LabeledContent {
                    Text("\(model.allTools.count)")
                        .foregroundStyle(TKTheme.mutedForeground)
                } label: {
                    Label("Tools", systemImage: "square.grid.2x2")
                }
                LabeledContent {
                    Text("\(model.categories.count)")
                        .foregroundStyle(TKTheme.mutedForeground)
                } label: {
                    Label("Categories", systemImage: "square.stack.3d.up")
                }
                LabeledContent {
                    Text("\(model.version) (\(model.build))")
                        .foregroundStyle(TKTheme.mutedForeground)
                } label: {
                    Label("Version", systemImage: "info.circle")
                }
                Button {
                    showLicenses = true
                } label: {
                    Label("Licenses", systemImage: "doc.text")
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(.hidden)
        .background(TKTheme.background)
        .navigationTitle("Settings")
        .sheet(isPresented: $showLicenses) {
            LicensesView()
        }
        .alert("Erase all local data?", isPresented: $confirmErase) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) {
                notice = model.eraseAll()
            }
        } message: {
            Text("Favorites, recent tools, and settings are deleted. This cannot be undone.")
        }
    }
}
