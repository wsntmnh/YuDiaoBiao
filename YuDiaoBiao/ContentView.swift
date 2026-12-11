import SwiftUI
import UIKit

/// 荣威预调表 1.0.2：不再内嵌网页，只负责打开浏览器里的腾讯文档表格。
/// 点开 App 就用系统浏览器打开文档，登录和编辑都在浏览器里完成。
let documentURL = URL(string: "https://docs.qq.com/sheet/DTnZTUGhXdHpzS01x?tab=BB08J2")!

struct ContentView: View {
    @State private var didAutoOpen = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "doc.text")
                    .font(.system(size: 56))
                    .foregroundColor(.green)
                Text("荣威预调表")
                    .font(.system(size: 22, weight: .semibold))
                Text("点开即用浏览器打开腾讯文档表格，登录和编辑都在浏览器里完成。")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button("在浏览器中打开") {
                    openDocument()
                }
                .buttonStyle(.borderedProminent)
                ShareLink(item: documentURL) {
                    Label("分享文档链接", systemImage: "square.and.arrow.up")
                }
            }
            .navigationTitle("荣威预调表")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                // 每次启动只自动打开一次；从浏览器切回来不重复跳转。
                if !didAutoOpen {
                    didAutoOpen = true
                    openDocument()
                }
            }
        }
    }

    private func openDocument() {
        UIApplication.shared.open(documentURL)
    }
}
