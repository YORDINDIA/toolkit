import Foundation

enum ToolInputFilter: String, CaseIterable, Identifiable {
    case all, text, files, media, none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .text: return "Text"
        case .files: return "Files"
        case .media: return "Camera"
        case .none: return "No input"
        }
    }

    func matches(_ kind: InputKind) -> Bool {
        switch self {
        case .all: return true
        case .text: return kind == .text
        case .files: return kind == .file || kind == .files || kind == .folder
        case .media: return kind == .camera || kind == .microphone || kind == .screen
        case .none: return kind == .none
        }
    }
}

enum ToolSort: String, CaseIterable, Identifiable {
    case az, featured, category

    var id: String { rawValue }

    var label: String {
        switch self {
        case .az: return "A to Z"
        case .featured: return "Featured first"
        case .category: return "Category"
        }
    }

    var symbol: String {
        switch self {
        case .az: return "textformat.abc"
        case .featured: return "sparkles"
        case .category: return "square.grid.2x2"
        }
    }
}

extension Array where Element == ToolSpec {
    func tkSorted(_ sort: ToolSort) -> [ToolSpec] {
        sorted { lhs, rhs in
            switch sort {
            case .az:
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .featured:
                let lf = (lhs.featured ?? false) ? 1 : 0
                let rf = (rhs.featured ?? false) ? 1 : 0
                if lf != rf { return lf > rf }
                let lp = (lhs.popular ?? false) ? 1 : 0
                let rp = (rhs.popular ?? false) ? 1 : 0
                if lp != rp { return lp > rp }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .category:
                if lhs.category != rhs.category { return lhs.category < rhs.category }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }
}
