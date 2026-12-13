import Foundation

public enum FilesPackage {
    public static func engines() -> [String: any ToolEngine] {
        let inspector = FxFileInspectorEngine()
        let zip = FxZipToolEngine()
        return [
            "batch-rename": FxBatchRenameEngine(),
            "duplicate-files": inspector,
            "file-compare": inspector,
            "file-inspector": inspector,
            "file-size-analyzer": inspector,
            "file-type-detector": inspector,
            "folder-inspector": inspector,
            "zip-browser": zip,
            "zip-create": zip,
            "zip-tool": zip,
        ]
    }
}
