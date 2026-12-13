import Foundation

// Static tables ported from web developer shared helpers.

enum EncodingTables {
    static let httpStatus: [(code: Int, name: String, usage: String)] = [
        (100, "Continue", "Server may expect more request headers."),
        (101, "Switching Protocols", "Protocol switch accepted."),
        (200, "OK", "Request succeeded."),
        (201, "Created", "New resource created."),
        (202, "Accepted", "Request accepted for processing."),
        (204, "No Content", "Success with no response body."),
        (206, "Partial Content", "Range request fulfilled."),
        (301, "Moved Permanently", "Resource has a new permanent URL."),
        (302, "Found", "Temporary redirect."),
        (304, "Not Modified", "Cached copy is still current."),
        (307, "Temporary Redirect", "Redirect preserves the method."),
        (308, "Permanent Redirect", "Redirect preserves the method permanently."),
        (400, "Bad Request", "Malformed request."),
        (401, "Unauthorized", "Authentication required."),
        (403, "Forbidden", "Access denied."),
        (404, "Not Found", "Resource does not exist."),
        (405, "Method Not Allowed", "Method not supported for this resource."),
        (409, "Conflict", "Request conflicts with current state."),
        (410, "Gone", "Resource is permanently removed."),
        (415, "Unsupported Media Type", "Payload type not supported."),
        (418, "I'm a teapot", "April Fools' joke status."),
        (422, "Unprocessable Entity", "Syntax is fine but validation failed."),
        (429, "Too Many Requests", "Rate limit exceeded."),
        (500, "Internal Server Error", "Unexpected server failure."),
        (501, "Not Implemented", "Server does not support the method."),
        (502, "Bad Gateway", "Upstream gateway error."),
        (503, "Service Unavailable", "Server temporarily unavailable."),
        (504, "Gateway Timeout", "Upstream did not respond in time."),
    ]

    static let mime: [(ext: String, type: String)] = [
        ("txt", "text/plain"), ("html", "text/html"), ("htm", "text/html"), ("css", "text/css"),
        ("js", "text/javascript"), ("mjs", "text/javascript"), ("json", "application/json"),
        ("xml", "application/xml"), ("csv", "text/csv"), ("md", "text/markdown"),
        ("svg", "image/svg+xml"), ("png", "image/png"), ("jpg", "image/jpeg"), ("jpeg", "image/jpeg"),
        ("gif", "image/gif"), ("webp", "image/webp"), ("avif", "image/avif"), ("ico", "image/x-icon"),
        ("pdf", "application/pdf"), ("zip", "application/zip"), ("gz", "application/gzip"),
        ("mp3", "audio/mpeg"), ("wav", "audio/wav"), ("mp4", "video/mp4"), ("webm", "video/webm"),
        ("woff2", "font/woff2"), ("ttf", "font/ttf"), ("wasm", "application/wasm"),
    ]

    static let headers: [(name: String, description: String)] = [
        ("Accept", "Content types the client can handle."),
        ("Accept-Encoding", "Compression algorithms the client supports."),
        ("Authorization", "Credentials for authenticated requests."),
        ("Cache-Control", "Caching directives for requests and responses."),
        ("Content-Type", "Media type of the request body."),
        ("Cookie", "Stored cookies sent with the request."),
        ("ETag", "Version identifier for cache validation."),
        ("Host", "Target host and port (HTTP/1.1 required)."),
        ("If-None-Match", "Conditional request using an ETag."),
        ("Origin", "Origin that initiated the request."),
        ("Referer", "Previous page URL."),
        ("Set-Cookie", "Server instruction to store a cookie."),
        ("User-Agent", "Client application identity."),
        ("X-Request-ID", "Correlation identifier for tracing."),
    ]

    static let morse: [UnicodeScalar: String] = {
        var table: [UnicodeScalar: String] = [:]
        let pairs: [(String, String)] = [
            ("A", ".-"), ("B", "-..."), ("C", "-.-."), ("D", "-.."), ("E", "."),
            ("F", "..-."), ("G", "--."), ("H", "...."), ("I", ".."), ("J", ".---"),
            ("K", "-.-"), ("L", ".-.."), ("M", "--"), ("N", "-."), ("O", "---"),
            ("P", ".--."), ("Q", "--.-"), ("R", ".-."), ("S", "..."), ("T", "-"),
            ("U", "..-"), ("V", "...-"), ("W", ".--"), ("X", "-..-"), ("Y", "-.--"),
            ("Z", "--.."), ("0", "-----"), ("1", ".----"), ("2", "..---"), ("3", "...--"),
            ("4", "....-"), ("5", "....."), ("6", "-...."), ("7", "--..."), ("8", "---.."),
            ("9", "----."), (".", ".-.-.-"), (",", "--..--"), ("?", "..--.."), ("!", "-.-.--"),
            ("/", "-..-."), ("'", ".----."), (":", "---..."), ("(", "-.--."), (")", "-.--.-"),
            ("&", ".-..."), ("=", "-...-"), ("+", ".-.-."), ("-", "-....-"), ("_", "..--.-"),
            ("\"", ".-..-."), ("$", "...-..-"), ("@", ".--.-."),
        ]
        for (key, value) in pairs {
            table[key.unicodeScalars.first!] = value
        }
        return table
    }()

    static let morseReverse: [String: String] = {
        var reversed: [String: String] = [:]
        for (scalar, code) in morse {
            reversed[code] = String(scalar)
        }
        return reversed
    }()
}
