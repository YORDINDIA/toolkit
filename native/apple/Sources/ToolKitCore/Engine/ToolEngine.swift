import Foundation

public struct OptionBag: Sendable, Hashable {
    public var values: [String: OptionValue]
    public init(values: [String: OptionValue] = [:]) { self.values = values }

    public func string(_ key: String, default fallback: String = "") -> String {
        values[key]?.stringValue ?? fallback
    }
    public func double(_ key: String, default fallback: Double = 0) -> Double {
        values[key]?.doubleValue ?? fallback
    }
    public func int(_ key: String, default fallback: Int = 0) -> Int {
        Int(values[key]?.doubleValue ?? Double(fallback))
    }
    public func bool(_ key: String, default fallback: Bool = false) -> Bool {
        values[key]?.boolValue ?? fallback
    }
    public func list(_ key: String) -> [String] {
        if case .list(let v) = values[key] { return v }
        return []
    }
    public mutating func set(_ key: String, _ value: OptionValue) { values[key] = value }
}

public struct NamedBytes: Sendable, Hashable {
    public let name: String
    public let data: Data
    public let typeIdentifier: String?
    public init(name: String, data: Data, typeIdentifier: String? = nil) {
        self.name = name
        self.data = data
        self.typeIdentifier = typeIdentifier
    }
}

public struct ToolInput: Sendable {
    public let slug: String
    public let text: String?
    public let files: [NamedBytes]
    public let options: OptionBag
    public let locale: String
    public init(slug: String, text: String? = nil, files: [NamedBytes] = [], options: OptionBag = OptionBag(), locale: String = "en") {
        self.slug = slug
        self.text = text
        self.files = files
        self.options = options
        self.locale = locale
    }
}

public enum MetadataValue: Sendable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
}

public struct PreviewPayload: Sendable {
    public let kind: PreviewKind
    public let text: String?
    public let html: String?
    public let data: Data?
    public let mime: String?
    public let width: Int?
    public let height: Int?
    public let caption: String?
    public init(kind: PreviewKind, text: String? = nil, html: String? = nil, data: Data? = nil, mime: String? = nil, width: Int? = nil, height: Int? = nil, caption: String? = nil) {
        self.kind = kind
        self.text = text
        self.html = html
        self.data = data
        self.mime = mime
        self.width = width
        self.height = height
        self.caption = caption
    }
    public static func text(_ t: String, kind: PreviewKind = .text) -> PreviewPayload {
        PreviewPayload(kind: kind, text: t)
    }
}

public struct ToolOutput: Sendable {
    public var text: String?
    public var preview: PreviewPayload?
    public var files: [NamedBytes]
    public var metadata: [String: MetadataValue]
    public var notice: String?
    public init(text: String? = nil, preview: PreviewPayload? = nil, files: [NamedBytes] = [], metadata: [String: MetadataValue] = [:], notice: String? = nil) {
        self.text = text
        self.preview = preview
        self.files = files
        self.metadata = metadata
        self.notice = notice
    }
    public static func text(_ t: String, kind: PreviewKind = .text) -> ToolOutput {
        let p = PreviewPayload.text(t, kind: kind)
        return ToolOutput(text: t, preview: p)
    }
}

public enum EngineError: LocalizedError, Sendable, Equatable {
    case unsupported(slug: String, reason: String)
    case invalidInput(slug: String, message: String)
    case tooLarge(slug: String, message: String)
    case cancelled
    case ioFailure(message: String)

    public var code: String {
        switch self {
        case .unsupported: return "unsupported"
        case .invalidInput: return "malformed"
        case .tooLarge: return "too-large"
        case .cancelled: return "cancelled"
        case .ioFailure: return "io"
        }
    }
    public var errorDescription: String? {
        switch self {
        case .unsupported(_, let r): return r
        case .invalidInput(_, let m): return m
        case .tooLarge(_, let m): return m
        case .cancelled: return "Cancelled."
        case .ioFailure(let m): return m
        }
    }
    public func throwIfCancelled() throws {
        if Task.isCancelled { throw EngineError.cancelled }
    }
}

public protocol ProgressSink: Sendable {
    func report(_ fraction: Double, _ label: String?) async
    var isCancelled: Bool { get }
}

public struct NullProgressSink: ProgressSink {
    public init() {}
    public func report(_ fraction: Double, _ label: String?) async {}
    public var isCancelled: Bool { Task.isCancelled }
}

/// Thread-safe cancellation token shared between the UI and an engine that
/// runs in a detached task. `Task.isCancelled` is false inside a detached
/// task even after the caller's task is cancelled, so cancellation must be
/// carried explicitly.
public final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    public init() {}
    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

public final class CallbackProgressSink: @unchecked Sendable, ProgressSink {
    private let handler: @Sendable (Double, String?) -> Void
    private let cancellationCheck: @Sendable () -> Bool
    public init(
        isCancelled: @escaping @Sendable () -> Bool = { Task.isCancelled },
        handler: @escaping @Sendable (Double, String?) -> Void
    ) {
        self.cancellationCheck = isCancelled
        self.handler = handler
    }
    public func report(_ fraction: Double, _ label: String?) async { handler(fraction, label) }
    public var isCancelled: Bool { cancellationCheck() || Task.isCancelled }
}

public protocol ToolEngine: Sendable {
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput
}

public extension ToolEngine {
    func run(_ input: ToolInput) async throws -> ToolOutput {
        try await run(input, progress: NullProgressSink())
    }
}

/// Engine for a slug with no native implementation yet. Renders an honest
/// unavailable state; never returns empty success.
public struct UnsupportedEngine: ToolEngine {
    public let slug: String
    public let reason: String
    public init(slug: String, reason: String = "This tool is not available in the native app yet.") {
        self.slug = slug
        self.reason = reason
    }
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        throw EngineError.unsupported(slug: slug, reason: reason)
    }
}
