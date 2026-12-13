import Foundation

/// Injectable transport so tests stub responses without network.
public protocol RuntimeHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionRuntimeHttpTransport: RuntimeHTTPTransport {
    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw EngineError.ioFailure(message: "Response was not an HTTP response.")
        }
        return (data, http)
    }
}

public struct HttpClientEngine: ToolEngine {
    public let transport: any RuntimeHTTPTransport
    public init(transport: any RuntimeHTTPTransport) { self.transport = transport }
    public init() { self.transport = URLSessionRuntimeHttpTransport() }

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let slug = "http-client"
        // The generic generators share the http-client option shape; an
        // explicit `target` preset other than http-client means the caller
        // routed here by impl id, so the slug stays authoritative.
        let spec = try rhRequestFrom(input, slug: slug)

        guard let url = URL(string: spec.url),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "A valid http:// or https:// URL is required.")
        }
        let method = spec.method
        let validMethod = !method.isEmpty && method.allSatisfy { $0.isLetter || $0.isNumber || "-_".contains($0) }
        guard validMethod else {
            throw EngineError.invalidInput(slug: slug, message: "Invalid HTTP method '\(method)'.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        let timeout = rhSopt(input, "timeout")
        if !timeout.isEmpty, let seconds = Double(timeout), seconds > 0 {
            request.timeoutInterval = seconds
        }
        for (k, v) in spec.headers { request.setValue(v, forHTTPHeaderField: k) }
        if !spec.body.isEmpty { request.httpBody = Data(spec.body.utf8) }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let e as EngineError {
            throw e
        } catch {
            if Task.isCancelled || progress.isCancelled { throw EngineError.cancelled }
            if let urlError = error as? URLError, urlError.code == .timedOut {
                throw EngineError.invalidInput(slug: slug, message: "Request timed out.")
            }
            throw EngineError.ioFailure(message: "Request failed: \(error.localizedDescription)")
        }
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }

        let bodyText = String(decoding: data, as: UTF8.self)
        let sortedHeaders = response.allHeaderFields.map { ("\($0.key)", "\($0.value)") }.sorted { $0.0 < $1.0 }
        let statusText = HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
        var lines = ["Status: \(response.statusCode) \(statusText)", "Headers:"]
        for (k, v) in sortedHeaders { lines.append("\(k): \(v)") }
        lines.append("")
        lines.append(bodyText)
        let text = lines.joined(separator: "\n")

        var metadata: [String: MetadataValue] = [
            "statusCode": .number(Double(response.statusCode)),
            "url": .string(spec.url),
            "method": .string(method),
            "headerCount": .number(Double(sortedHeaders.count)),
        ]
        if let mime = response.mimeType { metadata["mimeType"] = .string(mime) }
        if response.expectedContentLength >= 0 {
            metadata["contentLength"] = .number(Double(response.expectedContentLength))
        }
        await progress.report(1, "Done")
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .text, text: text),
            metadata: metadata,
            notice: response.statusCode >= 400 ? "Server returned status \(response.statusCode)." : nil
        )
    }
}
