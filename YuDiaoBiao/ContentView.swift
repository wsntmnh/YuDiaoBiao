import SwiftUI
import UIKit
import WebKit

/// 荣威预调表：内嵌 WKWebView 打开腾讯文档表格，登录在本 App 里完成。
/// 微信登录是扫码页（open.weixin.qq.com）：提示卡片里可以直接把
/// 二维码保存到相册，再到微信「扫一扫」→ 相册里选它登录，
/// 同一台手机也能完成登录，不用再找另一台手机扫屏幕。
let documentURL = URL(string: "https://docs.qq.com/sheet/DTnZTUGhXdHpzS01x?tab=BB08J2")!

final class WebViewModel: NSObject, ObservableObject {
    let webView: WKWebView
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var showWeChatTip = false
    @Published var qrSaveMessage: String?
    private var tipDismissed = false

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        loadDocument()
    }

    func loadDocument() {
        errorMessage = nil
        isLoading = true
        webView.load(URLRequest(url: documentURL))
    }

    func reload() {
        errorMessage = nil
        webView.reload()
    }

    func dismissWeChatTip() {
        tipDismissed = true
        showWeChatTip = false
    }

    /// 把微信扫码页上的二维码取出来保存到相册。
    /// JS 把同源的二维码 <img> 画到 canvas 上再转 base64，
    /// 不走网络重新下载，拿到的就是当前页面上这张码。
    func saveWeChatQRCode() {
        qrSaveMessage = nil
        let js = """
        (function () {
          var img = document.querySelector('img.qrcode')
            || document.querySelector('img[src*="qrcode"]')
            || document.querySelector('img');
          if (!img || !img.complete || !img.naturalWidth) return '';
          var c = document.createElement('canvas');
          c.width = img.naturalWidth; c.height = img.naturalHeight;
          var x = c.getContext('2d');
          x.fillStyle = '#FFFFFF'; x.fillRect(0, 0, c.width, c.height);
          x.drawImage(img, 0, 0);
          return c.toDataURL('image/png');
        })()
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self else { return }
            guard let dataURL = result as? String,
                  let range = dataURL.range(of: "base64,"),
                  let data = Data(base64Encoded: String(dataURL[range.upperBound...])),
                  let image = UIImage(data: data) else {
                DispatchQueue.main.async {
                    self.qrSaveMessage = "没取到二维码，等页面加载完再试一次"
                }
                return
            }
            UIImageWriteToSavedPhotosAlbum(
                image, self,
                #selector(image(_:didFinishSavingWithError:contextInfo:)), nil)
        }
    }

    @objc func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        DispatchQueue.main.async {
            if error == nil {
                self.qrSaveMessage = "已保存到相册，去微信「扫一扫」→ 相册选它登录"
            } else {
                self.qrSaveMessage = "保存失败，请检查相册权限后重试"
            }
        }
    }
}

extension WebViewModel: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if webView.url?.host == "open.weixin.qq.com", !tipDismissed {
            showWeChatTip = true
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        isLoading = false
        errorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        isLoading = false
        errorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if let scheme = url.scheme, ["weixin", "mqq", "mqqapi"].contains(scheme) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        if navigationAction.targetFrame == nil {
            webView.load(URLRequest(url: url))
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if let scheme = url.scheme, ["weixin", "mqq", "mqqapi"].contains(scheme) {
            UIApplication.shared.open(url)
            return nil
        }
        if url.scheme == "http" || url.scheme == "https" {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

struct DocWebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel

    func makeUIView(context: Context) -> WKWebView { model.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var model = WebViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                DocWebView(model: model)
                    .ignoresSafeArea(edges: .bottom)
                if model.showWeChatTip {
                    VStack {
                        weChatTipCard
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                        Spacer()
                    }
                }
                if model.isLoading {
                    ProgressView("正在打开文档…")
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                if let error = model.errorMessage {
                    VStack(spacing: 12) {
                        Text("文档没能打开")
                            .font(.headline)
                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重新加载") { model.reload() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 24)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { model.webView.goBack() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!model.canGoBack)
                    Button { model.webView.goForward() } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!model.canGoForward)
                    Spacer()
                    Button { model.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    ShareLink(item: documentURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .navigationTitle("荣威预调表")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var weChatTipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("微信登录请扫码")
                    .font(.headline)
                Spacer()
                Button { model.dismissWeChatTip() } label: {
                    Image(systemName: "xmark")
                }
            }
            Text("这页是微信扫码登录：用另一台手机的微信扫屏幕上的二维码；或点下面把二维码保存到相册，再到微信「扫一扫」→ 相册里选它。扫完会自动进入文档。")
                .font(.subheadline)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Button("保存二维码到相册") { model.saveWeChatQRCode() }
                    .buttonStyle(.borderedProminent)
                if let message = model.qrSaveMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 4)
    }
}
