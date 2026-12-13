import SwiftUI

enum AppRoute: Hashable {
    case category(String)
    case tool(String)
}

@MainActor
final class AppModel: ObservableObject {
    @Published var catalog: CatalogFile?
    @Published var loadError: String?
    @Published var tab = 0
    @Published var homePath: [AppRoute] = []
    @Published var browsePath: [AppRoute] = []
    @Published var savedPath: [AppRoute] = []
    @Published var favorites: [String] = []
    @Published var recents: [String] = []

    private let favKey = "toolkit.favorites"
    private let recKey = "toolkit.recents"

    init() {
        do {
            catalog = try CatalogLoader.load()
        } catch {
            loadError = error.localizedDescription
        }
        favorites = UserDefaults.standard.stringArray(forKey: favKey) ?? []
        recents = UserDefaults.standard.stringArray(forKey: recKey) ?? []
    }

    func toggleFavorite(_ slug: String) {
        if let i = favorites.firstIndex(of: slug) {
            favorites.remove(at: i)
        } else {
            favorites.insert(slug, at: 0)
        }
        UserDefaults.standard.set(favorites, forKey: favKey)
    }

    func isFavorite(_ slug: String) -> Bool { favorites.contains(slug) }

    func recordRecent(_ slug: String) {
        recents.removeAll { $0 == slug }
        recents.insert(slug, at: 0)
        recents = Array(recents.prefix(12))
        UserDefaults.standard.set(recents, forKey: recKey)
    }

    func eraseAll() -> String {
        favorites = []
        recents = []
        let d = UserDefaults.standard
        d.removeObject(forKey: favKey)
        d.removeObject(forKey: recKey)
        return "All local data erased."
    }

    func openSlug(_ slug: String) {
        tab = 0
        homePath = [.tool(slug)]
    }
}

@main
struct ToolKitApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                #if os(macOS)
                .frame(minWidth: 560, minHeight: 480)
                #endif
        }
    }
}

private struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView(selection: $model.tab) {
            NavigationStack(path: $model.homePath) {
                HomeView()
            }
            .tabItem { Label("Home", systemImage: "house") }
            .tag(0)

            NavigationStack(path: $model.browsePath) {
                BrowseView()
            }
            .tabItem { Label("Browse", systemImage: "square.grid.2x2") }
            .tag(1)

            NavigationStack(path: $model.savedPath) {
                SavedView()
            }
            .tabItem { Label("Saved", systemImage: "star") }
            .tag(2)

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(3)
        }
        .onOpenURL { url in
            if let slug = Self.slug(from: url) {
                model.openSlug(slug)
            }
        }
    }

    static func slug(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if let idx = parts.firstIndex(of: "tools"), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        if url.host() == "tools", let first = parts.first {
            return first
        }
        return nil
    }
}

private func destination(for route: AppRoute) -> some View {
    Group {
        switch route {
        case .category(let id):
            CategoryView(categoryId: id)
        case .tool(let slug):
            ToolDestination(slug: slug)
        }
    }
}

private struct ToolDestination: View {
    let slug: String
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let spec = model.catalog?.tools.first(where: { $0.id == slug }) {
            ToolScreen(spec: spec)
        } else {
            Text("This tool is not in the catalog.").padding()
        }
    }
}

private struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    private var matches: [ToolSpec] {
        let tools = model.catalog?.tools ?? []
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return [] }
        return tools.filter {
            $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q)
                || $0.keywords.contains(where: { $0.lowercased().contains(q) })
        }.sorted { a, b in
            let fa = (a.featured ?? false) ? 1 : 0, fb = (b.featured ?? false) ? 1 : 0
            if fa != fb { return fa > fb }
            return a.name < b.name
        }
    }

    private var quickTools: [ToolSpec] {
        let legacy = ["base64", "base64-decode", "url-encoder", "url-decoder", "html-entities", "word-counter", "character-counter", "line-counter", "remove-empty-lines"]
        let tools = model.catalog?.tools ?? []
        return legacy.compactMap { slug in tools.first { $0.id == slug } }
            + tools.filter { ($0.featured ?? false) || ($0.quick ?? false) }.prefix(24)
    }

    var body: some View {
        List {
            if let err = model.loadError {
                Section("Catalog") { Text(err) }
            }
            Section("ToolKit") {
                Text("\(model.catalog?.tools.count ?? 546) tools. Runs on this device. No upload, no account.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !query.isEmpty {
                Section("Results") {
                    if matches.isEmpty {
                        Text("No tools match your search.").foregroundStyle(.secondary)
                    }
                    ForEach(matches.prefix(40)) { tool in
                        NavigationLink(value: AppRoute.tool(tool.id)) {
                            ToolRow(spec: tool)
                        }
                        .accessibilityIdentifier("open-" + tool.id)
                    }
                }
            } else {
                Section("Quick tools") {
                    ForEach(quickTools) { tool in
                        NavigationLink(value: AppRoute.tool(tool.id)) {
                            ToolRow(spec: tool)
                        }
                        .accessibilityIdentifier("open-" + tool.id)
                    }
                }
                if let cats = model.catalog?.categories {
                    Section("Categories") {
                        ForEach(cats.filter { $0.count > 0 }, id: \.id) { cat in
                            NavigationLink(value: AppRoute.category(cat.id)) {
                                HStack {
                                    Text(cat.label)
                                    Spacer()
                                    Text("\(cat.count)").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("ToolKit")
        .searchable(text: $query, prompt: "Search 546 tools")
        .navigationDestination(for: AppRoute.self) { destination(for: $0) }
    }
}

struct ToolRow: View {
    let spec: ToolSpec
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(spec.name)
            Text(spec.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
    }
}

private struct BrowseView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        List {
            ForEach((model.catalog?.categories ?? []).filter { $0.count > 0 }, id: \.id) { cat in
                NavigationLink(value: AppRoute.category(cat.id)) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(cat.label)
                            Text(cat.description).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(cat.count)").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Browse")
        .navigationDestination(for: AppRoute.self) { destination(for: $0) }
    }
}

private struct CategoryView: View {
    let categoryId: String
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    private var tools: [ToolSpec] {
        let all = model.catalog?.tools ?? []
        let inCat = all.filter { $0.category == categoryId || ($0.alsoIn ?? []).contains(categoryId) }
        let q = query.lowercased()
        if q.isEmpty { return inCat.sorted { $0.name < $1.name } }
        return inCat.filter { $0.name.lowercased().contains(q) || $0.id.contains(q) }.sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            ForEach(tools) { tool in
                NavigationLink(value: AppRoute.tool(tool.id)) {
                    ToolRow(spec: tool)
                }
                .accessibilityIdentifier("open-" + tool.id)
            }
        }
        .navigationTitle(model.catalog?.categories.first { $0.id == categoryId }?.label ?? categoryId)
        .searchable(text: $query, prompt: "Filter tools")
        .navigationDestination(for: AppRoute.self) { destination(for: $0) }
    }
}

private struct SavedView: View {
    @EnvironmentObject var model: AppModel
    @State private var section = 0

    private func specs(for slugs: [String]) -> [ToolSpec] {
        let tools = model.catalog?.tools ?? []
        return slugs.compactMap { slug in tools.first { $0.id == slug } }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Saved", selection: $section) {
                Text("Favorites").tag(0)
                Text("Recent").tag(1)
            }
            .pickerStyle(.segmented).padding()
            List {
                let list = specs(for: section == 0 ? model.favorites : model.recents)
                if list.isEmpty {
                    Text(section == 0 ? "No favorites yet. Open a tool and tap Favorite." : "No recent tools yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(list) { tool in
                    NavigationLink(value: AppRoute.tool(tool.id)) {
                        ToolRow(spec: tool)
                    }
                    .accessibilityIdentifier("open-" + tool.id)
                }
            }
        }
        .navigationTitle("Saved")
        .navigationDestination(for: AppRoute.self) { destination(for: $0) }
    }
}

private struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmErase = false
    @State private var notice: String?

    var body: some View {
        List {
            Section("Privacy") {
                Text("ToolKit processes files on this device. It makes no network requests and stores no file contents, passwords, or results.")
                    .font(.subheadline)
                Text("Stored on this device: favorites, recent tool names, and settings.").font(.subheadline)
            }
            Section("Data") {
                Button("Erase all local data", role: .destructive) { confirmErase = true }
                if let notice { Text(notice).font(.subheadline) }
            }
            Section("About") {
                LabeledContent("Tools", value: "\(model.catalog?.tools.count ?? 0)")
                LabeledContent("Version", value: "1.0.0")
            }
        }
        .navigationTitle("Settings")
        .alert("Erase all local data?", isPresented: $confirmErase) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { notice = model.eraseAll() }
        } message: {
            Text("Favorites, recent tools, and settings are deleted. This cannot be undone.")
        }
    }
}
