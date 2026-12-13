import SwiftUI

@main
struct ToolKitApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                #if os(macOS)
                .frame(minWidth: 640, minHeight: 520)
                #endif
        }
    }
}

private struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView(selection: $model.tab) {
            NavigationStack(path: $model.homePath) {
                HomeView()
                    .navigationDestination(for: AppRoute.self) { AppRouteDestination(route: $0) }
            }
            .tabItem { Label("Home", systemImage: "house.fill") }
            .tag(0)

            NavigationStack(path: $model.browsePath) {
                BrowseView()
                    .navigationDestination(for: AppRoute.self) { AppRouteDestination(route: $0) }
            }
            .tabItem { Label("Browse", systemImage: "square.grid.2x2.fill") }
            .tag(1)

            NavigationStack(path: $model.savedPath) {
                SavedView()
                    .navigationDestination(for: AppRoute.self) { AppRouteDestination(route: $0) }
            }
            .tabItem { Label("Saved", systemImage: "star.fill") }
            .tag(2)

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            .tag(3)
        }
        .tint(TKTheme.accentInk)
        .onOpenURL { url in
            if let slug = Self.slug(from: url) {
                model.openSlug(slug)
            }
        }
    }

    static func slug(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if let index = parts.firstIndex(of: "tools"), index + 1 < parts.count {
            return parts[index + 1]
        }
        if url.host() == "tools", let first = parts.first {
            return first
        }
        return nil
    }
}
