// 产物冒烟测试：在 Node 里模拟小程序调用桥。
//
// 用法：node tool/smoke_miniprogram_engine.js
// 覆盖：加载包 → 地理地图/剧情网格 op → 推进 → 选项 → 存档 → 读档 → 空选项关卡结局 → 随机复现。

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
check('带出回溯开关', loaded.allowReplay === 1, `allowReplay=${loaded.allowReplay}`);
check('带出路线', Array.isArray(loaded.routes) && loaded.routes.length > 0,
  JSON.stringify(loaded.routes));
check('带出图片地图', loaded.map !== null && Array.isArray(loaded.map.paths) &&
  typeof loaded.map.image === 'string' && loaded.map.width > 0 &&
  loaded.map.height > 0, JSON.stringify(loaded.map));
check('带出剧情网格', loaded.flow !== null && Array.isArray(loaded.flow.nodes),
  JSON.stringify(loaded.flow));

console.log('== 地图与剧情网格 op ==');
const mapOp = call({ op: 'map' });
check('map 返回图片地图', mapOp.ok && mapOp.map.image === 'assets/picture/map.png' &&
  mapOp.map.nodes[0].x === 220 && mapOp.map.nodes[0].y === 180 &&
  mapOp.map.paths.length > 0, JSON.stringify(mapOp).slice(0, 160));
check('map 不带经纬度字段', !('lat' in mapOp.map) && !('lng' in mapOp.map) &&
  !('city' in mapOp.map) && !('zoom' in mapOp.map) && !('center' in mapOp.map),
  JSON.stringify(mapOp.map).slice(0, 160));
const flowOp = call({ op: 'flow' });
check('flow 返回网格剧情图', flowOp.ok && flowOp.flow.nodes[0].x === 1 &&
  flowOp.flow.nodes[0].layer === 0, JSON.stringify(flowOp).slice(0, 160));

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
const tooBig = call({ op: 'pad', blob: 'x'.repeat(2 * 1024 * 1024 + 10) });
check('超大入参被拒', tooBig.ok === false && tooBig.code === 'INPUT_TOO_LARGE', JSON.stringify(tooBig).slice(0, 80));

console.log('== AI 两段式（本地伪造响应，不联网）==');
const aiFilesRaw = {
  'basicInfo.json': JSON.stringify({ gameName: 'ai示例', Id: 'aipack' }),
  'stage/1.json': JSON.stringify({
    id: 's1',
    lines: [{ type: 'narration', text: 'x', lineId: 'l1' }],
    checkpoint: [{ text: '交卷', next: '', check: 'a1', reward: 5 }],
  }),
  'check/a1.json': JSON.stringify({ type: 'text_answer', verify: 'ai', ai_points: ['讲到湖'] }),
};
const aiFiles = {};
for (const [k, v] of Object.entries(aiFilesRaw)) aiFiles[k] = Array.from(Buffer.from(v, 'utf8'));
const aiLoaded = call({ op: 'load', packName: 'aipack', files: aiFiles });
check('加载 AI 示例包', aiLoaded.ok, aiLoaded.reason);

const prepared = call({
  op: 'aiPrepare',
  checkId: 'a1',
  question: '问',
  answer: '答',
  now: 1000,
  config: {
    baseUrl: 'https://api.example.com',
    model: 'm',
    apiKey: 'k-test',
    timeoutMs: 30000,
    maxTokens: 400,
  },
});
check('准备出请求', prepared.ok && typeof prepared.token === 'string', JSON.stringify(prepared).slice(0, 120));
check('请求带鉴权头', prepared.request && prepared.request.headers.Authorization === 'Bearer k-test');
check('请求体不含 key', prepared.request && !prepared.request.body.includes('k-test'));
const consumed = call({
  op: 'aiConsume',
  token: prepared.token,
  statusCode: 200,
  body: JSON.stringify({ choices: [{ message: { content: '{"decision":"pass","confidence":0.9}' } }] }),
});
check('消费出判定', consumed.ok && consumed.verdict.decision === 'pass', JSON.stringify(consumed));
const replay = call({ op: 'aiConsume', token: prepared.token, statusCode: 200, body: '{}' });
check('同 token 不能重放', replay.ok === false, JSON.stringify(replay));
const authFail = (() => {
  const p = call({ op: 'aiPrepare', checkId: 'a1', question: 'q', answer: 'a', now: 1,
    config: { baseUrl: 'https://x', model: 'm', apiKey: 'k' } });
  return call({ op: 'aiConsume', token: p.token, statusCode: 401, body: '' });
})();
check('401 归为鉴权失败', authFail.ok === false && authFail.code === 'AI_AUTHFAILED', JSON.stringify(authFail));
const notConfigured = call({ op: 'aiPrepare', checkId: 'a1', question: 'q', answer: 'a', now: 1, config: {} });
check('未配置归为 AI_NOT_CONFIGURED', notConfigured.ok === false && notConfigured.code === 'AI_NOT_CONFIGURED', JSON.stringify(notConfigured));

console.log('== 云存档决策 ==');
const plan1 = call({ op: 'syncPlan', packageId: 'p', localSlots: [] });
check('云端空时推本地', plan1.ok && plan1.plan.action === 'push', JSON.stringify(plan1));
const mk = (slot, at) => ({ packageId: 'p', stageId: 's1', slotId: slot, savedAt: at, values: {}, passedChecks: [] });
const plan2 = call({
  op: 'syncPlan',
  packageId: 'p',
  localSlots: [mk('m1', 9)],
  remote: { packageId: 'p', deviceId: 'd', updatedAt: 5, slots: [mk('m1', 5), mk('m3', 8)] },
});
check('两边各有更新时合并', plan2.ok && plan2.plan.action === 'merge' && plan2.plan.slots.length === 2,
  JSON.stringify(plan2.plan));

console.log(failures === 0 ? '\nSMOKE PASS' : `\nSMOKE FAIL (${failures})`);
process.exit(failures === 0 ? 0 : 1);
