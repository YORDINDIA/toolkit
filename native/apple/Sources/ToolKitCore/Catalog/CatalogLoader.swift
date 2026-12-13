import Foundation

public enum CatalogError: LocalizedError, Sendable {
    case missingResource
    case decodeFailed(String)
    public var errorDescription: String? {
        switch self {
        case .missingResource: return "The tool catalog is missing from the app bundle."
        case .decodeFailed(let m): return "The tool catalog could not be read: \(m)"
        }
    }
}

public enum CatalogLoader {
    public static var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }

    public static func load(bundle: Bundle = resourceBundle) throws -> CatalogFile {
        guard let url = bundle.url(forResource: "catalog.v1", withExtension: "json") else {
            throw CatalogError.missingResource
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(CatalogFile.self, from: data)
        } catch let e as CatalogError {
            throw e
        } catch {
            throw CatalogError.decodeFailed(error.localizedDescription)
        }
    }
}
