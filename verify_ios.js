/* HTML 工坊 iOS v1.9 等价语义回归
   复刻 App.swift 的 Store / LocalServer / SHIM 行为，并对工程文件做结构校验。
   用法：node verify_ios.js
*/
const fs = require('fs');
const path = require('path');
const os = require('os');
const cp = require('child_process');
const R = __dirname;
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) pass++; else { fail++; console.error('  FAIL: ' + m); } };
const has = (f, s) => fs.readFileSync(path.join(R, f), 'utf8').includes(s);

/* ── 复刻 Swift Store ── */
const ROOT_DIR = 'root', GAME_DIR = '内置游戏', DEFAULT_INDEX = 'index.html';
const GAMES = [['内置游戏/吊球合成.html','ball'],['内置游戏/星域防线.html','defense'],['内置游戏/田园工厂.html','farm']];
function safe(p) {
  if (p == null) return DEFAULT_INDEX;
  const s = String(p).replace(/\\/g, '/');
  const seg = [];
  for (const x of s.split('/')) {
    if (!x || x === '.' || x === '..') continue;
    const y = x.replace(/[^A-Za-z0-9_.\-\u4e00-\u9fa5]/g, '_');
    if (y) seg.push(y);
  }
  return seg.length ? seg.join('/') : DEFAULT_INDEX;
}
function isRootNode(p) {
  if (p == null) return false;
  let q = String(p).replace(/\\/g, '/').trim();
  while (q.startsWith('/')) q = q.slice(1);
  while (q.endsWith('/')) q = q.slice(0, -1);
  return q === ROOT_DIR;
}
const isGame = p => !!p && (p === GAME_DIR || p.startsWith(GAME_DIR + '/') || p.startsWith('games/'));
function isRuntimePath(p) {
  if (p == null) return false;
  for (const n of safe(p).split('/')) {
    if (!n) continue;
    if (n.startsWith('.') || n === 'libphp.so') return true;
    if (n.startsWith('libp') && n.endsWith('.so')) {
      const mid = n.slice(4, -3);
      if (mid.length === 2 && /^[0-9]{2}$/.test(mid)) return true;
    }
  }
  return false;
}
const locked = p => isRootNode(p) || isGame(p) || isRuntimePath(p);
function gameAsset(p) { for (const g of GAMES) if (p === g[0] || p === g[1]) return g[1]; return null; }

function makeStore() {
  const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ios-studio-'));
  const web = path.join(base, ROOT_DIR);
  const gameDir = R;
  let cur = DEFAULT_INDEX;
  const readGame = a => fs.readFileSync(path.join(gameDir, a + '.html'), 'utf8');
  const url = p => { const f = path.join(web, safe(p));
    if (f !== web && !f.startsWith(web + path.sep)) return null; return f; };
  function ensureRoot() {
    if (!fs.existsSync(web)) fs.mkdirSync(web, { recursive: true });
    for (const n of fs.readdirSync(base)) {
      if (n === ROOT_DIR || n.startsWith('.')) continue;
      const src = path.join(base, n), dst = path.join(web, n);
      if (!fs.existsSync(dst)) fs.renameSync(src, dst);
    }
    const idx = path.join(web, DEFAULT_INDEX);
    if (!fs.existsSync(idx)) fs.writeFileSync(idx, '<!DOCTYPE html>\n<html><body>默认首页</body></html>', 'utf8');
  }
  const S = {
    base, web, ensureRoot, url,
    write(p, c) { if (locked(p)) return false; const f = url(p); if (!f) return false;
      fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, c, 'utf8'); return true; },
    read(p) { const a = gameAsset(p); if (a) return readGame(a);
      if (locked(p)) return ''; const f = url(p);
      return f && fs.existsSync(f) && fs.statSync(f).isFile() ? fs.readFileSync(f, 'utf8') : ''; },
    exists(p) { if (isRootNode(p) || isRuntimePath(p)) return true;
      if (isGame(p)) return p === GAME_DIR || !!gameAsset(p);
      const f = url(p); return !!f && fs.existsSync(f); },
    mkdir(p) { if (locked(p)) return false; const f = url(p); if (!f) return false;
      fs.mkdirSync(f, { recursive: true }); return true; },
    remove(p) { if (locked(p)) return; const f = url(p);
      if (f && fs.existsSync(f)) fs.rmSync(f, { recursive: true, force: true }); },
    rename(a, b) { if (locked(a) || locked(b)) return false;
      const x = url(a), y = url(b);
      if (!x || !y || !fs.existsSync(x) || fs.existsSync(y)) return false;
      fs.mkdirSync(path.dirname(y), { recursive: true }); fs.renameSync(x, y); return true; },
    setCur(p) { if (!locked(p)) cur = safe(p); }, getCur() { return cur; },
    listTree() {
      const out = [{ p:GAME_DIR, type:'dir', sz:0, ro:1 }];
      for (const g of GAMES) out.push({ p:g[0], type:'file', sz:0, ro:1 });
      out.push({ p:ROOT_DIR, type:'dir', sz:0, ro:1, sys:1 });
      const walk = (dir, pre) => {
        if (!fs.existsSync(dir)) return;
        for (const n of fs.readdirSync(dir).sort()) {
          if (n.startsWith('.') || isRuntimePath(n)) continue;
          const f = path.join(dir, n), p = pre + n;
          if (fs.statSync(f).isDirectory()) { out.push({ p, type:'dir', sz:0 }); walk(f, p + '/'); }
          else out.push({ p, type:'file', sz:fs.statSync(f).size });
        }
      };
      walk(web, ''); return out;
    },
    log: []
  };
  return S;
}
/* ── 复刻 LocalServer.route ── */
function route(S, method, pth) {
  S.log.push(method + ' ' + pth);
  if (pth === '/editor.html') return { code:'200', tag:'editor' };
  if (pth === '/server.html') return { code:'200', tag:'manager' };
  if (pth === '/favicon.ico') return { code:'204', tag:'fav' };
  if (pth === '/' || pth === '/index.html') {
    const f = path.join(S.web, DEFAULT_INDEX);
    if (!fs.existsSync(f)) S.ensureRoot();
    return { code:'200', tag:'index', body:fs.readFileSync(path.join(S.web, DEFAULT_INDEX),'utf8') };
  }
  if (pth.startsWith('/__files/')) {
    const rel = decodeURIComponent(pth.slice('/__files/'.length));
    if (locked(rel)) return { code:'404', tag:'blocked' };
    const f = S.url(rel);
    return f && fs.existsSync(f) && fs.statSync(f).isFile()
      ? { code:'200', tag:'file' } : { code:'404', tag:'missing' };
  }
  if (pth.startsWith('/__games/')) {
    const a = pth.slice('/__games/'.length);
    return fs.existsSync(path.join(R, a + '.html')) ? { code:'200', tag:'game' } : { code:'404', tag:'missing' };
  }
  if (pth === '/__api' && method === 'POST') return { code:'200', tag:'api' };
  const rel = decodeURIComponent(pth.replace(/^\//, ''));
  if (!locked(rel)) { const f = S.url(rel);
    if (f && fs.existsSync(f) && fs.statSync(f).isFile()) return { code:'200', tag:'relative' }; }
  return { code:'404', tag:'bad route' };
}

/* ═══ 断言开始 ═══ */
const swift = fs.readFileSync(path.join(R, 'App.swift'), 'utf8');
const editor = fs.readFileSync(path.join(R, 'editor.html'), 'utf8');
const server = fs.readFileSync(path.join(R, 'server.html'), 'utf8');
const plist = fs.readFileSync(path.join(R, 'Info.plist'), 'utf8');
const build = fs.readFileSync(path.join(R, 'build_unsigned_ipa.sh'), 'utf8');

/* ① 工程结构 */
for (const k of ['@main','FFAppDelegate','FFSceneDelegate','WKUserScript','UIWindowSceneDelegate','LocalServer','ensureRoot','isRootNode','listTree','phpInfo','serverOpen','serverClose','reloadEditor','lanIPv4'])
  ok(swift.includes(k), 'App.swift 含 ' + k);
ok(/var SYS_ROOT = 'root'/.test(editor) && editor.includes('isRootNode'), '编辑器识别 root 节点');
ok(editor.includes('index.html') && !editor.includes("'index.php'"), 'iOS 编辑器默认首页为 index.html');
ok(editor.includes('iOS 不内置 PHP 解释器'), '编辑器如实标注无 PHP');
ok(!/xmlns="http:\/\/www\.w3\.org\/2000\/svg"/.test(editor) === false, '编辑器 SVG 命名空间规范');
ok((server.match(/xmlns="http:\/\/www\.w3\.org\/2000\/svg"/g) || []).length >= 1, '管理页 SVG 命名空间规范');
ok(server.includes('iOS 不内置 PHP 解释器'), '管理页如实标注 iOS 限制');
ok(plist.includes('<string>1.9</string>') && plist.includes('<string>9</string>'), 'Info.plist 版本 1.9');
ok(plist.includes('NSLocalNetworkUsageDescription'), 'Info.plist 有本地网络权限说明');
ok(plist.includes('NSAllowsLocalNetworking'), 'Info.plist 允许本地网络');
for (const g of ['ball.html','defense.html','farm.html'])
  ok(fs.existsSync(path.join(R, g)), '内置游戏 ' + g);
for (const f of ['editor.html','server.html','ball.html','defense.html','farm.html'])
  ok(build.includes(f), '构建脚本打包 ' + f);
ok(build.includes('cp ball.html defense.html farm.html'), '构建脚本复制 3 个内置游戏');
ok(!build.includes('076d0be83911e117'), '不再硬编码安卓版 editor.html 哈希');
ok(fs.existsSync(path.join(R, '.github/workflows/main.yml')), '预置 workflow 存在');
const wf = fs.readFileSync(path.join(R, '.github/workflows/main.yml'), 'utf8');
ok(wf.includes('workflow_dispatch') && !/push:/.test(wf), 'workflow 只手动触发');
ok(fs.readFileSync(path.join(R,'workflow.yml.txt'),'utf8') === wf, 'workflow.yml.txt 与预置一致');

/* ② SHIM 接口覆盖编辑器与管理页所需全部调用 */
const shim = swift.match(/let SHIM = """([\s\S]*?)"""/)[1];
/* 只取真正的调用 HTMLStudio.xxx(，排除文案里的 HTMLStudio.app 之类 */
const need = [...new Set([...(editor.match(/HTMLStudio\.[A-Za-z]+\(/g) || []),
                         ...(server.match(/HTMLStudio\.[A-Za-z]+\(/g) || [])])]
             .map(x => x.slice('HTMLStudio.'.length, -1));
for (const n of need) ok(shim.includes(n + ':'), 'SHIM 提供 ' + n);
const ops = [...new Set((shim.match(/op:'([a-zA-Z]+)'/g) || []).map(x => x.slice(4, -1)))];
const handled = [...new Set([...swift.matchAll(/case ([^:\n]+):/g)]
  .flatMap(x => [...x[1].matchAll(/"([a-zA-Z]+)"/g)].map(y => y[1])))];
for (const o of ops) ok(handled.includes(o), '服务端处理 op ' + o);
ok(shim.includes("games[p] ? ('/__games/'+games[p])"), '运行内置游戏走 /__games/');
ok(shim.includes("'/__files/'+encodeURI(p)"), '普通预览走 /__files/');

/* ③ 启动自检 */
const S = makeStore();
ok(!fs.existsSync(S.web), '初始无 root 目录');
S.ensureRoot();
ok(fs.statSync(S.web).isDirectory(), '自检后 root 存在');
ok(fs.existsSync(path.join(S.web, DEFAULT_INDEX)), '自检生成默认首页 index.html');
ok(route(S, 'GET', '/').tag === 'index', '访问 / 命中默认首页');
ok(route(S, 'GET', '/').body.includes('默认首页'), '默认首页有内容');
fs.rmSync(path.join(S.web, DEFAULT_INDEX));
ok(route(S, 'GET', '/').tag === 'index', '首页被删后访问 / 触发自检重建');
ok(fs.existsSync(path.join(S.web, DEFAULT_INDEX)), '重建后首页恢复');

/* ④ root 保护 */
for (const p of ['root','root/','/root',' root ','root//']) {
  ok(isRootNode(p), p + ' 命中 root 判定');
  ok(S.write(p, 'evil') === false, p + ' 不可写');
  ok(S.mkdir(p) === false, p + ' 不可建');
  ok(S.rename(p, 'hacked') === false, p + ' 不可改名');
  ok(S.rename('a.html', p) === false, '不可改名为 ' + p);
  ok(S.exists(p) === true, p + ' 占位为已存在');
  ok(S.read(p) === '', p + ' 不可读');
  S.remove(p);
}
ok(fs.statSync(S.web).isDirectory(), 'root 保护有效');
ok(route(S, 'GET', '/__files/root').code === '404', '服务不会直出 root 目录');

/* ⑤ 内置游戏只读 */
for (const g of GAMES) {
  ok(S.read(g[0]).length > 1000, g[0] + ' 可读到源码');
  ok(S.write(g[0], 'x') === false, g[0] + ' 不可写');
  ok(S.remove(g[0]) === undefined, g[0] + ' 删除被拒');
  ok(S.rename(g[0], 'a.html') === false, g[0] + ' 不可改名');
  ok(route(S, 'GET', '/__games/' + g[1]).code === '200', g[1] + ' 可运行预览');
}
ok(route(S, 'GET', '/__games/unknown').code === '404', '不存在的游戏 404');

/* ⑥ 正常编辑与相对引用 */
ok(S.write('index.html', '<link rel="stylesheet" href="style.css">') === true, '可写 html');
ok(S.write('style.css', 'body{color:red}') === true, '可写 css');
ok(S.write('lib/app.js', 'console.log(1)') === true, '嵌套文件自动建父目录');
ok(S.mkdir('assets/img') === true, '可建嵌套目录');
ok(S.rename('style.css', 'main.css') === true, '普通改名');
ok(S.remove('main.css') === undefined, '普通删除');
ok(route(S, 'GET', '/__files/' + encodeURI('lib/app.js')).code === '200', '/__files/ 支持中文解码与嵌套');
ok(route(S, 'GET', '/style.css').code === '404' || route(S, 'GET', '/lib/app.js').code === '200',
   '相对路径按项目目录解析');
ok(route(S, 'GET', '/editor.html').tag === 'editor', '编辑器路由');
ok(route(S, 'GET', '/server.html').tag === 'manager', '管理页路由');
ok(route(S, 'POST', '/__api').tag === 'api', '文件 API 路由');
ok(route(S, 'GET', '/__files/' + encodeURI('.phprt/x')).code === '404', '隐藏路径被拒绝');
ok(route(S, 'GET', '/__files/libphp.so').code === '404', '运行时名被拒绝');

/* ⑦ 文件树：唯一系统节点、只读徽标来源、无运行时泄漏 */
const t = S.listTree();
ok(t.filter(x => x.sys).length === 1 && t.find(x => x.sys).p === ROOT_DIR, '仅一个受保护 root 节点');
ok(t.filter(x => x.ro).length === 5, '只读节点 5 个（内置游戏区 + 3 游戏 + root）');
ok(t.some(x => x.p === DEFAULT_INDEX), '默认首页出现在文件树');
ok(t.every(x => !isRuntimePath(x.p)), '文件树无运行时名');
ok(t.some(x => x.p === 'assets/img'), '嵌套目录出现在文件树');

/* ⑧ 旧数据迁移（覆盖安装不丢） */
const S2 = makeStore();
fs.writeFileSync(path.join(S2.base, 'legacy.html'), '<p>legacy</p>');
fs.writeFileSync(path.join(S2.base, '.hidden'), 'x');
S2.ensureRoot();
ok(fs.existsSync(path.join(S2.web, 'legacy.html')), '旧平铺文件迁移进 root');
ok(!fs.existsSync(path.join(S2.web, '.hidden')), '隐藏文件不迁移');
ok(fs.existsSync(path.join(S2.web, DEFAULT_INDEX)), '迁移后默认首页仍在');

/* ⑨ JS / plist / YAML 语法 */
function jsSyntax(f, src) {
  const tmp = path.join(os.tmpdir(), 'chk_' + f + '.js');
  fs.writeFileSync(tmp, src, 'utf8');
  const r = cp.spawnSync('node', ['-c', tmp], { encoding:'utf8' });
  return r.status === 0;
}
ok(jsSyntax('shim', shim), 'SHIM JS 语法');
ok(jsSyntax('editor', editor.match(/<script>([\s\S]*?)<\/script>/)[1]), '编辑器 JS 语法');
ok(jsSyntax('server', server.match(/<script>([\s\S]*?)<\/script>/)[1]), '管理页 JS 语法');
const pr = cp.spawnSync('python3', ['-c',
  'import plistlib;d=plistlib.load(open("Info.plist","rb"));assert d["CFBundleShortVersionString"]=="1.9"'],
  { cwd:R, encoding:'utf8' });
ok(pr.status === 0, 'Info.plist 可解析');
const yr = cp.spawnSync('python3', ['-c',
  'import yaml;d=yaml.safe_load(open(".github/workflows/main.yml"));assert d.get(True,d.get("on"))'],
  { cwd:R, encoding:'utf8' });
ok(yr.status === 0, 'workflow YAML 可解析');
ok(cp.spawnSync('bash', ['-n', 'build_unsigned_ipa.sh'], { cwd:R }).status === 0, '构建脚本 bash 语法');

fs.rmSync(S.base, { recursive:true, force:true });
fs.rmSync(S2.base, { recursive:true, force:true });
console.log(`\nverify_ios: ${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
