# HTML 工坊 · 未签名 IPA（GitHub 网页版 / 手机可操作）

这个目录**全部文件都在根目录**，没有隐藏文件夹、没有子目录 ——
用手机浏览器或电脑网页就能一口气上传，不需要 Mac、不需要 Xcode、不需要签名知识。

## 三步出 IPA

**1｜建仓库**
GitHub 网页 `New repository`，名字随意（如 `htmlstudio-ios`），选 **Public**，其余都不勾，创建。

**2｜传文件**
仓库页 `Add file → Upload files`，把这 6 个文件全选拖进去，提交：
`App.swift`、`Info.plist`、`build_unsigned_ipa.sh`、`editor.html`、`workflow.yml.txt`、`README.md`
（`shim.js` 与 `verify.js` 是本地验证脚本，传不传都不影响构建；全部文件都在根目录）

> 源文件叫 **App.swift**，不能叫 `main.swift`：Swift 里名为 `main.swift` 的文件会被
> 当成顶层代码入口，与 `@main` 属性冲突导致编译失败。若之前传过 `main.swift` 请删掉。
> 构建脚本已按 `App.swift` 编译。仓库里若还留着之前那份 `main.swift` / `game.html`，
> 建议一并删掉（不影响构建，但避免混淆）。

**3｜跑构建**
`Actions → set up a workflow yourself` → 把 `workflow.yml.txt` 的内容**整段粘贴** → `Commit changes`。
GitHub 会自动把文件建到 `.github/workflows/`，不用手动建隐藏目录。

workflow 只保留 `workflow_dispatch`，**提交文件不会自动构建**，避免消耗额度。
然后 `Actions → 生成未签名IPA → Run workflow` → 1–2 分钟后页面底部 `Artifacts`
下载 `HTML工坊_未签名IPA`，解压得到 `HTML工坊_未签名.ipa`。

把 `.ipa` 传到手机 → 万能签「资源」导入 → 用你的证书重签 → 安装。

> 有 Mac：本目录直接 `bash build_unsigned_ipa.sh`，一步出包，Actions 全省。

## 与 Android 版的关系
`editor.html` 与 Android APK 内的文件**逐字节一致**（SHA-256 `076d0be8…`，30589 字节），
区块化 UI、SVG 图标、文件树、示例项目、重命名/删除、自动保存全都一样。

Android 的 `@JavascriptInterface` 在 iOS 上由 `WKUserScript`（documentStart 注入）等价替代：
`window.HTMLStudio` 用同步 XHR 调用本机 `/__api`，把文件操作落到 App 的 Documents/projects 目录。

原生层内置只监听 `127.0.0.1` 的 HTTP 回环服务，三条路由：
- `/editor.html` — 内嵌编辑器
- `/__files/<项目路径>` — 项目真实文件，让 `style.css` / `app.js` / 图片的相对引用生效
- `POST /__api` — 同步文件层（save/load/mkdir/rename/remove/exists/listTree/setCur/getCur/clipboard）

「运行」时页面内 iframe 指向 `/__files/<当前文件路径>`，全屏沉浸、状态栏与 Home 条隐藏，
右上角半透明返回按钮回编辑器；不访问外网、不需要网络权限。

## 壳层
- 竖屏全屏、状态栏隐藏、Home 指示条自动隐藏、屏幕常亮、背景色 `#05070f`
- UIScene 生命周期（iOS 13+ 标准，iOS 26.5 兼容）
- 禁用页面缩放/回弹/外链跳转；WebAudio 免手势播放
- `UIApplicationSceneManifest` 显式指定 `FFSceneDelegate`，不依赖 plist 隐式解析

构建脚本自检：arm64 Mach-O、plist 合法、WKWebView / 场景类存在、editor.html 哈希一致；
workflow 再复核 IPA 内无 `_CodeSignature` / `embedded.mobileprovision`。

## 留意
- `navigator.vibrate` 在 iOS WKWebView 不支持，会静默忽略。
- 项目文件存在 App 私有 Documents 里，卸载 App 会一并清掉；重要代码用菜单「导出/分享」复制到剪贴板备份。
- 若重签后异常，看屏幕上的文字提示（未找到 editor.html / 本地服务启动失败 / 页面地址无效），
  或万能签的 entitlement 报错，发我即可精确定位。
