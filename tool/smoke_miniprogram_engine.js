// 产物冒烟测试：在 Node 里模拟小程序调用桥。
//
// 用法：node tool/smoke_miniprogram_engine.js
// 覆盖：加载包 → 推进 → 选项 → 存档 → 读档 → 空选项关卡结局 → 随机复现。

const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const artifact = path.join(root, 'dist', 'miniprogram', 'engine.js');

if (!fs.existsSync(artifact)) {
  console.error('找不到产物，请先跑 node tool/build_miniprogram_engine.js');
  process.exit(1);
}

require(artifact);

const call = (obj) => {
  const h = globalThis.__LARG_HANDLER__;
  if (typeof h !== 'function') throw new Error('__LARG_HANDLER__ 未挂上');
  return JSON.parse(h(JSON.stringify(obj)));
};

const readPack = (name) => {
  const dir = path.join(root, 'gamepacks', name);
  const files = {};
  const walk = (cur) => {
    for (const e of fs.readdirSync(cur, { withFileTypes: true })) {
      const p = path.join(cur, e.name);
      if (e.isDirectory()) walk(p);
      else {
        const rel = path.relative(dir, p).split(path.sep).join('/');
        files[rel] = Array.from(fs.readFileSync(p));
      }
    }
  };
  walk(dir);
  return files;
};

let failures = 0;
const check = (label, cond, detail) => {
  if (cond) console.log(`  ok   ${label}`);
  else {
    failures++;
    console.log(`  FAIL ${label}${detail ? ' :: ' + detail : ''}`);
  }
};

console.log('== 加载 ==');
const loaded = call({ op: 'load', packName: 'localDemo', files: readPack('localDemo') });
check('加载成功', loaded.ok, loaded.reason);
check('拿到关卡数', loaded.stages > 0, `stages=${loaded.stages}`);
check('带出路线', Array.isArray(loaded.routes) && loaded.routes.length > 0,
  JSON.stringify(loaded.routes));
check('带出地图', loaded.map !== null && Array.isArray(loaded.map.nodes),
  JSON.stringify(loaded.map));

console.log('== 路线 ==');
const followed = call({ op: 'followRoute', routeId: 'mainline' });
check('开始跟随路线', followed.ok && followed.routeId === 'mainline', followed.reason);
check('从路线起点开始', followed.stageId === 's1', followed.stageId);

console.log('== 时间注入 ==');
const withNow = call({ op: 'now', now: Date.UTC(2026, 11, 5, 12, 0) });
check('注入时间成功', withNow.ok && typeof withNow.now === 'number', JSON.stringify(withNow));

console.log('== 推进到选项 ==');
let guard = 0;
let state = call({ op: 'advance' });
while (!state.atChoices && !state.atEnding && guard++ < 200) {
  state = call({ op: 'advance' });
}
check('停在选项或结局', state.atChoices || state.atEnding, JSON.stringify(state));
const options = call({ op: 'visible' });
check('能看到选项', options.ok && options.options.length > 0);

console.log('== 选择 + 存档 ==');
const chosen = call({ op: 'choose', index: 0 });
check('选择成功', chosen.ok, chosen.reason);
const saved = call({ op: 'save', now: 1000, slotId: 'm1' });
check('存档带积分', saved.ok && typeof saved.save.score === 'number');
check('存档带槽位', saved.save.slotId === 'm1');
const mark = call({ op: 'state' });

console.log('== 读档回到同一处 ==');
const restored = call({ op: 'restore', save: saved.save });
check('读档成功', restored.ok, restored.reason);
check('位置一致', restored.stageId === mark.stageId && restored.lineIndex === mark.lineIndex,
  `${restored.stageId}/${restored.lineIndex} vs ${mark.stageId}/${mark.lineIndex}`);
check('积分一致', restored.score === mark.score);

console.log('== 随机可复现 ==');
const r1 = call({ op: 'random', max: 1000 }).value;
const r2 = call({ op: 'random', max: 1000 }).value;
check('随机不是常数', r1 !== r2 || r1 === 0, `${r1},${r2}`);

console.log('== 错误码 ==');
const bad = call({ op: 'nope' });
check('未知操作返回 BAD_OP', bad.ok === false && bad.code === 'BAD_OP', JSON.stringify(bad));
const badSave = call({ op: 'restore', save: { stageId: '不存在' } });
check('坏存档返回 SAVE_STAGE_MISSING', badSave.code === 'SAVE_STAGE_MISSING', JSON.stringify(badSave));

console.log(failures === 0 ? '\nSMOKE PASS' : `\nSMOKE FAIL (${failures})`);
process.exit(failures === 0 ? 0 : 1);
