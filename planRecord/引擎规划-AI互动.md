# LARG 引擎规划：AI 互动剧本（续）

> 来源：玩家端 2026-11-29 的《AI 互动剧本功能规划》与《待办》§8。
> 本文只回答一个问题：**这些功能里，属于「LARG 引擎」的部分怎么落地。**
> 编辑器界面、玩家端 UI、后端不在本文范围。

---

## 0. 先定权威：引擎管什么，AI 不能管什么

这是整套规划的前提，写在最前面，后面所有设计都从它推导：

| 层 | 谁负责 | 能不能改游戏状态 |
| --- | --- | --- |
| 作者规则 | 作者写在包里（`check`、`condition`、`allowedAiActions`） | 否 |
| 玩家证据 | 玩家输入的文字 / 图片 / 音视频 | 否 |
| AI 判断 | 模型返回**结构化候选结果** | 否 |
| 确定性执行 | 引擎 `LocalJudge` + 状态机 | **是，且只有它能改** |

一句话：**AI 只能说「我认为通过」，改状态是引擎的事。**

---

## 1. 已经落地的部分（本轮完成）

### 1.1 规则权威统一（对应待办「问题3」）

问题原文：*Dart 引擎 / webExport / 3DS 三套判定并存，已知 webExport 的
text_answer 与引擎不同。*

已修：

- 新增 `lib/engine/judge.dart`：
  - `LocalJudge.evaluate(check, input)` —— 本地判定的唯一实现
  - `JudgeRules` —— 可调规则常量（大小写、缺省素材数）
  - `JudgeVerdict`（pass / fail / unsupported）+ 可读理由
- 编辑器试玩提交面板改为调用 `LocalJudge`，删掉自己那份规则。
- 导出网页版：
  - 规则常量由 Dart 注入页面（`{"ignoreCase":…,"defaultMedia":…}`），
    改 `JudgeRules` 即改导出行为；
  - `text_answer` 的比较方式、素材数量算法与引擎逐条对齐；
  - **AI 检查点不再静默放行**，改为明确提示「需要 AI，网页版不支持」。
- `CheckAiConfig.aiEnabled` 改为转发 `LocalJudge.requiresAi`，不再各判一遍。
- `PACK_FORMAT.md` §7.0 写明「规则权威」与各端对应关系。
- `test/judge_test.dart`（15 项）：文本归一化、素材数量三档、AI 不伪装通过、
  导出页与引擎同源。

**仍未统一的地方**：玩家端、3DS 的 C 核心仍是各自实现。处理方式不是复制
代码，而是把 `PACK_FORMAT.md` §7 当作契约，各自补一组与本文件同源的用例。

### 1.2 失败语义

已定：AI 检查点在无 AI 能力的端上返回 `unsupported`，**不映射为通过**。
这条对应规划里的「失败语义不能伪装成答对」。

---

## 2. P0 剩余：AI 结果的结构化契约（引擎侧）

### 2.1 现状

`lib/api/ai_verdict.dart` 只认 `decision: yes/no` + `texts/reasons/items/voice`。
这是**够用但不安全**的最小集：它不能表达「证据不足」「需要人工复核」
「只能选作者预留分支」，也没有置信度。

### 2.2 要加的字段

保持向后兼容（缺失字段走默认值），新增：

```jsonc
{
  "decision": "pass | fail | needs_more_evidence | unsupported",
  "confidence": 0.0,
  "matched_points": ["要点原文或序号"],
  "missing_points": ["..."],
  "next_action": "continue | retry | choose_branch | wait_human_review",
  "candidate_branch_ids": ["作者预留的 id"],
  "generated_items": [],
  "generated_branch": null,
  "evidence_refs": ["玩家提交的素材 id"],
  "safety_flags": []
}
```

`yes`/`no` 继续接受，映射为 `pass`/`fail`，保证老包与老提示词不炸。

### 2.3 新增引擎模块 `lib/engine/verdict_guard.dart`

职责：**AI 返回的东西先过这一关，才轮到状态机**。纯 Dart，可单测。

校验项（逐条对应规划的五重鉴权）：

1. `decision` 在枚举内；
2. `candidate_branch_ids` 必须存在于作者声明的允许集合（L1 预留分支）；
3. `generated_items` 的 `kind` 在 `ai_send_items` 清单内、不重复；
4. `confidence` 低于阈值 → 降级为 `needs_more_evidence`，不直接通过；
5. 同一 `submission_id` 不得重复发奖（重放保护）；
6. 跳转目标必须可达（存在且未被作者标为禁入）。

失败一律返回**可读原因**，不抛给 UI 裸异常。

### 2.4 失败分层（引擎枚举）

```dart
enum AiFailure { timeout, rateLimited, authFailed, malformedResponse, unknown }
```

UI 只根据枚举决定「重试 / 换 key / 提示稍后再试」，不解析字符串。

---

## 3. P1：生成游戏包（引擎侧只做两件事）

生成器本身是编辑器/后端的事，引擎不掺和。引擎只需：

1. **同一个 parser**：生成出来的草案必须能被现有 `package_loader` 解析，
   因此草案结构与正式包**完全一致**，不新增第二套解析。
2. **差异与自检**：
   - `PackDoctor.inspect` 已有结构校验，生成后直接跑一遍；
   - 新增 `PackDoctor.diff(old, next)` 输出「新增/删除/修改了哪些 stage/check/item」，
     供作者确认后再保存。

生成内容必须在包里留痕（否则读者分不清是谁写的）：

- `basicInfo.json` 增加 `generationMode`：`authored | ai_assisted | tourism`
- 生成出来的节点带 `provenance`：来源媒体、模型、时间、提示词哈希

> 这一步会动包格式 → 需升 `PACK_FORMAT v3`，见 §6 待拍板。

---

## 4. P2：运行时受限扩展（引擎的核心增量）

### 4.1 session overlay

新增 `lib/engine/session_overlay.dart`：内存对象，**永不回写作者包**。

```
AuthoredPackage (只读)  ← 引擎解析结果
SessionOverlay  (可写)  ← AI 生成的节点/物品/文本，带 TTL
PlayerMemory    (可写)  ← 玩家私人物品、个人日志
ReviewQueue     (待审)  ← 作者包里的生成内容，等作者确认
```

查询顺序：overlay 覆盖层优先，包为底。导出时**不带 overlay**。

### 4.2 分支三级

| 等级 | 作者声明 | AI 能做的 | 引擎校验 |
| --- | --- | --- | --- |
| L1 预留选择 | `allowed_branch_templates` | 从候选中挑一个并填证据摘要 | id 必须在候选内 |
| L2 受限延伸 | 允许延伸 N 轮 + 可用角色/地点/物品 | 生成临时节点 | 深度、token、TTL 不得超限 |
| L3 开放生成 | 声明回接锚点 | 生成新剧情后接回锚点 | 只能接回锚点，接不上进临时结局 |

第一期只做 **L1**：它不需要 AI 生成任何分支，只是让 AI 从作者写好的
选项里选，风险最低。

### 4.3 回合顺序（引擎保证）

1. 本地校验输入格式/大小/类型/权限
2. 组装最小上下文
3. 请求 AI
4. `VerdictGuard` 校验结果
5. 通过才改状态
6. 记录原始结果哈希 + 决定 + 证据引用

第 4 步之前，任何失败都不能让状态前进。

---

## 5. P3 / P4：先留字段，不写逻辑

- **文旅**：`MediaRef` 加 `owner / scope / role / visibility / sourceUrl /
  expiresAt / allowedForPrompt / allowedForGeneration`；`officialSources[]`
  带来源、更新时间、有效期。引擎只负责**读出来并能自检**，不负责判定事实真伪。
- **NPC**：`npcMode: none | human | ai | hybrid`。真人离线要有 fallback，
  这条是运行时行为，引擎只存字段。

这两块在包格式里先占好位，实现留给对应端，避免现在堆空抽象。

---

## 6. 需要你拍板的三件事

1. **导出网页版遇到 AI 检查点**
   现在是「明确提示 + 判不通过」。要不要额外给作者一个导出选项
   「把 AI 题降级为本地答案题（需作者填 `answer`）」？不填就保持不通过。

2. **包格式是否升 v3**
   一旦加 `generationMode` / `provenance` / `allowedAiActions`，就是 v3。
   升版意味着玩家端与 3DS 都要跟一轮。可以分批：先只加 `generationMode`
   与 `provenance`（不升版，作为可选字段），等 P2 真做时再升 v3。

3. **session overlay 是否随包导出**
   建议**不导出**（overlay 是本次游玩的产物，不是作品）。若你希望玩家能
   「把自己的 AI 剧情分享给别人」，那是另一个功能，需要单独设计。

---

## 7. 落地顺序（建议）

1. `VerdictGuard` + 失败分层枚举 + 单测 ← **下一步就该做**
2. `ai_verdict` 契约扩字段（向后兼容）
3. L1 预留分支（作者写候选，AI 只挑）
4. `PackDoctor.diff`
5. session overlay + L2
6. 包格式 v3（视 §6 第 2 条决定）
