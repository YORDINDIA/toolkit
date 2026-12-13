import SwiftUI

struct BrowseView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var filter: ToolInputFilter = .all
    @State private var sort: ToolSort = .az

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filtered: [ToolSpec] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = model.allTools.filter { tool in
            guard filter.matches(tool.input) else { return false }
            guard !needle.isEmpty else { return true }
            return tool.name.lowercased().contains(needle)
                || tool.id.lowercased().contains(needle)
                || tool.description.lowercased().contains(needle)
                || tool.keywords.contains { $0.lowercased().contains(needle) }
        }
        return base.tkSorted(sort)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                TKSearchField(placeholder: "Search all \(model.allTools.count) tools", text: $query)
                filterBar
                if !isSearching && filter == .all {
                    categoryGrid
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(isSearching ? "Results" : "All tools")
                        .font(.headline)
                        .foregroundStyle(TKTheme.foreground)
                    Text("\(filtered.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(TKTheme.mutedForeground)
                    Spacer()
                    sortMenu
                }
                if filtered.isEmpty {
                    EmptyStateView(
                        art: "no-match",
                        title: "No tools match",
                        message: "Change the filter or clear the search.",
                        actionTitle: "Reset filters",
                        action: resetFilters
                    )
                } else {
                    ForEach(filtered) { tool in
                        NavigationLink(value: AppRoute.tool(tool.id)) {
                            ToolRowView(spec: tool)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("open-" + tool.id)
                        Divider().overlay(TKTheme.border)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 96)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(TKTheme.background)
        .navigationTitle("Browse")
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ToolInputFilter.allCases) { item in
                    TKFilterChip(title: item.label, selected: filter == item) {
                        filter = item
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var sortMenu: some View {
        Menu {
            ForEach(ToolSort.allCases) { option in
                Button {
                    sort = option
                } label: {
                    Label(option.label, systemImage: sort == option ? "checkmark" : option.symbol)
                }
            }
        } label: {
            Label(sort.label, systemImage: "arrow.up.arrow.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.accentInk)
        }
    }

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Categories")
                .font(.headline)
                .foregroundStyle(TKTheme.foreground)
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

    private func resetFilters() {
        query = ""
        filter = .all
        sort = .az
    }
}
