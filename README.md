# 荣威预调表

只做一件事：全屏打开腾讯文档里的「荣威预调表1.0」在线表格。

- 打开 App 即加载文档：https://docs.qq.com/sheet/DTnZTUGhXdHpzS01x?tab=BB08J2
- 文档设了权限，首次使用需要在网页里用自己的 QQ / 微信账号登录；
  登录态存在网页 Cookie 里，下次打开不用重新登录。
- 底部工具栏：后退、前进、刷新、分享（系统分享菜单，可在 Safari 里打开）。
- 微信 / QQ 扫码登录会调起对应 App，授权完回到本 App 继续。

## 技术

- 原生 SwiftUI + WKWebView，iOS 17.0+，无第三方依赖。
- 无账号存储：登录只发生在网页里，本 App 不存任何账号信息。
- 编辑在腾讯文档网页编辑器里进行，表现以腾讯文档手机网页版为准。

## 构建

GitHub Actions（macos-26）未签名打包，Sideloadly / AltStore 自签安装。
