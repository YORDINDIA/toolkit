import SwiftUI

@main
struct ToolKitApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ToolCatalog()
            }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 420)
            #endif
        }
    }
}

private struct ToolCatalog: View {
    @State private var query = ""
    var matches: [LocalTool] { LocalTool.allCases.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.rawValue.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        List {
            Section("Available on this device") {
                if matches.isEmpty { Text("No tools match your search.").foregroundStyle(.secondary) }
                ForEach(matches) { tool in
                    NavigationLink(tool.title, value: tool)
                        .accessibilityIdentifier("open-" + tool.rawValue)
                }
            }
        }
        .navigationTitle("ToolKit")
        .searchable(text: $query, prompt: "Search local tools")
        .navigationDestination(for: LocalTool.self) { tool in ToolEditor(tool: tool).id(tool) }
    }
}
