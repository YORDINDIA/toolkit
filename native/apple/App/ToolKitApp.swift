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
        content
            .tint(TKTheme.accentInk)
            .onOpenURL { url in
                if let slug = Self.slug(from: url) {
                    model.openSlug(slug)
                }
            }
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        MacRootView()
        #else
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
        #endif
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

#if os(macOS)
/// macOS has no bottom tab bar, and `TabView` with `tabItem` does not create a
/// usable window on macOS 26. A segmented picker plus one navigation stack
/// keeps the same four sections with native Mac chrome.
private struct MacRootView: View {
    @EnvironmentObject private var model: AppModel

    private var path: Binding<[AppRoute]> {
        switch model.tab {
        case 1: return $model.browsePath
        case 2: return $model.savedPath
        default: return $model.homePath
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $model.tab) {
                Text("Home").tag(0)
                Text("Browse").tag(1)
                Text("Saved").tag(2)
                Text("Settings").tag(3)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .accessibilityIdentifier("tabPicker")

            Divider()

            NavigationStack(path: path) {
                section
                    .navigationDestination(for: AppRoute.self) { AppRouteDestination(route: $0) }
            }
            .id(model.tab)
        }
        .background(TKTheme.background)
    }

    @ViewBuilder private var section: some View {
        switch model.tab {
        case 1: BrowseView()
        case 2: SavedView()
        case 3: SettingsView()
        default: HomeView()
        }
    }
}
#endif
