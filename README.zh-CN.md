# Copilot Chat Doctor

[English](README.md) | **简体中文**

[![tests](https://github.com/dongshunyao/vscode-copilot-chat-doctor/actions/workflows/test.yml/badge.svg)](https://github.com/dongshunyao/vscode-copilot-chat-doctor/actions/workflows/test.yml)

> **适用范围**：仅针对 **Visual Studio Code 中的 GitHub Copilot Chat**（稳定版 / Insiders / VSCodium）。不适用于 Microsoft Copilot（Windows / Edge / M365），也不适用于 Visual Studio、JetBrains IDE、Xcode 或 Copilot CLI 中的 GitHub Copilot——它们的会话存储方式各不相同。

一个单文件 PowerShell 脚本，用于修复 VS Code GitHub Copilot 中**在历史对话列表里能看到、点击却毫无反应打不开**的聊天会话。自 v1.1.0 起，还能修复**能打开但再也保存不上**的会话（弹框"序列化聊天会话以进行存储时出错 … error diffing at .inputState.mode"）——这是本工具 v1.1.0 之前写出的头部留下的后遗症，详见常见问题。

- 同时支持 Windows PowerShell 5.1 **和** PowerShell 7+（Windows、macOS、Linux）
- 自动扫描 VS Code 稳定版、Insiders 和 VSCodium
- 安全至上：支持预览（dry-run）、自动 `.bak` 备份、一条命令撤销
- 双语输出（English / 简体中文），根据系统语言自动选择
- 无依赖、无需安装——就一个脚本

```powershell
# 1. 仅预览，不做任何改动
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1 -DryRun

# 2. 修复（每个被修改的文件旁都会先写一份 .bak 备份）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1

# 3. 重启 VS Code，或执行命令面板中的 "Developer: Reload Window"，完成。
```

> 在 PowerShell 7+ 中把 `powershell` 换成 `pwsh` 即可，两者都能用。

---

## 问题是什么

偶尔会有 Copilot 聊天会话变成这样：它还好好地列在 **Chat: Show History**（显示历史）里，但点击它**毫无反应**——没有报错、没有聊天窗口，就是一个"死"条目，对话看起来像丢了。

其实没丢，聊天内容还在磁盘上。从 VS Code 1.109（2026 年 1 月）起，每个聊天会话都以"追加日志"形式持久化为一个文件（[microsoft/vscode#286644](https://github.com/microsoft/vscode/pull/286644)）：

```
%APPDATA%\Code\User\workspaceStorage\<工作区哈希>\chatSessions\<会话ID>.jsonl
%APPDATA%\Code\User\globalStorage\emptyWindowChatSessions\<会话ID>.jsonl
```

这个文件的**第一行**必须是一条 `{"kind":0,...}` 记录，保存会话的初始状态；后面每一行都是在它之上的增量修改。由于 VS Code 的一个 bug（[microsoft/vscode#308730](https://github.com/microsoft/vscode/issues/308730)、[vscode-copilot-release#14160](https://github.com/microsoft/vscode-copilot-release/issues/14160)），一些会话文件丢掉了这第一行——而 VS Code 解析会话文件失败时，只往内部日志里记一笔就默默放弃（[`chatSessionStore.ts`](https://github.com/microsoft/vscode/blob/1034bf7d3f02faedb7dc0c083fcb43079b3c71e7/src/vs/workbench/contrib/chat/common/model/chatSessionStore.ts) 会吞掉错误并返回 `undefined`）。这就是点击没反应的原因。

微软已在 VS Code 1.117（[microsoft/vscode#309292](https://github.com/microsoft/vscode/pull/309292)，2026 年 4 月）修复了产生损坏的*一个根源*：此前一次失败的磁盘写入会让内存中的日志误以为初始记录已经写盘，于是后续所有追加都写进了一个没有头部的文件。但 **VS Code 从不回头修复已经损坏的文件**——它们会一直打不开；相关的持久化问题直到 2026 年 6 月还在陆续修补（[#319183](https://github.com/microsoft/vscode/pull/319183)、[#322806](https://github.com/microsoft/vscode/pull/322806)），而且在当前版本上仍能复现新的损坏（见下）。本工具就是为这些文件而生的。

### 上游现状——最后核实于 2026-07-23

- 跟踪此问题的官方 issue [microsoft/vscode#308730](https://github.com/microsoft/vscode/issues/308730) **仍处于 open 状态**：已有指派人，但没有里程碑，也没有关联的修复 PR。
- 从 VS Code **1.128.1 到 1.130.0** 的各版本都没有包含任何聊天会话存储相关的修复；磁盘格式未变，会话数据格式版本仍为 `3`。
- **在 VS Code 1.129.1 上这个损坏依然会发生。** 依本人经验，最容易触发的场景是：关闭对话窗口后不作停留、立刻退出 VS Code——会话日志还没来得及写完。
- 保存路径自身也有一个缺陷：[`chatSessionOperationLog.ts`](https://github.com/microsoft/vscode/blob/1.130.0/src/vs/workbench/contrib/chat/common/model/chatSessionOperationLog.ts) 中 `inputState.mode` 的比较器——`(a, b) => a.id === b.id`——不做空值保护就解引用（1.129.1、1.130.0 与 `main` 分支逐字节一致），因此头部缺少 `inputState.mode` 的会话**能打开、却再也保存不上**。本工具 ≤ 1.0.0 合成的头部恰好就是这个形态；v1.1.0 补上了该字段并会重建旧头部（见常见问题）。
- 目前**仍然没有其他公开工具**会修复损坏会话文件的内容（已再次核查 GitHub 与全网）；除本工具外，修复方法依旧只以手工步骤的形式存在于上面两个 issue 的讨论里。

## 脚本做什么

1. **定位** VS Code 稳定版 / Insiders / VSCodium 的所有会话存储目录：各工作区会话、空窗口会话、跨窗口转移的会话。
2. **扫描**每个 `*.jsonl` 会话文件，识别三种缺陷变体：
   - 首行不是 `kind:0` 初始化记录（最常见——会话打不开），或
   - 文件开头混入了 UTF-8 BOM，导致 VS Code 的 JSON 解析器直接拒绝（打不开），或
   - 首行头部合法但缺少 `inputState.mode`——正是本工具 v1.1.0 之前合成的形态。会话**能打开**，但每次保存都失败（`error diffing at .inputState.mode`；每个窗口弹一次"序列化聊天会话以进行存储时出错"对话框，之后静默失败），修复后新增的消息在窗口关闭时丢失。
3. **修复**每个被标记的文件——先写入 `<文件>.jsonl.bak` 备份，然后：
   - 补上一条合成的最小 `kind:0` 记录，其中带有正确的会话 ID（数据格式版本 3——VS Code 自该存储出现以来写入的唯一版本，见下文）；
   - 去掉 BOM 重写文件；和/或
   - 用当前模板重建缺 mode 的头部，保留会话 ID（取自文件名）与原 `creationDate`——但**仅当**旧头部与本工具旧版模板逐字符一致时才动手；其他缺 mode 的头部只跳过并报告，绝不重写。
   文件中已有的聊天内容以原始字节流复制到新头部之后，逐字节保留；新头部中的消息列表是**空的**，后续各行重放之后还原的正是你原来的对话。
4. 对每个**修复候选**先校验后替换：被标记文件的每一行都逐行流式通过 JSON 解析校验（VS Code 反正读不了的文件绝不会被盲目"修复"），修复副本先写入临时文件生成并复核，再替换原文件——文件系统支持时为原子替换。原文件永远不会被原地改写。

被标记的文件中，损坏超出"缺首行"范围的——`kind:0` 记录不是合法的首行头部、存在不是合法 JSON 的行、或存在 VS Code 的 JavaScript 读取器不认识的记录（`kind` 按大小写敏感匹配、必须是已知类型 0–3 的数字，并带有该类型必需的对象型 `v` 或数组型 `k`）——会被**跳过并报告**，绝不瞎猜。健康会话使用了本工具不认识的数据格式版本的存储位置同理：报告并保持原样，而不是"修复"成工具无法担保的格式。

注意逐行检查只作用于修复候选。首行、BOM 状态与 `inputState.mode` 本就正常的文件直接按健康报告、不做全文扫描——因此"健康"的含义是"没有本工具修复的几类缺陷"，而不是"保证能打开"。

## 使用方法

**运行要求**：Windows PowerShell 5.1（Windows 10/11 自带）或 [PowerShell 7+](https://github.com/PowerShell/PowerShell)。不需要任何模块。

下载 [`Repair-CopilotChatSession.ps1`](Repair-CopilotChatSession.ps1)（或克隆本仓库），关闭 VS Code，然后：

```powershell
# 预览
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1 -DryRun

# 修复
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1
```

完成后重启 VS Code，或在命令面板执行 **Developer: Reload Window**。

### 参数

| 参数                       | 说明                                                                                                                                            |
|--------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------|
| `-DryRun`                | 只报告将要修复什么，不改动任何文件。                                                                                                                            |
| `-Language auto\|en\|zh` | 输出语言（`zh` = 简体中文）。默认 `auto`（跟随系统语言设置）。                                                                                                        |
| `-NoBackup`              | 不写 `.bak` 备份。不推荐。                                                                                                                             |
| `-RestoreBackups`        | 撤销：把所有 `*.jsonl.bak` 备份复制回对应的会话文件（覆盖前先对当前文件做快照）。                                                                                              |
| `-Force`                 | 即使检测到 VS Code 正在运行也执行修复/还原。默认检测到 VS Code 进程时拒绝修改文件。                                                                                           |
| `-Path <目录>[,<目录>]`      | 只扫描指定目录，不做自动探测。每一项可以是 `chatSessions` 这类会话目录，也可以是 VS Code 的 `User` 数据目录。适用于便携版、自定义 `--user-data-dir`，或确认远程主机上确实存在会话文件的场景（会话通常存储在本地客户端——见常见问题）。 |

**退出码**：`0` = 成功（包括"没有需要修复的"）；`1` = 至少有一步修复/还原/扫描失败，或因 VS Code 正在运行而拒绝执行；`2` = 没有失败，但有文件被跳过，需要人工检查。`-DryRun` 预览仅发现待修复项时同样返回 `0`。

### 安全设计

- **想先看清楚再动手**：用 `-DryRun` 预览一切。
- **拒绝与 VS Code 赛跑**：检测到 VS Code 进程时，修复和还原会在动手之前直接停止（可用 `-Force` 覆盖）——否则 VS Code 的并发写入可能丢失。预览（`-DryRun`）始终放行。
- **默认备份**：修改任何文件之前，先复制为 `<名称>.jsonl.bak`。已存在的 `.bak` 永不覆盖，因此保留的永远是最早的状态。复制失败的备份会被删除而不是留下半成品；`.bak` 路径被目录等非文件占据时，修复会失败而不是信任它。
- **可撤销**：`-RestoreBackups` 一条命令把所有备份还原，覆盖前会先把当前文件快照为 `*.pre-restore-<时间戳>.bak`，修复后新增的消息绝不会被悄悄毁掉。备份就是普通文件，手动改名也能恢复单个文件。
- **先校验、后替换**：修复内容先写入原文件旁的临时文件并校验，通过后才替换——文件系统支持时为原子替换，否则采用受保护的移动。替换内容就绪之前原文件不会被碰，中途崩溃或写入失败都不会留下写了一半的会话文件。
- 脚本只碰会话目录里的 `*.jsonl` 文件，绝不删除你的会话文件或备份——它唯一会移除的是自己的临时文件和复制失败的半成品。无法读取的存储位置和无法解析的 `-Path` 条目都会按"扫描失败"报告、在汇总中标出并使本次运行以失败退出，绝不冒充"0 个会话"。
- **输出隐私**：输出中包含存储路径、工作区名称，以及每个已修复会话的简短标题/首条消息片段以便辨认——粘贴到公开 issue 之前请注意脱敏。

## 怎么确认我遇到的是这个问题？

- 会话在历史列表里能看到，点击却没有任何反应。
- **帮助 → 切换开发人员工具 → Console**（或窗口日志）里出现以下之一：
  - `Log file is missing an initial entry`（VS Code ≥ 1.117）
  - `Cannot read properties of undefined (reading 'requests')` / `(reading 'inputState')`（更早版本）
  - `Malformed session data in <路径>`
- 或者（此前修复过的会话）弹出对话框：**"序列化聊天会话以进行存储时出错。如果窗口关闭，会话将丢失。"** 附带 `TypeError: error diffing at .inputState.mode: Cannot read properties of undefined (reading 'id')`——这就是第三种缺陷。对话框每个窗口只弹一次，之后每次保存都在静默失败。
- 或者直接用 `-DryRun` 跑一遍本脚本——它会按存储位置逐一报告损坏的会话文件，并且不改动任何东西。

## 症状不一样？相关工具索引

不同症状对应不同的原因——以及不同的（很棒的）工具。这张表是我当初排查时最希望有人给我的：

| 症状                     | 可能原因                                                | 工具                                                                                                                |
|------------------------|-----------------------------------------------------|-------------------------------------------------------------------------------------------------------------------|
| 历史里**能看到**会话，**点击没反应** | 会话文件丢失 `kind:0` 首行，或开头混入 BOM                        | **[vscode-copilot-chat-doctor](https://github.com/dongshunyao/vscode-copilot-chat-doctor)**（本项目）                  |
| 会话能打开，但弹**"序列化聊天会话以进行存储时出错"**且新消息关窗即丢 | 头部缺少 `inputState.mode`（如经本工具 ≤ 1.0.0 修复过） | **[vscode-copilot-chat-doctor](https://github.com/dongshunyao/vscode-copilot-chat-doctor)**（本项目，≥ 1.1.0）        |
| 历史列表**空了** / 更新后会话不见了  | `state.vscdb` 里的 `chat.ChatSessionStore.index` 索引损坏 | [jeziellopes/vscdb-fix](https://github.com/jeziellopes/vscdb-fix)                                                 |
| **重命名/移动项目文件夹**后历史消失   | 工作区哈希变了，会话遗留在旧哈希目录里                                 | [5a9awneh/Browse-CopilotChats](https://github.com/5a9awneh/Browse-CopilotChats)                                   |
| 会话能打开但**卡在"回复中"**      | `state.vscdb` 里残留的 `lastResponseState`              | [djdefi/vscode-copilot-session-recovery](https://github.com/djdefi/vscode-copilot-session-recovery)               |
| 想把聊天**导出/迁移**到别的机器     | 不是 bug                                              | [jjkavalam/vscode-github-copilot-chat-recovery](https://github.com/jjkavalam/vscode-github-copilot-chat-recovery) |

据我所知，目前没有其他公开工具会修复损坏会话 `.jsonl` 的*内容*——这个修复方法此前只以手工操作步骤的形式埋在上面两个 GitHub issue 里。这正是本项目存在的原因。

## 工作原理（五分钟版）

VS Code 用一种*对象变更日志*（[`objectMutationLog.ts`](https://github.com/microsoft/vscode/blob/1034bf7d3f02faedb7dc0c083fcb43079b3c71e7/src/vs/workbench/contrib/chat/common/model/objectMutationLog.ts)）持久化聊天会话——每行一条 JSON 记录：

| `kind` | 含义                      | 示例                                                                 |
|--------|-------------------------|--------------------------------------------------------------------|
| `0`    | 完整的初始对象状态——**只允许作为第一行** | `{"kind":0,"v":{"version":3,"sessionId":"...","requests":[],...}}` |
| `1`    | 按键路径设置属性                | `{"kind":1,"k":["customTitle"],"v":"我的对话"}`                        |
| `2`    | 向键路径处的数组追加（或裁剪后追加）      | `{"kind":2,"k":["requests"],"v":[{...}]}`                          |
| `3`    | 删除键                     | `{"kind":3,"k":["inputState","attachments"]}`                      |

打开会话时，VS Code 先读第一行拿到基础状态，再把后面每一行依次重放上去。没有第一行 → 没有可重放的基底 → 加载抛异常，会话存储层把异常吞掉，历史条目就成了"死"的。

因此修复也是最小化的：把合法的第一行还给这份日志。合成记录里包含正确的 `sessionId`（取自文件名）、`creationDate`（取自文件创建时间）、格式 `version` 3、空的 `requests` 列表和一个默认 `inputState`（无附件，mode 为 `agent`——VS Code 自己的默认值）——因为你真正的消息都还躺在下面的 `kind:1`/`kind:2` 行里，重放时会原样重建。不无中生有，也不丢任何东西。

如果你在审计这个脚本，有三个设计点值得说明：

- 头部记录是**合成的，绝不从别的会话复制**。照抄某个健康会话的首行（一个很诱人的捷径）可能将那个会话的消息和标题泄漏进被修复的会话——因为 `kind:2` 记录是在基础状态之上*追加*的。
- 仅支持数据格式版本 `3`——VS Code 自该存储出现以来写入的唯一版本（见 [`chatModel.ts`](https://github.com/microsoft/vscode/blob/1034bf7d3f02faedb7dc0c083fcb43079b3c71e7/src/vs/workbench/contrib/chat/common/model/chatModel.ts)）。如果你的健康会话出现了其他版本号，脚本会报告并拒绝修复该位置，而不是合成一个它无法担保的头部。
- 合成头部**必须带上 `inputState.mode`**。每次保存时，VS Code 都会用从磁盘加载的状态与内存状态做 diff，而 `mode` 的比较器——[`chatSessionOperationLog.ts`](https://github.com/microsoft/vscode/blob/1.130.0/src/vs/workbench/contrib/chat/common/model/chatSessionOperationLog.ts) 中的 `(a, b) => a.id === b.id`——不做空值保护就读取 `.id`，是该 schema 里唯一不做保护的比较器。因此缺 `mode` 的头部能正常打开，却让**每次保存都抛异常**。本工具 ≤ 1.0.0 写出的头部缺这个字段；≥ 1.1.0 会写入它并重建旧头部——仅当旧头部与旧版模板逐字符一致时才动手，绝不重写非本工具生成的头部。

## 常见问题

**安全吗？**
脚本只修改聊天会话的 `.jsonl` 文件，动手前先备份，修复副本校验通过后才替换到位，还能自我撤销（`-RestoreBackups`）。最坏的情况是修复后的会话打开是空对话（例如原文件本来就是空的）——备份里仍保存着原始字节。

**需要先关掉 VS Code 吗？**
需要——而且脚本会强制执行：检测到 VS Code 进程时，修复和还原会拒绝运行（`-DryRun` 预览始终放行）。VS Code 可能并发写入同一批会话文件，双方的改动会互相覆盖。如果你清楚自己在做什么（例如扫描的是 VS Code 不会碰的 `-Path` 拷贝），可用 `-Force` 强制继续。注意：macOS 上 VS Code 的进程名不同，进程检测属于尽力而为——请自行确认已退出。

**修复之后还是打不开？**
那你的文件多半是别的坏法——对照上面[《症状不一样？》](#症状不一样相关工具索引)那张表，也看看脚本输出里的 `[已跳过]` 条目。欢迎带上（脱敏后的）`.jsonl` 首行内容来提 issue。

**修复过的会话弹出"序列化聊天会话以进行存储时出错 … error diffing at .inputState.mode"？**
这个会话是本工具 ≤ 1.0.0 修复的，那时合成的头部缺少 `inputState.mode`——VS Code 的保存路径会在它上面崩溃。对话框每个窗口只弹一次，之后每次保存都在静默失败，修复后新增的消息会在窗口关闭时丢失。请更新到 ≥ 1.1.0 再跑一遍脚本：它会原地重建该头部（保留会话 ID 与原 `creationDate`，头部之下的内容逐字节不动），会话就能重新保存了。

**以后的 VS Code 版本还需要这个工具吗？**
目前来看需要。一个损坏机制已在 VS Code 1.117 修复，此后到 2026 年 6 月仍在陆续修补持久化相关 bug——但在 1.129.1 上依然能复现新的损坏（典型场景：关闭对话后立刻退出 VS Code）。而且无论何时损坏的文件都会永远坏着，VS Code 不会回头修复——这正是本工具的职责。跟踪此问题的官方 issue（[#308730](https://github.com/microsoft/vscode/issues/308730)）最后一次核实（2026-07-20）时仍处于 open 状态。

**有办法降低触发这个 bug 的概率吗？**
经验之谈：关闭对话之后稍等片刻再退出 VS Code，给会话日志留出写完的时间。这与微软修复过的根因（写入被打断）相吻合——但只是习惯性规避，并无保证，所以还是留着本脚本吧。

**为什么用 PowerShell 写？**
这个 bug 主要影响 Windows 用户，而 Windows 自带 PowerShell 5.1——零依赖直接运行。同一个脚本借助 PowerShell 7 也能在 macOS/Linux 上使用。注意：经典的 Remote-SSH/WSL 场景下，聊天会话通常存储在**本地**客户端而不是远程主机上——只有确认远程 `~/.vscode-server` 里确实有会话文件时才需要去那边扫描。

**为什么我自己写的修复脚本在 PowerShell 7 上会报错？**
如果你的脚本用了 `System.Web.Script.Serialization.JavaScriptSerializer`：这个类属于 .NET Framework 的 `System.Web.Extensions` 程序集，而 PowerShell 7 基于 .NET（Core）运行时，根本没有这个程序集。本脚本改用两边都有的 `ConvertFrom-Json`。

## 开发

```powershell
# 在两个引擎下分别运行测试
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Tests.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Tests.ps1
```

测试套件在系统临时目录构造一次性会话样本，对修复、幂等性、备份、还原、双语输出和退出码逐一断言，绝不接触真实的 VS Code 数据。

**贡献者请注意**：`.ps1` 文件必须保存为 **UTF-8 with BOM**——Windows PowerShell 5.1 会把无 BOM 的 UTF-8 当作 ANSI 读取，简体中文字符串会乱码。

## 许可证

[Apache-2.0](LICENSE)

*本项目与 Microsoft、GitHub 及 VS Code 团队无关。“Visual Studio Code”与“GitHub Copilot”为其各自所有者的商标。*

*使用 Claude Fable 5 驱动。通过 ChatGPT 5.6 Sol 审核。*
