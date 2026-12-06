import AppKit
import SwiftUI
import Translation
import UniformTypeIdentifiers
import WebKit

/// Serves the bundled web build from the toolkit:// scheme. A file:// load cannot resolve
/// the build's root-absolute asset paths or its path-based routes.
@MainActor
private final class ToolkitSchemeHandler: NSObject, WKURLSchemeHandler {
    private static let knownMimeTypes: [String: String] = [
        "css": "text/css; charset=utf-8",
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "mjs": "text/javascript; charset=utf-8",
        "json": "application/json; charset=utf-8",
        "map": "application/json; charset=utf-8",
        "svg": "image/svg+xml",
        "txt": "text/plain; charset=utf-8",
        "wasm": "application/wasm",
        "webmanifest": "application/manifest+json; charset=utf-8",
        "woff": "font/woff",
        "woff2": "font/woff2",
        "xml": "application/xml; charset=utf-8",
    ]

    private let root: URL
    private let rootPath: String

    init(root: URL) {
        self.root = root.resolvingSymlinksInPath().standardizedFileURL
        self.rootPath = self.root.path.hasSuffix("/") ? self.root.path : self.root.path + "/"
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        guard let file = resolve(requestURL) else {
            respond(urlSchemeTask, url: requestURL, status: 404, mimeType: "text/plain; charset=utf-8", data: Data("Not found".utf8))
            return
        }
        do {
            let data = try Data(contentsOf: file)
            respond(urlSchemeTask, url: requestURL, status: 200, mimeType: Self.mimeType(for: file), data: data)
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func respond(_ task: WKURLSchemeTask, url: URL, status: Int, mimeType: String, data: Data) {
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": mimeType, "Content-Length": String(data.count)]
        ) else {
            task.didFailWithError(URLError(.cannotParseResponse))
            return
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    /// Maps a request path to a file under the web root. A route path returns the app shell, so the
    /// client router shows the matching page or the not-found view. A missing asset returns nil, which
    /// answers 404. A path that resolves outside the root, through a symbolic link or "..", also returns nil.
    private func resolve(_ requestURL: URL) -> URL? {
        let shell = root.appendingPathComponent("index.html")
        let path = requestURL.path.removingPercentEncoding ?? requestURL.path
        let relative = String(path.drop { $0 == "/" })
        guard !relative.isEmpty else { return shell }
        let candidate = root.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
        guard candidate.path.hasPrefix(rootPath) else { return nil }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), !isDirectory.boolValue {
            return candidate
        }
        let lastComponent = relative.split(separator: "/").last.map(String.init) ?? ""
        let extensionName = URL(fileURLWithPath: lastComponent).pathExtension.lowercased()
        let isAssetRequest = !path.hasSuffix("/") && !extensionName.isEmpty && extensionName != "html"
        return isAssetRequest ? nil : shell
    }

    private static func mimeType(for file: URL) -> String {
        let extensionName = file.pathExtension.lowercased()
        if let known = knownMimeTypes[extensionName] { return known }
        return UTType(filenameExtension: extensionName)?.preferredMIMEType ?? "application/octet-stream"
    }
}

/// Answers the WebKit callbacks that a bare web view leaves open: file pickers, downloads, and
/// links that leave the app. Without these, a file input or a download link does nothing.
@MainActor
private final class WebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    private static let developmentHost = "127.0.0.1"
    private static let developmentPort = 5190
    private var launcherMonitor: Any?
    private weak var launcherWebView: WKWebView?
    private var keepAwakeActivity: NSObjectProtocol?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "keepAwake", let enabled = message.body as? Bool else { return }
        if enabled {
            keepAwakeActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Toolkit Love Keep Awake")
        } else if let activity = keepAwakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            keepAwakeActivity = nil
        }
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        let isBundledApp = origin.protocol == "toolkit"
        let isLocalDevelopment = origin.protocol == "http" && origin.host == Self.developmentHost && origin.port == Self.developmentPort
        decisionHandler(isBundledApp || isLocalDevelopment ? .prompt : .deny)
    }

    func installLauncher(on webView: WKWebView) {
        launcherWebView = webView
        launcherMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard event.keyCode == 49, modifiers.contains([.control, .option]) else { return }
            Task { @MainActor [weak self] in
                NSApp.activate(ignoringOtherApps: true)
                guard let webView = self?.launcherWebView else { return }
                _ = try? await webView.evaluateJavaScript("window.dispatchEvent(new Event('lk:open-search'))")
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        guard let url = navigationAction.request.url, !Self.isAppURL(url) else {
            decisionHandler(.allow)
            return
        }
        Self.openInBrowser(url)
        decisionHandler(.cancel)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    /// A link with target="_blank" asks for a new window. Keep in-app links in this window and send the rest to the browser.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if Self.isAppURL(url) {
            webView.load(navigationAction.request)
        } else {
            Self.openInBrowser(url)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        if let window = webView.window {
            panel.beginSheetModal(for: window) { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        } else {
            panel.begin { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        }
    }

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor (URL?) -> Void
    ) {
        completionHandler(Self.uniqueDownloadURL(suggestedFilename: suggestedFilename))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        NSLog("Download failed: %@", error.localizedDescription)
    }

    private static func isAppURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        switch scheme {
        case "toolkit", "blob", "data", "about":
            return true
        case "http":
            return url.host == developmentHost && url.port == developmentPort
        default:
            return false
        }
    }

    private static func openInBrowser(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard ["http", "https", "mailto"].contains(scheme) else { return }
        _ = NSWorkspace.shared.open(url)
    }

    /// Saves to the Downloads folder. A name already in use gets a number, such as "file 2.png".
    private static func uniqueDownloadURL(suggestedFilename: String) -> URL {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let name = URL(fileURLWithPath: suggestedFilename).lastPathComponent
        let fileName = ["", "/", ".", ".."].contains(name) ? "Download" : name
        let base = (fileName as NSString).deletingPathExtension
        let fileExtension = (fileName as NSString).pathExtension
        var candidate = folder.appendingPathComponent(fileName)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = fileExtension.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(fileExtension)"
            candidate = folder.appendingPathComponent(numbered)
            index += 1
        }
        return candidate
    }
}

private struct ToolkitWebView: NSViewRepresentable {
    private static let appURL = URL(string: "toolkit://app/")!
    private static let developmentURL = URL(string: "http://127.0.0.1:5190/")!

    func makeCoordinator() -> WebCoordinator {
        WebCoordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()

        let webRoot = Bundle.main.resourceURL?.appendingPathComponent("dist", isDirectory: true)
        let hasBundledBuild = webRoot.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.html").path) } ?? false
        if let webRoot, hasBundledBuild {
            configuration.setURLSchemeHandler(ToolkitSchemeHandler(root: webRoot), forURLScheme: "toolkit")
        }

        // Marks the page so the CSS hides the web title bar. The app draws its own window title bar.
        configuration.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.classList.add('native-window');",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        let webView = WKWebView(frame: .zero, configuration: configuration)
        configuration.userContentController.add(context.coordinator, name: "keepAwake")
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = "ToolkitLoveMac/1.0 macOS"
        context.coordinator.installLauncher(on: webView)
        webView.load(URLRequest(url: hasBundledBuild ? Self.appURL : Self.developmentURL))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}
}

@main
struct ToolkitLoveMacApp: App {
    @StateObject private var nativeTools = NativeMacTools()

    var body: some Scene {
        WindowGroup("Toolkit Love") {
            if #available(macOS 15.0, *) {
                ToolkitWebView()
                    .translationTask(nativeTools.translationConfiguration) { session in
                        await nativeTools.translate(using: session)
                    }
                    .frame(minWidth: 1080, minHeight: 700)
                    .environmentObject(nativeTools)
            } else {
                ToolkitWebView()
                    .frame(minWidth: 1080, minHeight: 700)
                    .environmentObject(nativeTools)
            }
        }
        .defaultSize(width: 1280, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("Mac Tools") {
                Button(nativeTools.keepAwake ? "Stop Keeping Awake" : "Keep Awake") {
                    nativeTools.toggleKeepAwake()
                }
                .keyboardShortcut("k", modifiers: [.control, .option])
                Divider()
                Button("Extract Text from Image…") { nativeTools.extractTextFromImage() }
                Button("Transcribe Audio…") { nativeTools.transcribeAudio() }
                Button("Clean Up Audio…") { nativeTools.cleanUpAudio() }
                Button("Merge Videos…") { nativeTools.mergeVideos() }
                Button("Replace Video Audio…") { nativeTools.replaceVideoAudio() }
                Button("Burn In Subtitles…") { nativeTools.burnSubtitles() }
                Button("Download Video from URL…") { nativeTools.downloadVideo() }
                Button(nativeTools.dictating ? "Stop Dictation" : "Dictate") { nativeTools.toggleDictation() }
                Button("Search Files…") { nativeTools.searchFiles() }
                Button("Summarize Clipboard") { nativeTools.summarizeClipboard() }
                Divider()
                Button("Choose Output Folder…") { nativeTools.chooseOutputFolder() }
                Button("Install FFmpeg with Homebrew…") { nativeTools.installFFmpeg() }
                if #available(macOS 14.0, *) {
                    Button("Download Local AI Models…") { nativeTools.downloadAIModels() }
                }
                if #available(macOS 15.0, *) {
                    Button("Translate Clipboard…") { nativeTools.translateClipboard() }
                }
            }
        }
    }
}
