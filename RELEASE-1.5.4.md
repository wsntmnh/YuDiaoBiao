# 摇一摇撤销保留并汉化 1.5.4 build 49（2026-12-12）

## 背景

- 编辑表格晃手机弹「Undo 键入 / Cancel / Undo」英文弹窗。
  1.5.3 把摇一摇撤销关掉了，Ws 改主意：保留撤销，
  弹窗汉化成中文。

## 改动

- 撤销 1.5.3 的关闭：YuDiaoBiaoApp.swift 恢复原样，
  摇一摇撤销保留。
- 加简体中文声明，系统弹窗才显示中文（撤销键入 / 取消 /
  撤销）：pbxproj knownRegions 加 zh-Hans；源码加
  zh-Hans.lproj/InfoPlist.strings；打包脚本再往 Info.plist
  插 CFBundleLocalizations [zh-Hans, en] 双保险。
- 之前弹窗是英文，就是因为软件只声明了英文（knownRegions
  只有 en / Base）。
