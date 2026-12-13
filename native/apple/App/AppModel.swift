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

    var allTools: [ToolSpec] { catalog?.tools ?? [] }
    var categories: [CategoryMeta] { (catalog?.categories ?? []).filter { $0.count > 0 } }
    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }
    var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    func spec(for slug: String) -> ToolSpec? {
        catalog?.tools.first { $0.id == slug }
    }

    func categoryLabel(_ id: String) -> String {
        catalog?.categories.first { $0.id == id }?.label ?? id.capitalized
    }

    func category(_ id: String) -> CategoryMeta? {
        catalog?.categories.first { $0.id == id }
    }

    func specs(for slugs: [String]) -> [ToolSpec] {
        slugs.compactMap { spec(for: $0) }
    }

    func toggleFavorite(_ slug: String) {
        if let index = favorites.firstIndex(of: slug) {
            favorites.remove(at: index)
        } else {
            favorites.insert(slug, at: 0)
        }
        UserDefaults.standard.set(favorites, forKey: favKey)
    }

    func isFavorite(_ slug: String) -> Bool { favorites.contains(slug) }

    func removeRecent(_ slug: String) {
        recents.removeAll { $0 == slug }
        UserDefaults.standard.set(recents, forKey: recKey)
    }

    func clearRecents() {
        recents = []
        UserDefaults.standard.removeObject(forKey: recKey)
    }

    func recordRecent(_ slug: String) {
        recents.removeAll { $0 == slug }
        recents.insert(slug, at: 0)
        recents = Array(recents.prefix(12))
        UserDefaults.standard.set(recents, forKey: recKey)
    }

    func eraseAll() -> String {
        favorites = []
        recents = []
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: favKey)
        defaults.removeObject(forKey: recKey)
        return "All local data erased."
    }

    func openSlug(_ slug: String) {
        tab = 0
        homePath = [.tool(slug)]
    }
}

struct AppRouteDestination: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case .category(let id):
            CategoryView(categoryId: id)
        case .tool(let slug):
            ToolDestination(slug: slug)
        }
    }
}

struct ToolDestination: View {
    let slug: String
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let spec = model.spec(for: slug) {
            ToolScreen(spec: spec)
        } else {
            EmptyStateView(
                art: "not-found",
                title: "Tool not found",
                message: "This link points to a tool that is not in this build.",
                actionTitle: "Back to Home",
                action: { model.tab = 0 }
            )
        }
    }
}

struct LicensesView: View {
    @Environment(\.dismiss) private var dismiss

    private let bodyText = """
    ToolKit is an original product. The native app uses Apple system frameworks and the assets below.

    Watermelon UI
    The web interface adapts Watermelon UI components under the MIT license.

    Lucide
    Some interface icons follow the Lucide icon set, used under the ISC license.

    Generated artwork
    Tool icons and category illustrations are original artwork made for ToolKit.
    """

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(bodyText)
                    .font(.body)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .background(TKTheme.background)
            .navigationTitle("Licenses")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
                #else
                ToolbarItem(placement: .primaryAction) {
                    Button("Done") { dismiss() }
                }
                #endif
            }
        }
    }
}
