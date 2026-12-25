import UIKit
import WebKit
import Darwin

// HTML 工坊 · iOS 原生壳（Xcode / swiftc 官方工具链编译）
// 纯本地：内置只监听 127.0.0.1 的 HTTP 回环服务，给 WKWebView 一个稳定 origin，
// 同时提供「项目文件层」与「多文件相对引用」——不访问外网、不需要网络权限。
// 编辑器页面在 documentStart 注入 HTMLStudio 同步桥（等价于 Android 的 @JavascriptInterface）。
// 采用 UIScene 生命周期（iOS 13+ 标准，iOS 26 上也可靠）。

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
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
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
        win.backgroundColor = UIColor(red: 0.020, green: 0.027, blue: 0.059, alpha: 1)
        win.rootViewController = WebViewController()
        win.makeKeyAndVisible()
        window = win
    }
}

/* ───────────────── 项目文件层 ───────────────── */

final class Store {
    static let shared = Store()
    let root: URL

    init() {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = d.appendingPathComponent("projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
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
        return seg.isEmpty ? "index.html" : seg.joined(separator: "/")
    }

    func url(_ p: String) -> URL? {
        let s = safe(p)
        let u = root.appendingPathComponent(s)
        let rp = root.path
        let cp = (u.path as NSString).standardizingPath
        guard cp == rp || cp.hasPrefix(rp + "/") else { return nil }
        return URL(fileURLWithPath: cp)
    }

    func write(_ p: String, _ c: String) -> Bool {
        guard let u = url(p), let d = c.data(using: .utf8) else { return false }
        do {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try d.write(to: u, options: .atomic)
            return true
        } catch { return false }
    }

    func read(_ p: String) -> String {
        guard let u = url(p), let d = try? Data(contentsOf: u) else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    func exists(_ p: String) -> Bool {
        guard let u = url(p) else { return false }
        return FileManager.default.fileExists(atPath: u.path)
    }

    func mkdir(_ p: String) -> Bool {
        guard let u = url(p) else { return false }
        do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return true }
        catch { return false }
    }

    func remove(_ p: String) { if let u = url(p) { try? FileManager.default.removeItem(at: u) } }

    func rename(_ a: String, _ b: String) -> Bool {
        guard let x = url(a), let y = url(b) else { return false }
        if !FileManager.default.fileExists(atPath: x.path) { return false }
        if x.path.hasPrefix(root.path + "/") && y.path.hasPrefix(x.path + "/") { return false }
        try? FileManager.default.createDirectory(at: y.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        do { try FileManager.default.moveItem(at: x, to: y); return true } catch { return false }
    }

    var cur: String {
        get { UserDefaults.standard.string(forKey: "htmlstudio_cur") ?? "index.html" }
        set { UserDefaults.standard.set(safe(newValue), forKey: "htmlstudio_cur") }
    }

    func listTree() -> [[String: Any]] {
        var out: [[String: Any]] = []
        func walk(_ dir: URL, _ prefix: String) {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.sorted { a, b in
                    let da = isDir(dir.appendingPathComponent(a).path)
                    let db = isDir(dir.appendingPathComponent(b).path)
                    if da != db { return da }
                    return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
                } ?? []
            for name in items {
                if name.hasPrefix(".") { continue }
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
        walk(root, "")
        return out
    }
}

func isDir(_ path: String) -> Bool {
    var d: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &d) && d.boolValue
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

/* ───────────────── 本地回环服务 ─────────────────
   GET  /editor.html            内嵌编辑器
   GET  /__files/<项目路径>     项目真实文件（让 css/js/图片相对引用生效）
   POST /__api                  同步文件层 API（shim 用同步 XHR 调用）       */

struct Reply {
    let code: String
    let type: String
    let body: Data
}

final class LocalServer {
    private let fd: Int32
    private let editor: Data
    private(set) var port: UInt16 = 0

    init?(editor: Data) {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        fd = s
        self.editor = editor
    }

    func start() -> UInt16? {
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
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
        if path == "/editor.html" || path == "/" {
            return Reply(code: "200 OK", type: "text/html; charset=utf-8", body: editor)
        }
        if path == "/favicon.ico" {
            return Reply(code: "204 No Content", type: "image/x-icon", body: Data())
        }
        if path.hasPrefix("/__files/") {
            let rel = String(path.dropFirst("/__files/".count))
                .removingPercentEncoding ?? ""
            guard let u = Store.shared.url(rel),
                  let d = try? Data(contentsOf: u) else {
                return Reply(code: "404 Not Found", type: utf8, body: Data("not found".utf8))
            }
            return Reply(code: "200 OK", type: mime(u.lastPathComponent) + "; charset=utf-8", body: d)
        }
        if path == "/__api" && method == "POST" {
            return api(body)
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
        case "clipboard":
            let c = (o["c"] as? String) ?? ""
            // 不能 sync 等主线程：页面正被同步 XHR 阻塞，会死锁
            DispatchQueue.main.async { UIPasteboard.general.string = c }
            return j(true)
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
    run:function(p){
      var f=document.getElementById('frame'), v=document.getElementById('preview');
      if(f&&v){ f.src='/__files/'+encodeURI(p); v.classList.add('on'); }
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
    private var server: LocalServer?
    private var notice: UILabel?
    private let dark = UIColor(red: 0.020, green: 0.027, blue: 0.059, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = dark

        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.dataDetectorTypes = []
        if #available(iOS 14.0, *) { cfg.defaultWebpagePreferences.allowsContentJavaScript = true }
        let us = WKUserScript(source: SHIM, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        cfg.userContentController.addUserScript(us)

        let wv = WKWebView(frame: view.bounds, configuration: cfg)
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
        view.addSubview(wv)
        web = wv

        guard let file = Bundle.main.url(forResource: "editor", withExtension: "html"),
              let data = try? Data(contentsOf: file) else {
            showNotice("未找到 editor.html"); return
        }
        guard let srv = LocalServer(editor: data), let port = srv.start() else {
            showNotice("本地服务启动失败"); return
        }
        server = srv
        guard let url = URL(string: "http://127.0.0.1:\(port)/editor.html") else {
            showNotice("页面地址无效"); return
        }
        wv.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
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
}
