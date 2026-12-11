# 游戏包格式契约 PACK_FORMAT v3

这是 LARG Editor 与所有播放器之间**唯一的契约**。

- **行为基准**：LARG_Editor 的 Dart 引擎是唯一行为基准；其它端（quq1、largxk、导出网页、3DS）只允许调用或照抄，不得另立标准。
- **改格式 = 改契约**：动任何字段，必须同步改这份文档，并同步改所有端的解析器。
- **不做容错解析**：JSON 必须合法。引擎直接用标准 `jsonDecode`，非法 JSON 报错而非猜测。
- **v2 新增**：特效（fx），见 §9。**旧包完全兼容**——没有 fx 字段的包行为与 v1 完全一致；任何端遇到不认识的特效一律静默跳过，不报错、不影响游玩。

---

## 1. 目录结构

```
<包名>/
  basicInfo.json          包清单（必需）
  stage/*.json            关卡（至少 1 个）
  check/*.json            校验声明（可选，被 stage 引用时必需）
  item/*.json             剧情物品（可选）
  routes/*.json           预设路线（可选，v3）
  map/map.json            图片地图（可选，v3）
  flow/flow.json          剧情网格（可选，v3）
  assets/                 素材（可选）
    picture/  audio/  video/  model/
```

- 目录名即包名。
- `stage/`、`check/`、`item/`、`routes/` 下的文件名**去扩展名后**就是 id（`1面单.json` → id `1面单`；`check1.json` → id `check1`）。
- 关卡排序按**文件名的数字前缀**（`1`、`2`、`3`…）；无数字前缀的排到最后。
- **空文件（0 字节 / 全空白）跳过并告警**，当作占位文件。其余非法 JSON 直接报错。
- 素材路径一律相对**包根**，用 `/` 分隔（如 `assets/picture/x.png`）。
- `routes/`、`map/`、`flow/` 是**可选扩展**：老引擎不认识会忽略，不影响游玩。

---

## 2. basicInfo.json

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `Id` | string | 建议 | 包唯一 id。注意首字母大写。官方包据此比对合法名单 |
| `gameName` | string | 是 | 包名 |
| `Introduction` | string | 否 | 简介。兼容 `introduction` |
| `official` | string | 否 | `'yes'` / `'no'`，缺省 `'no'`。兼容 `Official` |
| `price` | string | 否 | 价格（字符串，不是数字） |
| `createTime` | string | 否 | 创建日期，如 `2026.9.19` |
| `ageAppropriateness` | string | 否 | 年龄分级，如 `12+` |
| `PublicKey` | string | 否 | 资格校验公钥。兼容 `publicKey` |
| `artStyle` | string | 否 | 美术风格标识，调用端内置对应风格 |
| `points` | string | 否 | 积分名（如「苹果币」），缺省「积分」 |
| `map` | string | 否 | 地图底图相对路径。兼容 `mapImage`。与 `map/map.json` 的 `image` 同义，两处都有时以 `map/map.json.image` 为准 |
| `allowReplay` | int | 否 | 回溯开关（v3）：`1` = 允许回溯、`0` = 禁止回溯；缺省 `1`。整包粒度，不按关卡：为 `0` 时**整包所有节点都不可回溯**（已游玩节点也不能回看），未游玩节点在任何取值下都恒不可回溯。只允许整数 `0` / `1`，其它值报包错误 |
| `buttonCoordinates` | array | 否 | 可点击按钮坐标，见下 |

`buttonCoordinates` 每项：

```json
{ "id": 1, "x": 320, "y": 640 }
```

坐标是**图片原始像素坐标系**（不是屏幕坐标）。

示例：

```json
{
  "gameName": "异常件 0000",
  "Id": "g-official-larg-0000",
  "official": "yes",
  "Introduction": "夜班分拣员收到一件怪包裹……",
  "price": "0",
  "createTime": "2026.11.7",
  "ageAppropriateness": "12+",
  "PublicKey": "LARG-000…",
  "artStyle": "midnightMailroom",
  "points": "线索点",
  "map": "assets/picture/夜班分拣库.png",
  "buttonCoordinates": [
    { "id": 1, "x": 300, "y": 650 }
  ]
}
```

---

## 3. stage/*.json

```json
{
  "id": "s1",
  "background": "assets/picture/夜班分拣库.png",
  "bgm": "assets/audio/录音笔留言.wav",
  "lines": [ … ],
  "checkpoint": [ … ]
}
```

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `id` | string | 建议 | 关卡 id。缺省用文件名去扩展名 |
| `background` | string | 否 | 关卡默认背景 |
| `bgm` | string | 否 | 关卡 BGM，进入本关循环播放，离开即停 |
| `lines` | array | 否 | 台词行 |
| `checkpoint` | array | 否 | 分支选项。空数组 = 结局 |

### 3.1 行（lines）

```json
{
  "lineId": "arrival",
  "type": "narration",
  "speaker": "客服",
  "text": "只要你在电话里承认自己是机主……",
  "image": "assets/picture/异常件面单.png",
  "audio": "assets/audio/录音笔留言.wav",
  "video": "assets/video/回忆.mp4",
  "background": "assets/picture/别的背景.png",
  "sprites": [ { "asset": "assets/picture/a.png", "position": "left" } ]
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `lineId` | string | 关卡内稳定编号，存档定位「玩到第几段话」用，不随增删漂移。缺省按序号兜底 `l1`、`l2`… |
| `type` | string | `narration`（旁白，缺省）或 `dialogue`（对白） |
| `speaker` | string | 说话人，仅 dialogue 有 |
| `text` | string | 台词正文 |
| `image` | string | 进入本行时显示的图片 |
| `audio` | string | 进入本行时自动播放的音频 |
| `video` | string | 进入本行时播放的视频 |
| `background` | string | 覆盖关卡背景；缺省沿用关卡背景 |
| `sprites` | array | 立绘列表，每项 `{ asset, position }`，`position` ∈ `left` / `center` / `right` |

**继承语义**（重要）：
- `background`：本行没写就沿用关卡背景。
- `sprites`：**写了这个字段就整批替换**（空数组 = 明确不显示立绘）；**没写这个字段就沿用上一行的立绘**。
- `image` / `audio` / `video`：逐行独立，不继承。

### 3.2 分支（checkpoint）

```json
{
  "text": "登记这件异常包裹",
  "next": "s2",
  "condition": "map>=1",
  "check": "check1",
  "reward": 10,
  "grant": { "recording": 1 }
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `text` | string | 选项文案 |
| `next` | string | 跳到哪个关卡 id。**省略或 `null` = 终点** |
| `condition` | string | 显示条件，见 §3.3 |
| `check` | string | 关联的校验 id。写 `check1` 或 `check1.json` 都行（解析时去扩展名匹配） |
| `reward` | number | 通过该节点奖励的积分，缺省 0 |
| `grant` | object | 通过时发放的物品 `{ "物品id": 数量 }`，负数为扣减 |

**id 匹配**：stage 里的 `next` 指向 `stage/*.json` 的 `id`（不是文件名）。

### 3.3 条件表达式（condition）

格式：`项目id 运算符 数量`，多项用 `&&` 连接。

- 运算符：`>=` `<=` `==` `!=` `>` `<`
- 不写运算符和数量 = 默认 `>= 1`
- 例：`map>=1`、`label>=2 && gem==1`

**时间条件（v3，可混写）**：

| 写法 | 含义 |
| --- | --- |
| `time.window:22:00-06:00` | 本地时间在窗口内；起止相同=全天；支持跨夜 |
| `date.after:2026-12-01` | 本地日期 ≥ 该日零点 |
| `date.before:2026-12-06` | 本地日期 < 该日零点（严格早于） |
| `weekday:sat,sun` | 本地星期命中之一（`mon..sun`，也接受 `1..7` 与中文单字） |

规则：
- 时间条件需要宿主注入「现在」。**没注入时间时，时间条件一律判不成立**，
  不会误放行。
- 影响过分支后，时间会随存档一起记下（`evalAt`），保证回放一致。
- 自动试玩对时间条件采取「可能成立」的保守判定，不会把夜间分支误报成死路。

---

## 4. check/*.json

声明式校验。**包里不放任何可执行代码**。

```json
{
  "type": "text_answer",
  "verify": "local",
  "ai_pass": "any",
  "ai_points": ["…判定要点…"],
  "fail_text": "…没通过时给玩家看的提示…"
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `type` | string | 校验类型，见下表 |
| `verify` | string | `local`（本地判定）或 `server`（提交后端）。缺省 `local` |
| `answer` | string | 精确答案（`text_answer` + 本地判定用） |
| `requireCount` | number | 需要提交几个物品，缺省按类型推断 |
| `submit_need` | number | 需要提交的物品数量（优先于 `requireCount`） |
| `submit_kinds` | array | 允许的物品类型：`text` / `image` / `audio` / `video` |
| `submit_label` | string | 自定义配额说明文案 |
| `need_text` | bool | 是否需要文字说明 |
| `ai_criteria` | string | 旧写法：AI 判定标准（一整段） |
| `ai_points` | array | AI 判定要点（逐条） |
| `ai_pass` | string | `any` = 任一要点满足即通过；缺省 = 全部满足 |
| `ai_send_items` | array | 判定通过时让 AI 生成并发放的物品，见 §4.2 |
| `fail_text` | string | 没通过时的作者提示 |
| `show_author_hint` | string | `no` = 不显示作者提示（默认显示） |
| `show_ai_reasons` | string | `yes` = 显示 AI 给的理由（默认不显示） |

### 4.1 校验类型

| type | 含义 | 本地判定 | 需要提交 |
|---|---|---|---|
| `photo_submit` | 交照片 | 交够数量即通过 | 1 个 image（可被 `submit_need` 改） |
| `media_submit` | 交媒体（图片/音频/视频任一） | 交够数量即通过 | image / audio / video |
| `text_answer` | 答一段文字 | 与 `answer` 精确比对；走 AI 判定时交给 AI | 需要文字说明 |
| `condition` | 只看条件 | 条件满足即通过 | 无 |

### 4.2 ai_send_items

```json
"ai_send_items": [
  {
    "kind": "text",
    "name": "0000号回执",
    "requirement": "按玩家的决定写一张不超过60字的回执……",
    "quantity": 1,
    "show_in_inventory": "yes",
    "show_in_story": "yes"
  }
]
```

`kind` ∈ `text` / `image` / `audio` / `video`；同名 `kind` 只保留第一条。

---

## 5. item/*.json

剧情物品。

```json
{
  "id": "recording",
  "name": "录音笔",
  "description": "箱子里唯一的线索。",
  "initial": 0,
  "kind": "audio",
  "asset": "assets/audio/录音笔留言.wav"
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | 物品 id。缺省用文件名去扩展名 |
| `name` | string | 显示名。缺省同 id |
| `description` | string | 描述 |
| `initial` | number | 玩家开局就持有的数量，缺省 0 |
| `kind` | string | `text` / `image` / `audio` / `video`。缺省按 `asset` 扩展名推断 |
| `asset` | string | 物品对应的素材相对路径。空 = 纯概念物品（`isConcrete` = false） |

---

## 6. assets/ 素材

- 目录约定：`assets/picture/`、`assets/audio/`、`assets/video/`、`assets/model/`。目录名只是惯例，引擎按扩展名分派。
- 引擎会做**元数据解析**（不负责渲染/播放）：
  - `glb` → glTF 头 + JSON chunk，得出 meshes / materials / animations 计数
  - `mp4` → ISO-BMFF box 树，得出时长、轨道、编码、分辨率
  - `png` → 宽高
  - `wav` → 采样率 / 声道 / 位深
- `fbx` 等格式只登记路径，不做结构化解析。
- 素材来源必须写进 `NOTICE`。

---

## 7. 判定与状态（运行时约定）

供各端实现对齐，编辑器也要能正确预览。

### 7.0 规则权威

**本地判定的唯一实现是 `lib/engine/judge.dart` 的 `LocalJudge`。**
其它端（导出网页版、玩家端、3DS）只允许「调用它」或「照抄它的规则」，
不允许自创；规则常量集中在 `JudgeRules`，导出网页会把常量注入页面，
因此改一处即改全端。

导出网页版需要在 JS 里重写逻辑（不能直接跑 Dart），它与引擎的对应关系是：
`normText()` ↔ `JudgeRules.normalizeText`、`requiredMediaOf()` ↔
`LocalJudge.requiredMedia`，并由 `test/judge_test.dart` 断言两边一致。

### 7.1 文本题（`text_answer`）

- 比较前先 `trim`；`JudgeRules.textAnswerIgnoreCase = true` 时**忽略大小写**。
- `need_text` 缺省为真；为真时空答案不通过。
- `answer` 为空 = **包错误**，判为不通过，绝不能当成自动放行。

### 7.2 素材题（`photo_submit` / `media_submit`）

- 需要的数量：`submit_need` 优先；否则 `requireCount`（>0 时）；都没有则 1。
  `submit_need: 0` 表示明确不需要素材。
- `photo_submit` 只接受图片；`media_submit` 接受图片 / 音频 / 视频。

### 7.3 AI 题

- 只要 `ai_criteria` 或 `ai_points` 非空，该检查点就走 AI 判定。
- **不支持 AI 的端（如导出网页版）必须明确告知并判为不通过**，
  不得按「本地没有答案」直接放行 —— 那等于把未判定伪装成答对。

### 7.4 状态

- **积分**：只有节点被判「通过」才计入 `reward`。
- **物品**：`grant` 在通过时发放；负数扣减。同一节点重复通过**不重复发放**。
- **存档定位**：用 `lineId` 定位「玩到第几段话」；存档与统计必须用它，不用数组下标。
- **已通过节点**：不可被后来的失败覆盖（不降级）。
- **缺失校验**：stage 引用了不存在的 check id = 包错误，不能当成「自动通过」。
- **视频末帧**：视频播完后保留末帧，直到进入没有视频的段落才释放。
- **行音频**：单槽，随台词行切换；进新行先停旧行音频。

---

## 8. 校验清单（编辑器导出前自检）

- [ ] 所有 JSON 合法（无注释、无尾逗号）
- [ ] `stage/*.json` 的 `next` 都能在别的 stage 的 `id` 里找到（或为终点）
- [ ] stage 引用的 `check` id 都存在
- [ ] `condition` 里引用的物品 id 都在 `item/*.json` 里
- [ ] `grant` 里引用的物品 id 都在 `item/*.json` 里
- [ ] 所有素材路径真实存在
- [ ] `basicInfo.json` 的 `Id` / `gameName` 非空
- [ ] 素材来源已登记进 `NOTICE`
- [ ] （v2）特效取值在词表内；`target: sprite:<slot>` 在本关有对应立绘
- [ ] （v3）`map.coordRange`：`map/map.json` 节点像素坐标在 `0..width` / `0..height`
- [ ] （v3）`map.nodeStage`：图片地图节点 `stageId` 存在或为空
- [ ] （v3）`map.nodeDup`：图片地图节点 id 唯一
- [ ] （v3）`map.imagePath`：`map/map.json` 的 `image` 指向的文件在包内存在
- [ ] （v3）`flow.nodeStage`：剧情网格节点 `stageId` 存在或为空

---

## 9. 特效（v2 新增）

### 9.1 三条不变式

1. **声明式**：特效写在包 JSON 里，不是代码。
2. **可忽略**：任何端遇到不认识的 `on`/`type`/`ease` 一律静默跳过（当作无特效），**不报错**。旧引擎读新包不崩，新引擎读旧包表现不变。
3. **组合式**：特效 = 触发器 × 目标 × 动作；封闭词表，不发明私有 DSL。

### 9.2 数据格式

行特效（`stage/*.json` 的 `lines[]` 元素）：

```jsonc
{
  "lineId": "reveal",
  "type": "narration",
  "text": "面单上的名字让你后退半步。",
  "fx": [
    { "on": "enter", "target": "text", "type": "typewriter", "cps": 18 },
    { "on": "enter", "target": "screen", "type": "shake", "intensity": 6, "duration": 350 },
    { "on": "enter", "target": "background", "type": "panZoom", "to": 1.06, "duration": 6000 },
    { "on": "enter", "target": "sprite:hero", "type": "slide", "from": "right", "duration": 240 }
  ]
}
```

过场特效（关卡顶层）：

```jsonc
{
  "id": "s1",
  "fx": {
    "transitionIn":  [{ "on": "transitionIn", "target": "screen", "type": "fade", "duration": 300 }],
    "transitionOut": [{ "on": "transitionOut", "target": "screen", "type": "fade", "duration": 200 }]
  },
  "lines": [ ... ]
}
```

### 9.3 封闭词表

| 维度 | 取值 | 缺省 |
|---|---|---|
| `on` 触发 | `enter` / `exit` / `tap` / `idle` / `transitionIn` / `transitionOut` | `enter` |
| `target` 目标 | `text` / `background` / `screen` / `media` / `sprite:<slot>` | 无特效 |
| `type` 动作 | `fade` / `slide` / `pop` / `shake` / `flash` / `panZoom` / `typewriter` / `tint` | 无特效 |
| `ease` 曲线 | `linear` / `outQuad` / `outCubic` / `inOut` | `outCubic` |

参数：`duration`（ms，缺省 300）、`delay`（ms，缺省 0）、`intensity`/`from`/`to`/`cps`/`distance`/`cycles`（按动作）。

立绘槽位：`sprites[]` 新增 `slot` 字段，`target: sprite:hero` 寻址本行 `slot == "hero"` 的立绘。

### 9.4 各端支持矩阵

| 端 | 支持 |
|---|---|
| 编辑器预览 / 玩家端 | 全量八动作 |
| 导出独立网页 | CSS 可实现子集：`fade` / `slide` / `typewriter`（其余静默跳过） |
| 3DS 端 | 无（全部跳过，符合"老大三没有的不做"） |

### 9.5 动效减弱

尊重系统 / 应用的「减少动态效果」设置：开启后仅保留 `fade` 与 `typewriter` 直通，位移 / 抖动 / 缩放类跳过。
---

## 10. routes/ 预设路线（v3，可选）

一条路线 = 在已有剧情图上按顺序走的一组关卡。**不引入新玩法**：每个节点都必须是
包里已有的 `stage` id，引擎只校验与按序推进。

```jsonc
// routes/mainline.json
{
  "id": "mainline",
  "name": "主线",
  "summary": "按顺序走完三幕",
  "difficulty": 1,
  "nodes": ["s1", "s2", "s3"]
}
```

- 文件名去扩展名即 id，`json` 内的 `id` 可选（不一致时以文件名为准）。
- 校验：节点必须存在；相邻两跳之间必须有真实选项相连（`next` 指向下一跳）。
- 跟随路线时，**只显示能接上下一跳的选项**；接不上时退化为显示全部，
  并标记 `routeBroken`，不卡死玩家。
- 路线跟随状态（id + 位置）随存档保存。
- 不支持的端可完全忽略本节。

---

## 11. map/map.json 图片地图（v3，可选）

底图是**游戏包作者提供的一张图片**，节点坐标是**这张图上的像素坐标**
（原点左上，x 向右、y 向下）。引擎只校验结构与引用，**不解释缩放、不做投影、
不做经纬度换算**；不能画地图的端直接忽略本节。

```jsonc
{
  "image": "assets/picture/city.webp",
  "width": 2048,
  "height": 1536,
  "nodes": [
    {
      "id": "n1",
      "label": "启程",
      "x": 320,
      "y": 640,
      "stageId": "s1",
      "address": "外滩 1 号"
    }
  ],
  "paths": [
    { "id": "line1", "name": "主路", "nodes": ["n1", "n2"] }
  ]
}
```

顶层字段：

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `image` | string | 是 | 底图相对包根路径，如 `assets/picture/city.webp` |
| `width` | number | 是 | 底图**图片像素宽度**，必须 > 0 |
| `height` | number | 是 | 底图**图片像素高度**，必须 > 0 |
| `nodes` | array | 否 | 图片地图节点，见下 |
| `paths` | array | 否 | 地图连线，见下 |

- node = `{ id, label, x, y, stageId, address? }`：`x` / `y` 是**图上像素坐标**，
  必须落在 `0..width` / `0..height`；`stageId` 可为空（装饰点），非空时必须存在。
  `address` 是可选透传字段，引擎不解释。
- path = `{ id, name?, nodes: [nodeId...] }`：地图上的连线，引用的 nodeId 必须存在。
  `paths` **不是**剧情预设路线；剧情预设路线见 `routes/*.json`（§10）。
- 引擎只校验：顶层 `image` 非空、`width` / `height` > 0、节点 id 唯一、
  `0≤x≤width`、`0≤y≤height`、`stageId` 存在或为空、连线引用的 nodeId 存在。
- **不做投影、不解释缩放**：像素坐标直接对应底图像素，缩放由渲染端自行处理。
- 底图来源：`basicInfo.json` 的 `map` 字段与本节的 `image` 是同一张底图的
  两处声明；**两处都有时以 `map/map.json.image` 为准**。

### 11.1 flow/flow.json 剧情网格（v3，可选）

整数网格 + layer 的剧情图，结构沿用原 v3 的 `map/map.json`。本节可选，
老包没有 `flow/` 时按无网格处理。

```jsonc
{
  "background": "",
  "nodes": [
    { "id": "n1", "x": 1, "y": 1, "layer": 0, "stageId": "s1", "label": "启程" }
  ]
}
```

- 坐标是**整数网格 + layer**，不是图片像素坐标、也不是经纬度；点击命中按格子算。
- `stageId` 可为空（装饰节点）；非空时必须存在，否则自检报 `flow.nodeStage`。
- 原整数网格地图内容已迁入本节，`map/map.json` 自 v3 起只表示图片地图。

---

## 12. 版本与兼容

- v2：特效（§9）。
- v3：时间条件（§3.3）、路线（§10）、图片地图（§11）、剧情网格（§11.1），
  全部为**可选**新增。v3 尚未发布；原 v3 的整数网格 `map/map.json` 已迁入
  `flow/flow.json`，v3 的 `map/map.json` 只表示图片地图。
- **v3 纠偏**：v3 曾短暂把 `map/map.json` 定义成地理经纬度版（`lat`/`lng`/`city`/
  `zoom`/`center`），该定义**已作废**，统一为「作者提供的一张底图 + 图上像素坐标」。
  引擎不再读、不再输出 `lat`/`lng`/`city`/`zoom`/`center`。
- 老引擎遇到 v3 内容：未知字段与未知目录一律**静默忽略**，不报错，照常游玩。
- 新引擎遇到老包：缺字段按默认值，不报错；老包没有 `flow/` 时按无网格处理；缺 `allowReplay` 按 `1`（允许回溯）处理。
- `allowReplay` 是 v3 的整包开关：只允许整数 `0` / `1`，非法值按包格式错误处理，不静默吞掉。
- 编辑器导入导出必须**原样保留** `routes/`、`map/`、`flow/` 三个可选节：
  不认识的内容也不丢弃、不改写，导入后再导出应逐字一致。
