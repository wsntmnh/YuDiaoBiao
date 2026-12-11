# 荣威预调表 1.0.0 build 1（2026-12-11）

只做一件事：全屏打开腾讯文档里的「荣威预调表1.0」在线表格。

## 功能

- 打开 App 即全屏加载文档：https://docs.qq.com/sheet/DTnZTUGhXdHpzS01x?tab=BB08J2
- 文档设了权限，首次使用需要在网页里用自己的 QQ / 微信账号登录；
  登录态存在 WKWebView 默认数据存储的 Cookie 里，下次打开不用重新登录。
- 底部工具栏：后退、前进、刷新、分享（系统分享菜单，可在 Safari 里打开）。
- 微信 / QQ 扫码登录会调起对应 App（weixin://、mqq:// 白名单在
  LSApplicationQueriesSchemes 里），授权完回到本 App 继续登录流程。
- 加载中显示加载提示；加载失败显示中文原因 + 重新加载按钮。
- target="_blank" 的链接（如登录页弹新窗口）在同一个网页里打开。

## 技术

- 原生 SwiftUI + WKWebView，iOS 17.0+，Swift 5.0，无第三方依赖。
- 无账号存储：登录只发生在网页里，本 App 不存任何账号信息。
- 编辑在腾讯文档网页编辑器里进行。

## 构建

- Actions 运行：48692226661（success），一次成功。
- 源码：~/workspace/YuDiaoBiao/（2 个 Swift 文件，共约 170 行），
  公开仓库 wsntmnh/YuDiaoBiao，构建脚本
  ~/workspace/custom-connectors/custom.github/bin/yudiaobiao_api.py，
  包名 com.shidongliang.yudiaobiao，显示名 荣威预调表。
- 未签名 IPA，72,443 字节，已验证：1.0.0/1、显示名 荣威预调表、
  二进制 Info.plist、无 CFBundleURLTypes、Mach-O 64-bit arm64、
  未签名、LSApplicationQueriesSchemes 为数组 [weixin, mqq, mqqapi]。
- 文件：~/workspace/your_files/YuDiaoBiao-1.0.0-unsigned.ipa、
  ~/workspace/your_files/荣威预调表 1.0.0.ipa、zip 完整性已验证。

## 已知限制

- 首次使用必须在 App 里登录 QQ / 微信账号，否则只能看到权限锁定提示，
  看不到表格内容（文档本身设了权限）。
- 编辑在腾讯文档手机网页版里进行，表现以腾讯文档网页版为准；
  微信 / QQ 未安装时扫码登录不可用，可改用账号密码登录。
- 未在真机上验证：登录流程、表格加载与编辑、微信/QQ 调起回跳。
