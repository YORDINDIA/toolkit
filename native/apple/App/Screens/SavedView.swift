import SwiftUI

struct SavedView: View {
    @EnvironmentObject private var model: AppModel
    @State private var section = 0
    @State private var confirmClear = false
    @State private var confirmErase = false

    private var names: [String] {
        section == 0 ? model.favorites : model.recents
    }

    private var specs: [ToolSpec] { model.specs(for: names) }

    private var emptyTitle: String {
        section == 0 ? "No favorites yet" : "No recent tools"
    }

    private var emptyMessage: String {
        section == 0
            ? "Open a tool and tap the star to keep it here."
            : "Tools you run appear here so you can return to them."
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Saved", selection: $section) {
                Text("Favorites").tag(0)
                Text("Recent").tag(1)
            }
            .pickerStyle(.segmented)
            .tint(TKTheme.accentInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if specs.isEmpty {
                ScrollView {
                    EmptyStateView(
                        art: "empty",
                        title: emptyTitle,
                        message: emptyMessage,
                        actionTitle: "Browse tools",
                        action: { model.tab = 1 }
                    )
                    .padding(.top, 40)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TKTheme.background)
            } else {
                List {
                    ForEach(specs) { tool in
                        NavigationLink(value: AppRoute.tool(tool.id)) {
                            ToolRowView(spec: tool)
                        }
                        .listRowBackground(TKTheme.card)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                if section == 0 {
                                    model.toggleFavorite(tool.id)
                                } else {
                                    model.removeRecent(tool.id)
                                }
                            } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                        .accessibilityIdentifier("open-" + tool.id)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(TKTheme.background)
            }
        }
        .navigationTitle("Saved")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if section == 1 {
                        Button("Clear recent tools", role: .destructive) { confirmClear = true }
                    }
                    Button("Erase all local data", role: .destructive) { confirmErase = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Clear recent tools?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { model.clearRecents() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recent tool names are removed. Favorites stay.")
        }
        .alert("Erase all local data?", isPresented: $confirmErase) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { _ = model.eraseAll() }
        } message: {
            Text("Favorites, recent tools, and settings are deleted. This cannot be undone.")
        }
    }
}
