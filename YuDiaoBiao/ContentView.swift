import SwiftUI
import UIKit
import Vision
import WebKit

/// 荣威预调表：内嵌 WKWebView 打开腾讯文档表格，登录在本 App 里完成。
///
/// 微信登录的关键点（2026-12-11 实测）：
/// - 登录框里的二维码不是主页面跳转，而是内嵌在 iframe 里
///   （open.weixin.qq.com），主页面地址一直是 docs.qq.com，
///   所以不能靠主页面地址判断扫码页，要轮询查 iframe。
/// - iframe 是跨域的，主页面 JS 够不着里面的二维码图片，
///   保存二维码改成：给网页截图，用 Vision 找二维码、裁出来再存相册。
/// - 扫码页会尝试用 weixin:// 跳到微信 App，跳出去授权完就
///   直接在微信里打开文档，回不来；所以 weixin:// 一律在网页里拦下，
///   登录全程留在本 App。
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
    private var qrPollTimer: Timer?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        loadDocument()
        // 登录框是点出来的，不会触发页面加载完成，所以轮询查扫码 iframe。
        qrPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkForWeChatQR()
        }
    }

    deinit {
        qrPollTimer?.invalidate()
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

    /// 查登录框里有没有微信扫码 iframe，有就弹出提示卡片。
    private func checkForWeChatQR() {
        guard !showWeChatTip, !tipDismissed else { return }
        webView.evaluateJavaScript("!!document.querySelector('iframe[src*=\"open.weixin.qq.com\"]')") { [weak self] result, _ in
            if result as? Bool == true {
                self?.showWeChatTip = true
            }
        }
    }

    /// 把屏幕上的微信登录二维码保存到相册。
    /// 网页截图 → Vision 找二维码 → 按位置裁出来 → 存相册。
    func saveWeChatQRCode() {
        qrSaveMessage = nil
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self else { return }
            guard let image, let cgImage = image.cgImage else {
                DispatchQueue.main.async { self.qrSaveMessage = "截图失败，再试一次" }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    DispatchQueue.main.async { self.qrSaveMessage = "没取到二维码，等页面加载完再试一次" }
                    return
                }
                guard let code = request.results?.first as? VNBarcodeObservation else {
                    DispatchQueue.main.async { self.qrSaveMessage = "没取到二维码，等页面加载完再试一次" }
                    return
                }
                let width = CGFloat(cgImage.width)
                let height = CGFloat(cgImage.height)
                let box = code.boundingBox
                var rect = CGRect(
                    x: box.minX * width,
                    y: (1 - box.maxY) * height,
                    width: box.width * width,
                    height: box.height * height)
                let margin = max(rect.width, rect.height) * 0.08
                rect = rect.insetBy(dx: -margin, dy: -margin)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                guard let cropped = cgImage.cropping(to: rect) else {
                    DispatchQueue.main.async { self.qrSaveMessage = "没取到二维码，等页面加载完再试一次" }
                    return
                }
                let qrImage = UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
                DispatchQueue.main.async {
                    UIImageWriteToSavedPhotosAlbum(
                        qrImage, self,
                        #selector(self.image(_:didFinishSavingWithError:contextInfo:)), nil)
                }
            }
        }
    }

    /// 重新生成登录二维码（只刷新登录框里的 iframe，页面和登录框不动）。
    func refreshWeChatQRCode() {
        qrSaveMessage = nil
        webView.evaluateJavaScript("""
            (function () {
              var f = document.querySelector('#account-auth-provider-iframe')
                || document.querySelector('iframe[src*="open.weixin.qq.com"]');
              if (!f) return false;
              f.src = f.src;
              return true;
            })()
            """) { [weak self] result, _ in
            if result as? Bool != true {
                DispatchQueue.main.async { self?.qrSaveMessage = "没找到二维码，点底栏刷新重新登录" }
            }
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
        checkForWeChatQR()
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
        if url.scheme == "weixin" {
            // 微信登录不要跳出 App：跳出去授权完会在微信里打开文档，回不来。
            // 拦下后扫码页还留在网页里，扫码或保存二维码都能继续登录。
            decisionHandler(.cancel)
            return
        }
        if let scheme = url.scheme, ["mqq", "mqqapi"].contains(scheme) {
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
        if url.scheme == "weixin" { return nil }
        if let scheme = url.scheme, ["mqq", "mqqapi"].contains(scheme) {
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
                    Text(appVersion)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("荣威预调表")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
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
            Text("最稳的办法：用另一台手机的微信扫这个码，扫完直接在 App 里进文档。同一台手机保存二维码再去微信扫，微信会自己打开文档、回不到 App；真要这么扫，确认后手动切回本 App，页面没变就点“刷新二维码”重新扫。也可以点登录框里的“手机号”，全程在 App 里登录。")
                .font(.subheadline)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Button("保存二维码到相册") { model.saveWeChatQRCode() }
                    .buttonStyle(.borderedProminent)
                Button("刷新二维码") { model.refreshWeChatQRCode() }
                    .buttonStyle(.bordered)
            }
            if let message = model.qrSaveMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 4)
    }
}
