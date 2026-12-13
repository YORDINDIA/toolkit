import SwiftUI

struct CategoryView: View {
    let categoryId: String
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var filter: ToolInputFilter = .all
    @State private var sort: ToolSort = .az

    private var meta: CategoryMeta? { model.category(categoryId) }

    private var tools: [ToolSpec] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = model.allTools.filter { tool in
            let inCategory = tool.category == categoryId || (tool.alsoIn ?? []).contains(categoryId)
            guard inCategory, filter.matches(tool.input) else { return false }
            guard !needle.isEmpty else { return true }
            return tool.name.lowercased().contains(needle)
                || tool.id.lowercased().contains(needle)
                || tool.description.lowercased().contains(needle)
        }
        return base.tkSorted(sort)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                header
                TKSearchField(placeholder: "Search \(meta?.label ?? "tools")", text: $query)
                filterBar
                HStack(alignment: .firstTextBaseline) {
                    Text("\(tools.count) tools")
                        .font(.headline)
                        .foregroundStyle(TKTheme.foreground)
                    Spacer()
                    sortMenu
                }
                if tools.isEmpty {
                    EmptyStateView(
                        art: "no-match",
                        title: "No tools here",
                        message: "Clear the search or choose another filter.",
                        actionTitle: "Reset",
                        action: {
                            query = ""
                            filter = .all
                        }
                    )
                } else {
                    ForEach(tools) { tool in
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
        .navigationTitle(meta?.label ?? categoryId.capitalized)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            CategoryArtView(id: categoryId, height: 140)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: TKCategory.style(categoryId).symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TKCategory.style(categoryId).accent)
                    Text(meta?.label ?? categoryId.capitalized)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(TKTheme.foreground)
                        .accessibilityIdentifier("category.title")
                    Spacer()
                    Text("\(tools.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(TKTheme.mutedForeground)
                }
                Text(meta?.description ?? "Local tools in this category.")
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
        .background(TKTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.card, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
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
}
