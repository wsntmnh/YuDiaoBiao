import SwiftUI
import UIKit

/// 荣威预调表：只打开一份腾讯文档在线表格（WKWebView），登录态存在网页 Cookie 里。
@main
struct YuDiaoBiaoApp: App {
    init() {
        // 关掉「摇一摇撤销」弹窗，编辑表格时误晃手机不再弹 Undo
        UIApplication.shared.applicationSupportsShakeToEdit = false
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
