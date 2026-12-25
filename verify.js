/* 模拟 iOS 壳：实现与 main.swift 相同路由的本地服务 + documentStart 注入 SHIM，
   用 Chromium 验证 editor.html 在 native 路径下的完整交互（非真机，但逻辑等价）。*/
const http = require('http');
const fs = require('fs');
const puppeteer = require('puppeteer');
const DIR = __dirname;
const SHIM = fs.readFileSync(DIR + '/shim.js', 'utf8');

const files = Object.create(null);   // 项目文件（对应 Documents/projects）
let cur = 'index.html';

function api(o) {
  const op = o.op, p = o.p || '';
  switch (op) {
    case 'save': files[p] = o.c || ''; return true;
    case 'load': return files[p] || '';
    case 'remove':
      for (const k of Object.keys(files)) if (k === p || k.startsWith(p + '/')) delete files[k];
      return true;
    case 'mkdir': return true;
    case 'rename':
      for (const k of Object.keys(files))
        if (k === o.a || k.startsWith(o.a + '/')) { files[o.b + k.slice(o.a.length)] = files[k]; delete files[k]; }
      return true;
    case 'exists': return !!files[p];
    case 'setCur': cur = p; return true;
    case 'getCur': return cur;
    case 'listTree': {
      const dirs = new Set(), out = [];
      Object.keys(files).forEach(k => {
        const seg = k.split('/'); seg.pop(); let acc = '';
        for (const x of seg) { acc = acc ? acc + '/' + x : x; dirs.add(acc); }
      });
      [...dirs].sort().forEach(p => out.push({ p, type: 'dir', sz: 0 }));
      Object.keys(files).sort().forEach(p => out.push({ p, type: 'file', sz: files[p].length }));
      return out;
    }
    case 'clipboard': return true;
    default: return null;
  }
}
function mime(n) {
  const x = n.toLowerCase();
  if (/\.html?$/.test(x)) return 'text/html; charset=utf-8';
  if (x.endsWith('.css')) return 'text/css; charset=utf-8';
  if (/\.js$/.test(x)) return 'text/javascript; charset=utf-8';
  if (x.endsWith('.png')) return 'image/png';
  return 'application/octet-stream';
}
const srv = http.createServer((req, res) => {
  let body = '';
  req.on('data', c => body += c);
  req.on('end', () => {
    const u = req.url.split('?')[0];
    const head = { 'Access-Control-Allow-Origin': '*', 'Cache-Control': 'no-store' };
    if (u === '/editor.html' || u === '/') {
      res.writeHead(200, { ...head, 'Content-Type': 'text/html; charset=utf-8' });
      res.end(fs.readFileSync(DIR + '/editor.html')); return;
    }
    if (u === '/favicon.ico') { res.writeHead(204, head); res.end(); return; }
    if (u.startsWith('/__files/')) {
      const k = decodeURIComponent(u.slice('/__files/'.length));
      if (files[k] === undefined) { res.writeHead(404, head); res.end('not found'); return; }
      res.writeHead(200, { ...head, 'Content-Type': mime(k) });
      res.end(files[k]); return;
    }
    if (u === '/__api' && req.method === 'POST') {
      let v = null;
      try { v = api(JSON.parse(body)); } catch (e) {}
      res.writeHead(200, { ...head, 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ v })); return;
    }
    res.writeHead(404, head); res.end('bad route');
  });
});

(async () => {
  await new Promise(r => srv.listen(0, '127.0.0.1', r));
  const port = srv.address().port;
  const url = 'http://127.0.0.1:' + port + '/editor.html';
  const b = await puppeteer.launch({
    executablePath: '/usr/local/bin/chromium', headless: 'new',
    args: ['--no-sandbox', '--disable-dev-shm-usage', '--use-gl=swiftshader',
           '--autoplay-policy=no-user-gesture-required']
  });
  const p = await b.newPage();
  const errs = [];
  p.on('pageerror', e => errs.push('PAGE ' + e.message));
  p.on('response', r => { if (r.status() >= 400) console.log('HTTP', r.status(), r.url()); });
  p.on('console', m => { if (m.type() === 'error') errs.push('CONSOLE ' + m.text()); });
  await p.setViewport({ width: 412, height: 915, deviceScaleFactor: 2 });
  await p.evaluateOnNewDocument(SHIM);
  await p.goto(url, { waitUntil: 'networkidle0' });
  await new Promise(r => setTimeout(r, 300));

  const init = await p.evaluate(() => ({
    native: window.__studio.native, cur: window.__studio.getCur(),
    lines: document.getElementById('capInfo').textContent,
    backOpacity: document.getElementById('pBack').style.opacity
  }));

  // 新建文件夹 + 文件
  await p.click('#treeBtn'); await new Promise(r => setTimeout(r, 260));
  await p.click('#newDir');
  await p.evaluate(() => { document.getElementById('askIn').value = 'proj/assets'; });
  await p.click('#askYes'); await new Promise(r => setTimeout(r, 120));
  await p.click('#newFile');
  await p.evaluate(() => { document.getElementById('askIn').value = 'proj/a.html'; });
  await p.click('#askYes'); await new Promise(r => setTimeout(r, 200));
  const created = await p.evaluate(() => ({
    cur: window.__studio.getCur(),
    paths: window.__studio.tree().map(x => x.type[0] + ':' + x.p)
  }));

  // 示例多文件项目
  await p.evaluate(() => document.getElementById('veil').click());
  await p.click('#tpl');
  await p.evaluate(() => { document.getElementById('askIn').value = '1'; });
  await p.click('#askYes'); await new Promise(r => setTimeout(r, 220));
  const tpl = await p.evaluate(() => ({
    cur: window.__studio.getCur(),
    files: window.__studio.tree().filter(x => x.type === 'file').map(x => x.p),
    css: window.__studio.read('demo/style.css').length,
    js: window.__studio.read('demo/app.js').length
  }));

  // 运行：iframe 应指向本地服务的 /__files/demo/index.html
  await p.click('#run'); await new Promise(r => setTimeout(r, 700));
  const run = await p.evaluate(() => ({
    previewOn: document.getElementById('preview').classList.contains('on'),
    src: document.getElementById('frame').src
  }));
  const frame = p.frames().find(f => f !== p.mainFrame());
  const visual = frame ? await frame.evaluate(() => {
    const h = document.querySelector('h1'), btn = document.getElementById('go');
    return {
      title: h ? h.textContent : '',
      cardBg: h ? getComputedStyle(h).color : '',
      bodyBg: getComputedStyle(document.body).backgroundImage.slice(0, 30),
      btnText: btn ? btn.textContent : ''
    };
  }) : { err: 'no-frame' };
  if (frame) { await frame.click('#go'); await new Promise(r => setTimeout(r, 200)); }
  const linked = frame ? await frame.evaluate(() => document.getElementById('go').textContent) : '';
  await p.screenshot({ path: '/data/workspace/工坊_iOS_运行预览.png' });

  // 返回编辑器
  await p.click('#pBack'); await new Promise(r => setTimeout(r, 200));
  const back = await p.evaluate(() => ({
    previewOn: document.getElementById('preview').classList.contains('on'),
    frameSrc: document.getElementById('frame').src
  }));

  console.log(JSON.stringify({ init, created, tpl, run, visual, linked, back,
                               files: Object.keys(files), errors: errs.length, err: errs }, null, 1));
  await b.close(); srv.close();
})();
