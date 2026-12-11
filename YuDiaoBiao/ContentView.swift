import SwiftUI
import WebKit

/// 荣威预调表 1.0：全屏打开腾讯文档在线表格，登录和编辑都在腾讯文档网页里完成。
/// 登录态存在 WKWebView 的默认数据存储（Cookie）里，下次打开不用重新登录。
let documentURL = URL(string: "https://docs.qq.com/sheet/DTnZTUGhXdHpzS01x?tab=BB08J2")!

struct ContentView: View {
    @StateObject private var model = WebViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                DocWebView(model: model)
                    .ignoresSafeArea(edges: .bottom)

                if model.isLoading && model.loadError == nil {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在打开文档…")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .padding(24)
                    .background(Color(.systemBackground).opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                if let error = model.loadError {
                    VStack(spacing: 16) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 44))
                            .foregroundColor(.secondary)
                        Text("文档没打开")
                            .font(.system(size: 17, weight: .semibold))
                        Text(error)
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重新加载") {
                            model.reload()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(24)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(radius: 8)
                    .padding(.horizontal, 32)
                }

                // 微信扫码登录页的提示：网页版微信登录是扫码，不是跳微信 App。
                if model.showWeChatQRHelp && !model.qrHelpDismissed {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "qrcode.viewfinder")
                                .foregroundColor(.green)
                            Text("微信登录请扫码")
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Button(action: { model.qrHelpDismissed = true }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text("用另一台手机的微信扫屏幕上的二维码；或长按二维码保存到相册，再到微信“扫一扫”里从相册选择。扫完这里会自动进入文档。")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    .padding(14)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .shadow(radius: 6)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .navigationTitle("荣威预调表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(action: { model.goBack() }) {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!model.canGoBack)
                    Button(action: { model.goForward() }) {
                        Image(systemName: "chevron.forward")
                    }
                    .disabled(!model.canGoForward)
                    Spacer()
                    Button(action: { model.reload() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    ShareLink(item: documentURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}

// MARK: - 网页状态

final class WebViewModel: ObservableObject {
    weak var webView: WKWebView?
    @Published var isLoading = true
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var loadError: String?
    /// 当前在微信扫码登录页（open.weixin.qq.com）时显示扫码提示；点过“知道了”后本次启动不再弹。
    @Published var showWeChatQRHelp = false
    var qrHelpDismissed = false

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }

    func reload() {
        loadError = nil
        webView?.reload()
    }

    func refreshNavigationState() {
        guard let webView else { return }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }
}

// MARK: - WKWebView

struct DocWebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 默认数据存储：登录 Cookie 持久化，下次打开仍是已登录状态。
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.model.webView = webView
        webView.load(URLRequest(url: documentURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let model: WebViewModel

        init(model: WebViewModel) {
            self.model = model
        }

        // MARK: 导航策略

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "http" || scheme == "https" {
                decisionHandler(.allow)
                return
            }
            // 微信 / QQ 等 App 间跳转（如扫码登录）：交给系统打开对应 App，
            // 用户在那边完成授权后回到本 App，网页继续走登录流程。
            if scheme == "weixin" || scheme == "mqq" || scheme == "mqqapi" {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        // target="_blank" 的链接（如登录页弹新窗口）在同一个网页里打开；
        // 但 weixin://、mqq:// 这类 App 跳转地址网页打不开，要交给系统调起对应 App。
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = navigationAction.request.url else { return nil }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "weixin" || scheme == "mqq" || scheme == "mqqapi" {
                UIApplication.shared.open(url)
                return nil
            }
            if scheme == "http" || scheme == "https" {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        // MARK: 加载状态

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.isLoading = true
            model.loadError = nil
            model.showWeChatQRHelp = false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.isLoading = false
            model.refreshNavigationState()
            // 微信扫码登录页（open.weixin.qq.com）：网页版微信登录是扫码，
            // 不是跳微信 App，弹出提示告诉用户怎么扫。
            model.showWeChatQRHelp = webView.url?.host == "open.weixin.qq.com"
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            // 用户主动取消不算失败；其余按失败处理。
            if (error as NSError).code == NSURLErrorCancelled { return }
            fail(error)
        }

        private func fail(_ error: Error) {
            model.isLoading = false
            model.refreshNavigationState()
            model.loadError = friendlyMessage(for: error)
        }

        private func friendlyMessage(for error: Error) -> String {
            let nsError = error as NSError
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                return "网络不通，请检查网络后重试。"
            case NSURLErrorTimedOut:
                return "打开超时，腾讯文档响应太慢，请重试。"
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost:
                return "连不上腾讯文档，请检查网络后重试。"
            default:
                return "加载失败（\(nsError.localizedDescription)），请重试。"
            }
        }
    }
}
