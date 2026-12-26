import UIKit
import WebKit
import Darwin

// HTML 工坊 · iOS 原生壳（Xcode / swiftc 官方工具链编译）
// v1.9：与安卓版同 UI —— 语法着色、红色结构诊断、选中目录、内置只读游戏、
//       受保护 root 根目录、启动自检、本地服务管理页。
// iOS 平台限制：系统禁止 App 运行未签名的原生可执行文件，因此不内置 PHP 解释器；
//       .php 可编辑保存为文本，但不执行。服务为 Swift 实现的本地 HTTP 监听，
//       提供 /、/editor.html、/server.html、/__files/、/__games/、/__api。
// 采用 UIScene 生命周期（iOS 13+ 标准，iOS 26 上也可靠）。

let ROOT_DIR = "root"
let GAME_DIR = "内置游戏"
let DEFAULT_INDEX = "index.html"
let GAMES: [[String]] = [
    ["内置游戏/吊球合成.html", "ball"],
    ["内置游戏/星域防线.html", "defense"],
    ["内置游戏/田园工厂.html", "farm"]
]

@main
@objc(FFAppDelegate)
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UIApplication.shared.isIdleTimerDisabled = true
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options connectionOptions: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: "Default Configuration",
                                    sessionRole: connectingSceneSession.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

@objc(FFSceneDelegate)
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: ws)
        win.frame = ws.coordinateSpace.bounds
        win.backgroundColor = UIColor(red: 0.051, green: 0.067, blue: 0.090, alpha: 1)
        win.rootViewController = WebViewController()
        win.makeKeyAndVisible()
        window = win
    }
}

func isDir(_ path: String) -> Bool {
    var d: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &d) && d.boolValue
}

/* ───────────────── 项目文件层 ───────────────── */

final class Store {
    static let shared = Store()
    let base: URL            // 旧版本项目容器（documents/projects）
    let webRoot: URL         // 受保护 Web 根（documents/projects/root）

    init() {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        base = d.appendingPathComponent("projects", isDirectory: true)
        webRoot = base.appendingPathComponent(ROOT_DIR, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        ensureRoot()
    }

    // 路径归一：去掉 .. / 绝对路径 / 分隔符穿越
    func safe(_ p: String) -> String {
        let s = (p as NSString).replacingOccurrences(of: "\\", with: "/")
        var seg: [String] = []
        for x in s.split(separator: "/", omittingEmptySubsequences: true) {
            let t = String(x)
            if t == "." || t == ".." || t.isEmpty { continue }
            var ok = ""
            for ch in t.unicodeScalars {
                let v = ch.value
                let ascii = (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
                    || ch == "." || ch == "-" || ch == "_"
                let cjk = (v >= 0x4E00 && v <= 0x9FA5)
                ok += (ascii || cjk) ? String(Character(ch)) : "_"
            }
            if !ok.isEmpty { seg.append(ok) }
        }
        return seg.isEmpty ? DEFAULT_INDEX : seg.joined(separator: "/")
    }

    /* ── 受保护区域判定（与安卓 v1.9 同一套规则） ── */
    func isRootNode(_ p: String?) -> Bool {
        guard let p = p else { return false }
        var q = (p as NSString).replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while q.hasPrefix("/") { q = String(q.dropFirst()) }
        while q.hasSuffix("/") { q = String(q.dropLast()) }
        return q == ROOT_DIR
    }

    func isGame(_ p: String?) -> Bool {
        guard let q = p else { return false }
        return q == GAME_DIR || q.hasPrefix(GAME_DIR + "/") || q.hasPrefix("games/")
    }

    func isRuntimePath(_ p: String?) -> Bool {
        guard let p = p else { return false }
        for seg in safe(p).split(separator: "/", omittingEmptySubsequences: true) {
            let n = String(seg)
            if n.hasPrefix(".") { return true }
            if n == "libphp.so" { return true }
            if n.hasPrefix("libp") && n.hasSuffix(".so") {
                let mid = String(n.dropFirst(4).dropLast(3))
                if mid.count == 2 {
                    let cs = Array(mid)
                    if cs[0].isNumber && cs[1].isNumber { return true }
                }
            }
        }
        return false
    }

    func locked(_ p: String?) -> Bool {
        return isRootNode(p) || isGame(p) || isRuntimePath(p)
    }

    func gameAsset(_ p: String?) -> String? {
        guard let p = p else { return nil }
        for g in GAMES {
            if p == g[0] || p == g[1] { return g[1] }
        }
        return nil
    }

    func readGame(_ asset: String) -> String {
        guard let u = Bundle.main.url(forResource: asset, withExtension: "html"),
              let d = try? Data(contentsOf: u) else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    /* ── 启动自检：① 重建 root ② 迁移旧平铺文件 ③ 生成默认首页 ── */
    func ensureRoot() {
        let fm = FileManager.default
        if !isDir(webRoot.path) {
            if fm.fileExists(atPath: webRoot.path) { try? fm.removeItem(at: webRoot) }
            try? fm.createDirectory(at: webRoot, withIntermediateDirectories: true)
        }
        let olds = (try? fm.contentsOfDirectory(atPath: base.path)) ?? []
        for n in olds {
            if n == ROOT_DIR || n.hasPrefix(".") { continue }
            let src = base.appendingPathComponent(n)
            let dst = webRoot.appendingPathComponent(n)
            if !fm.fileExists(atPath: dst.path) { try? fm.moveItem(at: src, to: dst) }
        }
        let idx = webRoot.appendingPathComponent(DEFAULT_INDEX)
        if !fm.fileExists(atPath: idx.path) {
            let html = "<!DOCTYPE html>\n<html lang=\"zh-CN\">\n<head>\n"
                + "<meta charset=\"utf-8\">\n"
                + "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n"
                + "<title>HTML 工坊 · 本地服务</title>\n<style>\n"
                + "*{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;"
                + "background:#0d1117;color:#d7e2ee;font:15px/1.7 -apple-system,\"PingFang SC\",sans-serif}\n"
                + ".card{max-width:520px;width:88%;padding:26px;border:1px solid #243040;border-radius:12px;"
                + "background:#131a24}h1{font-size:19px;margin:0 0 6px;color:#4a9eff}\n"
                + "p{margin:6px 0;color:#8494a7;font-size:12.5px}b{color:#d7e2ee}\n"
                + "code{font-family:ui-monospace,Menlo,Consolas,monospace;color:#9ecbff;font-size:12px}\n"
                + ".tip{margin-top:16px;padding-top:14px;border-top:1px solid #243040;"
                + "color:#6e7f96;font-size:11.5px}\n"
                + "</style></head><body><div class=\"card\">\n"
                + "<h1>HTML 工坊 · 本地服务</h1>\n"
                + "<p>这是受保护目录 <code>root/</code> 的<b>默认首页 index.html</b>。</p>\n"
                + "<p>在 App 文件树里编辑它或新建页面，点「运行」即可预览。</p>\n"
                + "<p>相对引用的 <code>css / js / 图片</code> 由本地服务按项目目录解析。</p>\n"
                + "<div class=\"tip\">iOS 版不内置 PHP 解释器（系统禁止运行未签名原生可执行文件），"
                + "需要 PHP 请使用安卓版。</div>\n"
                + "</div></body></html>\n"
            try? (html as NSString).write(to: idx, atomically: true, encoding: String.Encoding.utf8.rawValue)
        }
    }

    func url(_ p: String) -> URL? {
        let s = safe(p)
        let u = webRoot.appendingPathComponent(s)
        let rp = webRoot.path
        let cp = (u.path as NSString).standardizingPath
        guard cp == rp || cp.hasPrefix(rp + "/") else { return nil }
        return URL(fileURLWithPath: cp)
    }

    func write(_ p: String, _ c: String) -> Bool {
        if locked(p) { return false }
        guard let u = url(p), let d = c.data(using: .utf8) else { return false }
        do {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try d.write(to: u, options: .atomic)
            return true
        } catch { return false }
    }

    func read(_ p: String) -> String {
        if let a = gameAsset(p) { return readGame(a) }
        if locked(p) { return "" }
        guard let u = url(p), let d = try? Data(contentsOf: u) else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    func exists(_ p: String) -> Bool {
        if isRootNode(p) || isRuntimePath(p) { return true }
        if isGame(p) { return gameAsset(p) != nil || p == GAME_DIR }
        guard let u = url(p) else { return false }
        return FileManager.default.fileExists(atPath: u.path)
    }

    func mkdir(_ p: String) -> Bool {
        if locked(p) { return false }
        guard let u = url(p) else { return false }
        do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return true }
        catch { return false }
    }

    func remove(_ p: String) {
        if locked(p) { return }
        if let u = url(p) { try? FileManager.default.removeItem(at: u) }
    }

    func rename(_ a: String, _ b: String) -> Bool {
        if locked(a) || locked(b) { return false }
        guard let x = url(a), let y = url(b) else { return false }
        if !FileManager.default.fileExists(atPath: x.path) { return false }
        if FileManager.default.fileExists(atPath: y.path) { return false }
        if x.path.hasPrefix(webRoot.path + "/") && y.path.hasPrefix(x.path + "/") { return false }
        try? FileManager.default.createDirectory(at: y.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        do { try FileManager.default.moveItem(at: x, to: y); return true } catch { return false }
    }

    var cur: String {
        get { UserDefaults.standard.string(forKey: "htmlstudio_cur") ?? DEFAULT_INDEX }
        set { if !locked(newValue) { UserDefaults.standard.set(safe(newValue), forKey: "htmlstudio_cur") } }
    }

    func listTree() -> [[String: Any]] {
        var out: [[String: Any]] = []
        out.append(["p": GAME_DIR, "type": "dir", "sz": 0, "ro": 1])
        for g in GAMES {
            out.append(["p": g[0], "type": "file", "sz": 0, "ro": 1])
        }
        out.append(["p": ROOT_DIR, "type": "dir", "sz": 0, "ro": 1, "sys": 1])
        func walk(_ dir: URL, _ prefix: String) {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.sorted { a, b in
                    let da = isDir(dir.appendingPathComponent(a).path)
                    let db = isDir(dir.appendingPathComponent(b).path)
                    if da != db { return da }
                    return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
                } ?? []
            for name in items {
                if name.hasPrefix(".") || isRuntimePath(name) { continue }
                let u = dir.appendingPathComponent(name)
                let p = prefix + name
                if isDir(u.path) {
                    out.append(["p": p, "type": "dir", "sz": 0])
                    walk(u, p + "/")
                } else {
                    let attrs = try? FileManager.default.attributesOfItem(atPath: u.path)
                    let sz = (attrs?[.size] as? Int) ?? 0
                    out.append(["p": p, "type": "file", "sz": sz])
                }
            }
        }
        walk(webRoot, "")
        return out
    }
}

func mime(_ n: String) -> String {
    let x = n.lowercased()
    if x.hasSuffix(".html") || x.hasSuffix(".htm") { return "text/html" }
    if x.hasSuffix(".css") { return "text/css" }
    if x.hasSuffix(".js") || x.hasSuffix(".mjs") { return "text/javascript" }
    if x.hasSuffix(".json") { return "application/json" }
    if x.hasSuffix(".svg") { return "image/svg+xml" }
    if x.hasSuffix(".png") { return "image/png" }
    if x.hasSuffix(".jpg") || x.hasSuffix(".jpeg") { return "image/jpeg" }
    if x.hasSuffix(".gif") { return "image/gif" }
    if x.hasSuffix(".webp") { return "image/webp" }
    if x.hasSuffix(".txt") { return "text/plain" }
    return "application/octet-stream"
}

/* 局域网 IPv4（管理页展示用；无接口时回落 127.0.0.1） */
func lanIPv4() -> String {
    var ifaddr: UnsafeMutablePointer<ifaddrs>? = nil
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "127.0.0.1" }
    defer { freeifaddrs(first) }
    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let cur = p {
        let a = cur.pointee.ifa_addr
        if let a = a, a.pointee.sa_family == sa_family_t(AF_INET) {
            let name = String(cString: cur.pointee.ifa_name)
            if name.hasPrefix("en") {
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                let sin = UnsafeRawPointer(a).assumingMemoryBound(to: sockaddr_in.self).pointee
                var addr = sin.sin_addr
                inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN))
                let ip = String(cString: buf)
                if ip != "0.0.0.0" && !ip.isEmpty { return ip }
            }
        }
        p = cur.pointee.ifa_next
    }
    return "127.0.0.1"
}

/* ───────────────── 本地 HTTP 服务 ─────────────────
   GET  /                     root/index.html（默认首页，访问 IP+端口即命中）
   GET  /editor.html          内嵌编辑器
   GET  /server.html          本地服务管理页
   GET  /__files/<项目路径>   项目真实文件（让 css/js/图片相对引用生效）
   GET  /__games/<asset>      内置只读游戏
   POST /__api                 同步文件层 API（shim 用同步 XHR 调用）       */

struct Reply {
    let code: String
    let type: String
    let body: Data
}

final class LocalServer {
    private let fd: Int32
    private let editor: Data
    private let manager: Data
    private let lock = NSLock()
    private var lines: [String] = []
    private(set) var port: UInt16 = 0

    init?(editor: Data, manager: Data) {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        fd = s
        self.editor = editor
        self.manager = manager
    }

    private func log(_ s: String) {
        lock.lock(); lines.append(s)
        if lines.count > 60 { lines.removeFirst(lines.count - 60) }
        lock.unlock()
    }
    func logText() -> String {
        lock.lock(); let v = lines.joined(separator: "\n"); lock.unlock(); return v
    }

    func start() -> UInt16? {
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("0.0.0.0")
        let ok = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard ok == 0, listen(fd, 16) == 0 else { return nil }
        var got = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafePointer(to: &got) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        port = UInt16(bigEndian: got.sin_port)
        log("本地服务已启动，端口 \(port)")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.acceptLoop() }
        return port
    }

    private func acceptLoop() {
        while true {
            let c = accept(fd, nil, nil)
            if c < 0 { continue }
            DispatchQueue.global(qos: .default).async { [weak self] in
                guard let self = self else { close(c); return }
                self.handle(c)
                close(c)
            }
        }
    }

    private func handle(_ c: Int32) {
        var raw = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        var headerEnd = -1
        var need = 0
        while raw.count < 256 * 1024 {
            let n = read(c, &buf, buf.count)
            if n <= 0 { break }
            raw.append(contentsOf: buf[0..<n])
            if headerEnd < 0, let r = raw.range(of: Data([UInt8(13), UInt8(10), UInt8(13), UInt8(10)])) {
                headerEnd = r.upperBound
                let head = String(data: raw.subdata(in: 0..<r.lowerBound), encoding: .utf8) ?? ""
                for line in head.components(separatedBy: "\r\n") {
                    if line.lowercased().hasPrefix("content-length:") {
                        let parts = line.components(separatedBy: ":")
                        let rawLen = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : "0"
                        need = Int(rawLen) ?? 0
                    }
                }
            }
            if headerEnd >= 0 && raw.count >= headerEnd + need { break }
        }
        guard headerEnd >= 0 else { return }
        let head = String(data: raw.subdata(in: 0..<headerEnd), encoding: .utf8) ?? ""
        let first = head.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
        let method = first.count > 0 ? String(first[0]) : "GET"
        var path = first.count > 1 ? String(first[1]) : "/"
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        let body = raw.count >= headerEnd + need
            ? raw.subdata(in: headerEnd..<(headerEnd + need)) : Data()

        let rep = route(method: method, path: path, body: body)
        let h = "HTTP/1.1 \(rep.code)\r\n"
            + "Content-Type: \(rep.type)\r\n"
            + "Content-Length: \(rep.body.count)\r\n"
            + "Access-Control-Allow-Origin: *\r\n"
            + "Cache-Control: no-store\r\n"
            + "Connection: close\r\n\r\n"
        var out = Data(h.utf8); out.append(rep.body)
        out.withUnsafeBytes { rawb in
            var off = 0
            while off < out.count {
                let n = write(c, rawb.baseAddress!.advanced(by: off), out.count - off)
                if n <= 0 { break }
                off += n
            }
        }
    }

    private func route(method: String, path: String, body: Data) -> Reply {
        let utf8 = "text/plain; charset=utf-8"
        let html = "text/html; charset=utf-8"
        log("\(method) \(path)")
        if path == "/editor.html" {
            return Reply(code: "200 OK", type: html, body: editor)
        }
        if path == "/server.html" {
            return Reply(code: "200 OK", type: html, body: manager)
        }
        if path == "/favicon.ico" {
            return Reply(code: "204 No Content", type: "image/x-icon", body: Data())
        }
        if path == "/" || path == "/index.html" {
            let u = Store.shared.webRoot.appendingPathComponent(DEFAULT_INDEX)
            guard let d = try? Data(contentsOf: u) else {
                Store.shared.ensureRoot()
                let e = (try? Data(contentsOf: u)) ?? Data("not found".utf8)
                return Reply(code: "200 OK", type: html, body: e)
            }
            return Reply(code: "200 OK", type: html, body: d)
        }
        if path.hasPrefix("/__files/") {
            let rel = String(path.dropFirst("/__files/".count))
                .removingPercentEncoding ?? ""
            guard !Store.shared.locked(rel),
                  let u = Store.shared.url(rel),
                  let d = try? Data(contentsOf: u) else {
                return Reply(code: "404 Not Found", type: utf8, body: Data("not found".utf8))
            }
            return Reply(code: "200 OK", type: mime(u.lastPathComponent) + "; charset=utf-8", body: d)
        }
        if path.hasPrefix("/__games/") {
            let a = String(path.dropFirst("/__games/".count))
            guard let u = Bundle.main.url(forResource: a, withExtension: "html"),
                  let d = try? Data(contentsOf: u) else {
                return Reply(code: "404 Not Found", type: utf8, body: Data("not found".utf8))
            }
            return Reply(code: "200 OK", type: html, body: d)
        }
        if path == "/__api" && method == "POST" {
            return api(body)
        }
        /* 项目内相对路径（css/js/图片）：直接按 webRoot 解析 */
        let rel = String(path.dropFirst()).removingPercentEncoding ?? ""
        if !Store.shared.locked(rel), let u = Store.shared.url(rel),
           let d = try? Data(contentsOf: u), !isDir(u.path) {
            return Reply(code: "200 OK", type: mime(u.lastPathComponent) + "; charset=utf-8", body: d)
        }
        return Reply(code: "404 Not Found", type: utf8, body: Data("bad route".utf8))
    }

    private func api(_ body: Data) -> Reply {
        func j(_ v: Any) -> Reply {
            let d = (try? JSONSerialization.data(withJSONObject: ["v": v], options: [])) ?? Data()
            return Reply(code: "200 OK", type: "application/json; charset=utf-8", body: d)
        }
        guard let o = (try? JSONSerialization.jsonObject(with: body, options: [])) as? [String: Any],
              let op = o["op"] as? String else { return j(NSNull()) }
        let s = Store.shared
        let p = (o["p"] as? String) ?? ""
        switch op {
        case "save":    return j(s.write(p, (o["c"] as? String) ?? ""))
        case "load":    return j(s.read(p))
        case "remove":  s.remove(p); return j(true)
        case "mkdir":   return j(s.mkdir(p))
        case "rename":  return j(s.rename((o["a"] as? String) ?? "", (o["b"] as? String) ?? ""))
        case "exists":  return j(s.exists(p))
        case "setCur":  s.cur = p; return j(true)
        case "getCur":  return j(s.cur)
        case "listTree":return j(s.listTree())
        case "clipboard", "copyText":
            let c = (o["c"] as? String) ?? ""
            // 不能 sync 等主线程：页面正被同步 XHR 阻塞，会死锁
            DispatchQueue.main.async { UIPasteboard.general.string = c }
            return j(true)
        case "ensureRoot":
            s.ensureRoot(); log("已执行 root 自检与重建"); return j(true)
        case "serverOpen":
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: NSNotification.Name("HTMLStudioServerPage"),
                                                object: "open")
            }
            return j(true)
        case "serverClose":
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: NSNotification.Name("HTMLStudioServerPage"),
                                                object: "close")
            }
            return j(true)
        case "reloadEditor":
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: NSNotification.Name("HTMLStudioServerPage"),
                                                object: "reload")
            }
            return j(true)
        case "serverUrl":   return j("http://" + lanIPv4() + ":\(port)/")
        case "phpInfo":
            let ip = lanIPv4()
            let idxOK = isDir(s.webRoot.path)
                && FileManager.default.fileExists(atPath: s.webRoot.appendingPathComponent(DEFAULT_INDEX).path)
            let info: [String: Any] = [
                "status": "ok", "port": Int(port),
                "url": "http://127.0.0.1:\(port)/", "lan": "http://\(ip):\(port)/",
                "version": "静态 HTML / CSS / JS（无 PHP）",
                "log": logText(), "error": "",
                "runtime": Bundle.main.bundleURL.lastPathComponent + "（App Bundle）",
                "docRoot": s.webRoot.path, "rootDir": ROOT_DIR + "/",
                "index": DEFAULT_INDEX, "rootExists": idxOK, "libs": 0, "mode": "ios"
            ]
            return j(info)
        default: return j(NSNull())
        }
    }
}

/* ───────────────── 注入桥接（等价 Android @JavascriptInterface） ───────────────── */

let SHIM = """
(function(){
  function api(o){
    try{
      var x=new XMLHttpRequest();
      x.open('POST','/__api',false);
      x.setRequestHeader('Content-Type','application/json');
      x.send(JSON.stringify(o));
      return JSON.parse(x.responseText).v;
    }catch(e){ return null; }
  }
  window.HTMLStudio={
    save:function(p,c){ return !!api({op:'save',p:p,c:c}); },
    load:function(p){ return api({op:'load',p:p})||''; },
    remove:function(p){ api({op:'remove',p:p}); },
    mkdir:function(p){ return !!api({op:'mkdir',p:p}); },
    rename:function(a,b){ return !!api({op:'rename',a:a,b:b}); },
    exists:function(p){ return !!api({op:'exists',p:p}); },
    setCur:function(p){ api({op:'setCur',p:p}); },
    getCur:function(){ return api({op:'getCur'})||'index.html'; },
    listTree:function(){ return JSON.stringify(api({op:'listTree'})||[]); },
    serverUrl:function(){ return api({op:'serverUrl'})||''; },
    phpStatus:function(){ return 'ok'; },
    phpInfo:function(){ return JSON.stringify(api({op:'phpInfo'})||{}); },
    phpEnsureRoot:function(){ api({op:'ensureRoot'}); },
    reloadEditor:function(){ api({op:'reloadEditor'}); },
    openServerPage:function(){ api({op:'serverOpen'}); },
    closeServerPage:function(){ api({op:'serverClose'}); },
    copyText:function(t){ api({op:'copyText',c:t}); },
    run:function(p){
      var f=document.getElementById('frame'), v=document.getElementById('preview');
      if(!f||!v) return;
      var games={'内置游戏/吊球合成.html':'ball','内置游戏/星域防线.html':'defense','内置游戏/田园工厂.html':'farm'};
      f.src = games[p] ? ('/__games/'+games[p]) : ('/__files/'+encodeURI(p));
      v.classList.add('on');
    },
    exportCode:function(p,c){ api({op:'clipboard',c:c}); },
    toast:function(t){}, exitPreview:function(){}
  };
  document.addEventListener('DOMContentLoaded',function(){
    var b=document.getElementById('pBack');
    if(b){ b.style.opacity='.72'; b.style.width='40px'; b.style.height='40px'; }
    if(b) b.addEventListener('click',function(){
      var f=document.getElementById('frame'); if(f) f.src='about:blank';
    });
  });
})();
"""

/* ───────────────── 界面 ───────────────── */

final class WebViewController: UIViewController, WKNavigationDelegate, UIScrollViewDelegate {
    private var web: WKWebView?
    private var manager: WKWebView?
    private var backBtn: UIButton?
    private var server: LocalServer?
    private var editorURL: URL?
    private var notice: UILabel?
    private var inManage = false
    private let dark = UIColor(red: 0.051, green: 0.067, blue: 0.090, alpha: 1)

    private func makeConfig() -> WKWebViewConfiguration {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.dataDetectorTypes = []
        if #available(iOS 14.0, *) { cfg.defaultWebpagePreferences.allowsContentJavaScript = true }
        let us = WKUserScript(source: SHIM, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        cfg.userContentController.addUserScript(us)
        return cfg
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = dark

        let wv = WKWebView(frame: view.bounds, configuration: makeConfig())
        configure(wv)
        view.addSubview(wv)
        web = wv

        let mw = WKWebView(frame: view.bounds, configuration: makeConfig())
        configure(mw)
        mw.isHidden = true
        view.addSubview(mw)
        manager = mw

        let btn = UIButton(type: .system)
        btn.setTitle("‹ 返回", for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        btn.setTitleColor(UIColor.white.withAlphaComponent(0.92), for: .normal)
        btn.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        btn.layer.cornerRadius = 9
        btn.frame = CGRect(x: view.bounds.width - 108, y: 44, width: 90, height: 36)
        btn.autoresizingMask = [.flexibleLeftMargin]
        btn.addTarget(self, action: #selector(closePage), for: .touchUpInside)
        btn.isHidden = true
        view.addSubview(btn)
        backBtn = btn

        NotificationCenter.default.addObserver(self, selector: #selector(onServerPage(_:)),
                                               name: NSNotification.Name("HTMLStudioServerPage"),
                                               object: nil)

        guard let ef = Bundle.main.url(forResource: "editor", withExtension: "html"),
              let ed = try? Data(contentsOf: ef),
              let sf = Bundle.main.url(forResource: "server", withExtension: "html"),
              let sd = try? Data(contentsOf: sf) else {
            showNotice("未找到 editor.html / server.html"); return
        }
        guard let srv = LocalServer(editor: ed, manager: sd), let port = srv.start() else {
            showNotice("本地服务启动失败"); return
        }
        server = srv
        guard let url = URL(string: "http://127.0.0.1:\(port)/editor.html") else {
            showNotice("页面地址无效"); return
        }
        editorURL = url
        wv.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    private func configure(_ wv: WKWebView) {
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.isOpaque = false
        wv.backgroundColor = dark
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.showsHorizontalScrollIndicator = false
        wv.scrollView.showsVerticalScrollIndicator = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.delegate = self
        wv.navigationDelegate = self
    }

    @objc private func onServerPage(_ n: Notification) {
        let a = (n.object as? String) ?? ""
        if a == "open" { openPage() }
        else if a == "close" { closePage() }
        else if a == "reload" { reloadEditor() }
    }

    private func openPage() {
        guard let srv = server, let mw = manager, !inManage else { return }
        inManage = true
        let u = URL(string: "http://127.0.0.1:\(srv.port)/server.html")
        if let u = u { mw.load(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData)) }
        mw.isHidden = false
        backBtn?.isHidden = false
        view.bringSubviewToFront(mw)
        if let b = backBtn { view.bringSubviewToFront(b) }
    }

    @objc private func closePage() {
        if !inManage { return }
        inManage = false
        manager?.isHidden = true
        manager?.load(URLRequest(url: URL(string: "about:blank")!))
        backBtn?.isHidden = true
        if let w = web { view.bringSubviewToFront(w) }
    }

    private func reloadEditor() {
        guard let u = editorURL, let w = web else { return }
        w.load(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData))
        closePage()
    }

    private func showNotice(_ text: String) {
        let lb = UILabel(frame: CGRect(x: 20, y: 120, width: view.bounds.width - 40, height: 120))
        lb.text = text
        lb.textAlignment = .center
        lb.numberOfLines = 0
        lb.textColor = .lightGray
        view.addSubview(lb)
        notice = lb
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { scrollView.zoomScale = 1 }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let host = navigationAction.request.url?.host, host == "127.0.0.1" {
            decisionHandler(.allow)
        } else if navigationAction.navigationType == .linkActivated {
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
}
