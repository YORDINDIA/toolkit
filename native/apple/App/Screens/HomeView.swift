import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var matches: [ToolSpec] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        return model.allTools
            .filter { tool in
                tool.name.lowercased().contains(needle)
                    || tool.id.lowercased().contains(needle)
                    || tool.description.lowercased().contains(needle)
                    || tool.keywords.contains { $0.lowercased().contains(needle) }
            }
            .sorted { lhs, rhs in
                let lf = (lhs.featured ?? false) ? 1 : 0
                let rf = (rhs.featured ?? false) ? 1 : 0
                if lf != rf { return lf > rf }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    private var favoriteSpecs: [ToolSpec] {
        model.specs(for: model.favorites)
    }

    private var recentSpecs: [ToolSpec] {
        model.specs(for: model.recents)
    }

    private var suggestedSpecs: [ToolSpec] {
        var seen = Set<String>()
        var out: [ToolSpec] = []
        let seed = model.allTools.filter { ($0.featured ?? false) || ($0.quick ?? false) || ($0.popular ?? false) }
        for tool in seed where seen.insert(tool.id).inserted {
            out.append(tool)
            if out.count == 8 { break }
        }
        return out
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if let error = model.loadError {
                    ErrorBanner(message: error)
                }
                TKSearchField(placeholder: "Search \(model.allTools.count) tools", text: $query)
                if isSearching {
                    searchResults
                } else {
                    hero
                    if !favoriteSpecs.isEmpty { toolRail(title: "Your tools", specs: favoriteSpecs) }
                    if !recentSpecs.isEmpty { toolRail(title: "Recent", specs: recentSpecs) }
                    if favoriteSpecs.isEmpty && recentSpecs.isEmpty { toolRail(title: "Popular tools", specs: suggestedSpecs) }
                    categoryGrid
                    privacyBand
                    footer
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 96)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(TKTheme.background)
        .navigationTitle("ToolKit")
    }

    // MARK: Hero

    private var hero: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                LocalBadge()
                Text("Everything. On device.")
                    .font(.system(.title2, design: .default).weight(.bold))
                    .foregroundStyle(TKTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(model.allTools.count) tools for files, text, images, PDFs, audio, and video. No uploads. No account.")
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button {
                        model.tab = 1
                    } label: {
                        Label("Browse", systemImage: "square.grid.2x2")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TKTheme.accentInk)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    Button {
                        model.tab = 2
                    } label: {
                        Label("Saved", systemImage: "star")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(TKTheme.accentInk)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

            Spacer(minLength: 0)

            if let art = TKArt.art("home-hero") {
                Image(tkImage: art)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 118, height: 156)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(TKTheme.border, lineWidth: 0.5)
                    )
                    .accessibilityHidden(true)
            }
        }
        .padding(16)
        .background(TKTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
    }

    // MARK: Search

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(matches.count) results")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.mutedForeground)
            if matches.isEmpty {
                EmptyStateView(
                    art: "no-match",
                    title: "No tools match",
                    message: "Try a shorter word, a file type, or a tool name.",
                    actionTitle: "Clear search",
                    action: { query = "" }
                )
            } else {
                ForEach(matches) { tool in
                    NavigationLink(value: AppRoute.tool(tool.id)) {
                        ToolRowView(
                            spec: tool,
                            showsCategory: true,
                            categoryLabel: model.categoryLabel(tool.category)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("open-" + tool.id)
                    Divider().overlay(TKTheme.border)
                }
            }
        }
    }

    // MARK: Rails

    private func toolRail(title: String, specs: [ToolSpec]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(TKTheme.foreground)
                Spacer()
                Button("See all") { model.tab = 2 }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TKTheme.accentInk)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(specs) { tool in
                        NavigationLink(value: AppRoute.tool(tool.id)) {
                            QuickToolCard(spec: tool)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("open-" + tool.id)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: Categories

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Browse categories")
                    .font(.headline)
                    .foregroundStyle(TKTheme.foreground)
                Spacer()
                Text("\(model.categories.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TKTheme.mutedForeground)
            }
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                ForEach(model.categories) { category in
                    NavigationLink(value: AppRoute.category(category.id)) {
                        CategoryTile(category: category)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("category-" + category.id)
                }
            }
        }
    }

    // MARK: Privacy

    private var privacyBand: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Private by default", systemImage: "lock.shield")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TKTheme.foreground)
                Text("Files are processed on this iPhone. Nothing is uploaded, and no account is needed.")
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                Button("How it works") { model.tab = 3 }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TKTheme.accentInk)
            }
            Spacer(minLength: 0)
            if let art = TKArt.art("spot-privacy") {
                Image(tkImage: art)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
            }
        }
        .padding(16)
        .background(TKTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ToolKit \(model.version) (\(model.build))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.mutedForeground)
            Text("\(model.allTools.count) tools. \(model.categories.count) categories. Zero uploads.")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

private struct QuickToolCard: View {
    let spec: ToolSpec

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ToolIconView(slug: spec.id, category: spec.category, size: 46)
            Text(spec.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.foreground)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 92, alignment: .leading)
        }
        .padding(12)
        .frame(width: 116, height: 122, alignment: .topLeading)
        .background(TKTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
    }
}
