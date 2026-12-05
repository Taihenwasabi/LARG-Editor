// 构建小程序引擎产物：Dart → JS。
//
// 用法：
//   node tool/build_miniprogram_engine.js
// 产物：
//   dist/miniprogram/engine.js   （小程序直接 require）
//
// 为什么要加 globalThis shim：dart2js 产物在部分小程序基础库环境里
// 拿不到 globalThis。等 Dart 产物不再依赖它时，这个 shim 应当删掉，
// 所以 `tool/check_engine_artifact.js` 会盯着它。

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const entry = path.join('tool', 'miniprogram_bridge.dart');
const outDir = path.join(root, 'dist', 'miniprogram');
const outFile = path.join(outDir, 'engine.js');

fs.mkdirSync(outDir, { recursive: true });

const shim = `(function () {
    if (typeof globalThis === 'undefined') {
        var g = (typeof self !== 'undefined' && self) ||
                (typeof global !== 'undefined' && global) ||
                Function('return this')();
        if (g) { g.globalThis = g; }
    }
})();
`;

const dartBin = process.platform === 'win32' ? 'dart.bat' : 'dart';
execFileSync(dartBin, ['compile', 'js', '-O2', '-o', outFile, entry], {
  cwd: root,
  stdio: 'inherit',
  shell: process.platform === 'win32',
});

const compiled = fs.readFileSync(outFile, 'utf8');
fs.writeFileSync(outFile, shim + compiled, 'utf8');

for (const extra of ['.deps', '.map']) {
  const p = outFile + extra;
  if (fs.existsSync(p)) fs.unlinkSync(p);
}

const stat = fs.statSync(outFile);
const kb = (stat.size / 1024).toFixed(1);
console.log(`engine.js 已生成: ${path.relative(root, outFile)}  ${kb} KB`);
if (stat.size > 300 * 1024) {
  console.warn(`警告: 产物 ${kb} KB 超过 300KB 预算`);
}
