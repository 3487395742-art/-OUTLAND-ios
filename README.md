# HTML 工坊 · iOS 版 v1.9

与安卓版同 UI 的 iOS 原生壳：**WKWebView + UIScene + Swift 本地 HTTP 服务**，产物为标准未签名 IPA，用万能签 / 轻松签 / ESign / 爱思助手导入后以自有证书重签安装。

## 与安卓版一致的功能

- 语法着色（标签 / 属性 / 字符串 / 注释 / JS 关键字）、结构配平检查，未闭合或括号不匹配显示**红色状态点 + 红色行号 + 错误行底**
- 文件树：点文件夹选中为当前目录，之后新建文件/文件夹自动落在此处，支持嵌套路径
- 受保护的 `root/` 根目录：只读系统节点，不可删除、改名、覆盖
- 启动自检：root 被删自动重建，旧版本平铺文件自动迁移进 root，默认首页 `index.html` 缺失自动生成
- 内置 3 个只读游戏（吊球合成 / 星域防线 / 田园工厂），可看源码、可运行，不可修改
- 运行预览走真实本地服务，css / js / 图片相对引用按项目目录解析
- 内置「本地服务管理」页：端口、本机/局域网地址、服务类型、项目目录、默认首页、访问日志、重建 root、重载编辑器

## iOS 平台限制（重要）

**不内置 PHP 解释器。** iOS 要求所有可执行代码都是签名过的 Mach-O，禁止 App 在运行时 exec 未签名原生二进制，也不允许像安卓那样把 `libphp.so` 提取到 nativeLibraryDir 后执行。因此：

- `.php` 可以编辑、保存为文本，但**不会被执行**
- 服务是 Swift 实现的本地 HTTP 监听，提供静态 HTML / CSS / JS 与文件 API
- 需要 PHP 请用安卓版 v1.9

服务由 App 前台维持，切后台会被系统挂起。首次被局域网设备访问时可能弹出「本地网络」授权；仅在可信 WiFi 使用。

## 访问地址与默认首页

- App 内编辑器：`http://127.0.0.1:<随机端口>/editor.html`
- 管理页：`http://127.0.0.1:<随机端口>/server.html`
- 局域网（App 前台时）：`http://<设备 IP>:<端口>/`
- 访问 `/` 命中 `root/index.html`，即启动自检生成的默认首页

## 编译

**GitHub Actions**：本仓库已预置 `.github/workflows/main.yml`，只需 `Actions → 生成未签名IPA → Run workflow`，1–2 分钟后在 Artifacts 下载。只保留 `workflow_dispatch`，提交文件不会自动构建。

**本地 Mac / 黑苹果**（装完整 Xcode，不能只装 Command Line Tools）：
```
sudo xcode-select -s /Applications/Xcode.app
sudo xcodebuild -license accept
bash build_unsigned_ipa.sh
```
出 `HTML工坊_未签名.ipa` → 万能签重签安装。脚本自检 arm64 Mach-O、plist、关键符号、6 个资源文件与仓库逐字节一致、版本号。

## 目录

```
App.swift                 原生壳：Store / LocalServer / SHIM / WebViewController
Info.plist                 CFBundleIdentifier com.yuanbao.htmlstudio，1.9
editor.html                编辑器（v1.9 UI，iOS 适配）
server.html                本地服务管理页
ball.html / defense.html / farm.html  3 个内置只读游戏（根目录，便于手机一次全选上传）
build_unsigned_ipa.sh      swiftc 编译 + 打包 + 自检
.github/workflows/main.yml 预置 workflow
workflow.yml.txt           同上，复制源
```

## 验证

`node verify_ios.js` 做等价语义回归：Store 的 root 保护 / 游戏只读 / 启动自检 / 默认首页 / listTree、LocalServer 的路由与文件 API、SHIM 接口覆盖、SVG 命名空间与 JS 语法。另有浏览器渲染自查（v1.9 UI、红色诊断、管理页）。

未做真机编译与运行验证（当前环境无 Xcode / iOS 设备），Swift 语法级编译由 Actions 或本地 Xcode 完成。
