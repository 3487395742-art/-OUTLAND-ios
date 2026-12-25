#!/bin/bash
# 生成「HTML 工坊 未签名 IPA」，供万能签 / 轻松签 / ESign / 爱思助手导入后用自己的证书重签。
# 由 GitHub Actions 的 macos-latest + Xcode swiftc 执行；本机有 Mac 也可直接跑。
# 不执行 codesign，不生成 embedded.mobileprovision。
set -euo pipefail

cd "$(dirname "$0")"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
TARGET="arm64-apple-ios13.0"
APP="Payload/HTMLStudio.app"
OUT="HTML工坊_未签名.ipa"

rm -rf Payload "$OUT"
mkdir -p "$APP"

echo "+ swiftc -> iOS arm64 Mach-O"
xcrun -sdk iphoneos swiftc \
  -target "$TARGET" -sdk "$SDK" -O -emit-executable \
  -module-name HTMLStudio \
  -o "$APP/HTMLStudio" App.swift

cp Info.plist "$APP/Info.plist"
cp editor.html "$APP/editor.html"

# 产物自检
echo "+ 自检"
FT="$(file "$APP/HTMLStudio")"
echo "$FT"
echo "$FT" | grep -q "Mach-O" || { echo "!! 不是 Mach-O"; exit 1; }
echo "$FT" | grep -q "arm64"  || { echo "!! 不是 arm64"; exit 1; }
/usr/bin/plutil -lint "$APP/Info.plist" >/dev/null || { echo "!! Info.plist 损坏"; exit 1; }
for s in WKWebView FFSceneDelegate FFAppDelegate UIApplicationSceneManifest HTMLStudio; do
  strings "$APP/HTMLStudio" | grep -q "$s" || grep -q "$s" "$APP/Info.plist" || { echo "!! 缺少 $s"; exit 1; }
done
[ -s "$APP/editor.html" ] || { echo "!! editor.html 为空"; exit 1; }
[ "$(shasum -a 256 "$APP/editor.html" | cut -c1-16)" = "076d0be83911e117" ] || { echo "!! editor.html 与 Android 版不一致"; exit 1; }
echo "editor.html sha: $(shasum -a 256 "$APP/editor.html" | cut -c1-16)"

# 标准未签名 IPA：仅 Payload/*.app，无 _CodeSignature、无 mobileprovision
echo "+ zip -> $OUT"
zip -qry "$OUT" Payload

echo "完成：$OUT  $(du -h "$OUT" | cut -f1)"
