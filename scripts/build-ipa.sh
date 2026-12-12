#!/bin/bash
# build-ipa.sh — build 荣威预调表 YuDiaoBiao-iOS (single app target) unsigned and
# package it as an unsigned IPA.
#
# Usage: bash scripts/build-ipa.sh  (run from the repo root)
# Output: build/YuDiaoBiao-unsigned.ipa
set -euo pipefail

cd "$(dirname "$0")/.."

echo "=== Build unit tests (compile check; no simulator on this runner) ==="
mkdir -p build
if ! xcodebuild build-for-testing -project YuDiaoBiao.xcodeproj \
  -scheme YuDiaoBiao \
  -configuration Debug \
  -sdk iphoneos \
  -derivedDataPath build/dd-test \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  > build/test-build.log 2>&1; then
  echo "❌ 测试编译失败，错误如下："
  grep -B3 -A8 -E "error:" build/test-build.log | head -150
  exit 1
fi
tail -5 build/test-build.log

echo "=== Build (unsigned app bundle, Release) ==="
xcodebuild -project YuDiaoBiao.xcodeproj \
  -scheme YuDiaoBiao \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build/dd \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

echo "=== Package Payload ==="
APP_PATH="build/dd/Build/Products/Release-iphoneos/YuDiaoBiao.app"
if [ ! -d "$APP_PATH" ]; then
  echo "❌ 找不到 $APP_PATH"
  exit 1
fi
mkdir -p build/Payload
rm -rf build/Payload/YuDiaoBiao.app
cp -R "$APP_PATH" build/Payload/
# LSApplicationQueriesSchemes（QQ 跳转白名单；跳转微信登录已删除，
# 白名单里不再有 weixin）必须以数组形式存在；
# 生成式 Info.plist 有时会把它写成字符串，这里删掉重插成数组，
# 保持二进制格式不变，保证 mqq:// 能正常调起 QQ。
/usr/bin/plutil -remove LSApplicationQueriesSchemes build/Payload/YuDiaoBiao.app/Info.plist 2>/dev/null || true
/usr/bin/plutil -insert LSApplicationQueriesSchemes -xml '<array><string>mqq</string><string>mqqapi</string></array>' build/Payload/YuDiaoBiao.app/Info.plist
# 保存二维码要写相册，加 NSPhotoLibraryAddUsageDescription，否则保存会被系统拒绝。
/usr/bin/plutil -remove NSPhotoLibraryAddUsageDescription build/Payload/YuDiaoBiao.app/Info.plist 2>/dev/null || true
/usr/bin/plutil -insert NSPhotoLibraryAddUsageDescription -string '保存微信登录二维码到相册，再到微信扫一扫里使用。' build/Payload/YuDiaoBiao.app/Info.plist
# 声明支持简体中文，系统弹窗（摇一摇撤销 Undo / Cancel 等）才显示中文，
# 否则只声明英文时系统文字是英文。zh-Hans.lproj 也在源码里，双保险。
/usr/bin/plutil -remove CFBundleLocalizations build/Payload/YuDiaoBiao.app/Info.plist 2>/dev/null || true
/usr/bin/plutil -insert CFBundleLocalizations -xml '<array><string>zh-Hans</string><string>en</string></array>' build/Payload/YuDiaoBiao.app/Info.plist
cd build
rm -f YuDiaoBiao-unsigned.ipa
zip -qr YuDiaoBiao-unsigned.ipa Payload
ls -lh YuDiaoBiao-unsigned.ipa
echo "✅ build/YuDiaoBiao-unsigned.ipa"
