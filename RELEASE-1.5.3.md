# 关掉摇一摇撤销弹窗 1.5.3 build 48（2026-12-12）

## 问题

- 编辑表格时手机晃一下，系统弹出「Undo 键入」弹窗
  （Cancel / Undo），误触很烦。Ws 问这是什么意思，
  要求关掉别再弹。

## 改动

- App 启动时设置
  UIApplication.shared.applicationSupportsShakeToEdit = false，
  关掉「摇一摇撤销」，编辑表格误晃手机不再弹 Undo。
- 其他不变。
