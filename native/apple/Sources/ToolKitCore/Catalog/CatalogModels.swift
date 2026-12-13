import Foundation

public enum OptionValue: Codable, Sendable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case list([String])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let l = try? c.decode([String].self) { self = .list(l); return }
        throw DecodingError.typeMismatch(OptionValue.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported option value"))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .list(let v): try c.encode(v)
        }
    }

    public var stringValue: String? {
        switch self {
        case .string(let v): return v
        case .number(let v): return v.truncatingRemainder(dividingBy: 1) == 0 && abs(v) < 9.0e15 ? String(Int64(v)) : String(v)
        case .bool(let v): return v ? "true" : "false"
        case .list(let v): return v.first
        }
    }
    public var doubleValue: Double? {
        switch self {
        case .number(let v): return v
        case .string(let v): return Double(v)
        case .bool(let v): return v ? 1 : 0
        case .list: return nil
        }
    }
    public var boolValue: Bool? {
        switch self {
        case .bool(let v): return v
        case .string(let v):
            if v == "true" { return true }
            if v == "false" { return false }
            return nil
        case .number(let v): return v != 0
        case .list: return nil
        }
    }
}

public struct OptionChoice: Codable, Sendable, Hashable {
    public let value: String
    public let label: String
}

public struct ShowWhen: Codable, Sendable, Hashable {
    public let key: String
    public let equals: OptionValue
}

public struct OptionSpec: Codable, Sendable, Hashable, Identifiable {
    public let key: String
    public let label: String
    public let type: String
    public let `default`: OptionValue?
    public let options: [OptionChoice]?
    public let min: Double?
    public let max: Double?
    public let step: Double?
    public let placeholder: String?
    public let help: String?
    public let resettable: Bool?
    public let showWhen: ShowWhen?
    public var id: String { key }
}

public enum InputKind: String, Codable, Sendable {
    case text, file, files, folder, camera, microphone, screen, none
}

public enum PreviewKind: String, Codable, Sendable {
    case none, text, html, image, pdf, table, chart, code, diff, color, audio, video, mixed
}

public struct ToolSpec: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let description: String
    public let category: String
    public let alsoIn: [String]?
    public let keywords: [String]
    public let input: InputKind
    public let accepts: [String]?
    public let multiple: Bool?
    public let impl: String
    public let preset: [String: OptionValue]?
    public let options: [OptionSpec]?
    public let preview: PreviewKind
    public let exports: [String]
    public let featured: Bool?
    public let quick: Bool?
    public let popular: Bool?
    public let action: String?
    public let hint: String?

    public func optionBag(userValues: [String: OptionValue] = [:]) -> OptionBag {
        var merged: [String: OptionValue] = [:]
        for o in options ?? [] {
            if let d = o.default { merged[o.key] = d }
        }
        if let preset {
            for (k, v) in preset { merged[k] = v }
        }
        for (k, v) in userValues { merged[k] = v }
        return OptionBag(values: merged)
    }
}

public struct CategoryMeta: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let label: String
    public let description: String
    public let count: Int
    public let index: Int
    public let accent: String
    public let tint: String
}

public struct CatalogFile: Codable, Sendable {
    public let schema: Int
    public let categories: [CategoryMeta]
    public let tools: [ToolSpec]
}
