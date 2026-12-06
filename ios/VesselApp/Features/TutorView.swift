import SwiftUI
import WebKit
import UIKit

@MainActor struct TutorView: View {
    @EnvironmentObject private var sync: VesselSyncClient
    @EnvironmentObject private var nav: VesselNavigation
    @Environment(\.openURL) private var openURL
    @StateObject private var browser = TutorBrowser()

    var body: some View {
        Group {
            if let url = sync.config.tutorPage {
                VStack(spacing: 0) {
                    HStack(spacing: 17) {
                        Image(systemName: "network").foregroundStyle(VesselTheme.mint)
                        Text(url.host ?? "").font(.caption.monospaced()).lineLimit(1)
                        Spacer()
                        Button { browser.load(url, force: true) } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("刷新")
                        Menu {
                            Button("用 Safari 打开") { openURL(url) }
                            ShareLink(item: url) { Label("分享地址", systemImage: "square.and.arrow.up") }
                        } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("打开或分享")
                        settings
                    }.padding(12).background(VesselTheme.card)
                    ZStack {
                        TutorWebView(webView: browser.webView)
                        if browser.unreachable {
                            VStack(spacing: 16) {
                                Image(systemName: "network.slash").font(.largeTitle).foregroundStyle(VesselTheme.apricot)
                                Text("暂时连不上电脑").font(.title3.bold())
                                Text("请确认电脑在线，隧道仍在运行。").font(.subheadline)
                                Button("重试") { browser.load(url, force: true) }.buttonStyle(DuskButton(primary: true))
                                Button("刷新云端隧道地址") { refreshTunnel() }.buttonStyle(DuskButton())
                            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(VesselTheme.canvas)
                        } else if browser.loading {
                            ProgressView().padding(12).background(.ultraThinMaterial, in: Capsule())
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Image(systemName: "book.pages").font(.largeTitle).foregroundStyle(VesselTheme.mint)
                        Text("家教工作台").font(.title.bold())
                        Text("在电脑上运行快捷隧道启动脚本（如启动家教手机隧道.cmd）后，这里会自动发现最新地址；也可以在设置里手动填写临时隧道地址。当前离线不影响「当前 / 计时 / 容器」正常使用。")
                            .font(.subheadline).foregroundStyle(VesselTheme.muted)
                        HStack(spacing: 10) {
                            Button("刷新同步状态") { refreshTunnel() }.buttonStyle(DuskButton(primary: true, fullWidth: true))
                            Button("前往设置") { nav.sheet = .settings }.buttonStyle(DuskButton(fullWidth: true))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).vesselCard(accent: VesselTheme.mint).padding().frame(maxWidth: 600)
                }.frame(maxWidth: .infinity)
            }
        }.background(DuskBackdrop()).navigationTitle("家教").navigationBarTitleDisplayMode(.inline)
            .task(id: sync.config.tutorPage) {
                if let url = sync.config.tutorPage { browser.load(url) } else { browser.disconnect() }
            }
            .sheet(item: $browser.sharedFile, onDismiss: browser.finishShare) { item in
                TutorActivity(file: item.url)
            }
            .alert("下载未完成", isPresented: $browser.downloadFailed) { Button("知道了") {} }
    }

    private var settings: some View {
        Button { nav.sheet = .settings } label: { Image(systemName: "gearshape") }.accessibilityLabel("设置")
    }

    private func refreshTunnel() {
        if sync.config.baseURLString.isEmpty { nav.sheet = .settings; return }
        Task {
            await sync.synchronize(pullOnly: true)
            if let url = sync.config.tutorPage { browser.load(url, force: true) }
        }
    }
}

private struct TutorWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct TutorActivity: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor final class TutorBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate {
    struct SharedFile: Identifiable { let id = UUID(); let url: URL }
    @Published private(set) var loading = false
    @Published private(set) var unreachable = false
    @Published var downloadFailed = false
    @Published var sharedFile: SharedFile?
    private var requested: URL?
    private var downloads: [ObjectIdentifier: URL] = [:]
    private var shareQueue: [URL] = []
    private var sharing: URL?
    private lazy var downloadRoot = FileManager.default.temporaryDirectory.appendingPathComponent("VesselTutor", isDirectory: true)

    lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .clear
        return view
    }()

    func load(_ url: URL, force: Bool = false) {
        guard force || requested != url else { return }
        requested = url
        unreachable = false
        loading = true
        webView.load(URLRequest(url: url, cachePolicy: force ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy, timeoutInterval: 20))
    }

    func disconnect() {
        guard requested != nil else { return }
        webView.stopLoading()
        requested = nil
        loading = false
        unreachable = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loading = false; unreachable = true }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == WKError.errorDomain && ns.code == 102 { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        loading = false
        unreachable = true
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload || action.request.url?.scheme == "blob" { return .download }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let http = response.response as? HTTPURLResponse
        if response.isForMainFrame, let status = http?.statusCode, status >= 400 {
            loading = false; unreachable = true
            return .cancel
        }
        return Self.isDownload(response.response, canShow: response.canShowMIMEType) ? .download : .allow
    }

    static func isDownload(_ response: URLResponse, canShow: Bool) -> Bool {
        let http = response as? HTTPURLResponse
        let disposition = http?.value(forHTTPHeaderField: "Content-Disposition")?.trimmingCharacters(in: .whitespaces) ?? ""
        let ext = response.url?.pathExtension.lowercased() ?? ""
        let nameExt = (response.suggestedFilename as NSString?)?.pathExtension.lowercased() ?? ""
        let types = ["pdf", "mp3", "zip", "docx"]
        let mime = ["application/pdf", "audio/mpeg", "application/zip", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"]
        return !canShow || disposition.lowercased().hasPrefix("attachment") || types.contains(ext) ||
            types.contains(nameExt) || mime.contains(response.mimeType?.lowercased() ?? "")
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        loading = false; download.delegate = self
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        loading = false; download.delegate = self
    }

    static func safeName(_ suggestion: String) -> String {
        let leaf = (suggestion.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
        let clean = leaf.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty || clean.hasPrefix(".") || clean == "/" ? "下载文件" : clean
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let dir = downloadRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent(Self.safeName(suggestedFilename))
            downloads[ObjectIdentifier(download)] = file
            return file
        } catch { downloadFailed = true; return nil }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        shareQueue.append(file)
        presentNext()
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let file = downloads.removeValue(forKey: ObjectIdentifier(download)) { removeDownload(file) }
        downloadFailed = true
    }
    private func presentNext() {
        guard sharing == nil, !shareQueue.isEmpty else { return }
        let file = shareQueue.removeFirst()
        sharing = file
        sharedFile = SharedFile(url: file)
    }
    func finishShare() {
        if let file = sharing { removeDownload(file) }
        sharing = nil
        presentNext()
    }
    private func removeDownload(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}
