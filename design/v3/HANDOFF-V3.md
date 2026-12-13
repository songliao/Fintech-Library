# 学术骇客 V3 开发交接（2026-12-13）

> 给接手的开发者 / agent。**先读完第 0 节再动代码。**
> 配套文档：`design/v3/TODO-V3.md`（任务、规格、缺口、决策、变更记录）、`design/v3/README.md`（原型站与自测）。

---

## 0. 铁律：UI 和 UE 不能偏离，必须逐屏严格对比

老板选定的是 V3 原型。之前每一轮的要求都是「千万不要偏离 UI 和 UE」。这一条压过所有其他考虑，包括「我觉得这样更好」。

### 0.1 唯一依据
| 依据 | 位置 | 用途 |
|---|---|---|
| 可交互原型 | `design/v3/site/v3-atlas.html`（含 `shared.css`、`shared.js`） | 看布局、文案、交互、各种状态。顶部可切换「屏 / 设备 / 状态」 |
| 基线截图 119 张 | `design/v3/site/baseline/m0/*.webp`（1:1 原尺寸、无损） | 像素级对照：iPad 横屏 1376×1032、iPad 竖屏 1032×1376、iPhone 402×874 |
| 规格与「不该出现」清单 | `TODO-V3.md` §3（尺寸、色值）、§4（逐屏）、§9（缺口 G-01…G-35） | 每屏验收必须同时核对「该出现」和「不该出现」 |
| 原型源码哈希 | `design/v3/baseline/m0-SHA256SUMS.txt` | 原型被改动时要能发现 |

### 0.2 不允许做的事
1. 加原型里没有的按钮、菜单、提示、引导、页面、文案。
2. 改位置、层级、顺序、图标含义、主色（强调色只能是 `#5E5CE6` / 深色 `#7D7AFF`，**不能出现金色**）。
3. 改中文文案：一字不差照抄原型，包括标点和空格（例如「Fama 等 1993」的空格）。
4. 用「原型演示内容」上线（§4.9：示例数据、「再演示一次」、示例原文说明、外壳说明文字）。
5. 只在原型里没有定义的地方自由发挥。

### 0.3 遇到原型没定义的情况
按顺序走，**不要先写代码**：
1. 追加到 `TODO-V3.md` §9，编号接 G-35 往后。写清现状、建议方案和对应基线文件名。
2. 先在 `v3-atlas.html` 补原型，重出截图。
3. 经用户确认（老板验收由用户转达）后写入基线，并在 §14 变更记录里写明原因和确认人。
4. 然后才开发。

如果为了不阻塞而先做了暂行方案，必须在 §9 标「待确认」，并在交付说明里单独列出。G-35 就是这样的例子，见第 4 节。

### 0.4 每个界面任务的验收流程（必须做，不能只靠「看着差不多」）
1. 写或更新 UI 测试，在**同尺寸模拟器**上截图。iPad Pro 13″（M5）横屏和竖屏、iPhone 17 Pro，浅色和深色。
2. 导出截图，与 `baseline/m0` 中同名基线**并排对比**。
   - 位置、尺寸允许 ±2pt。
   - 颜色以 §3.2 色值为准。
   - 文案逐字一致。
3. 逐条核对该屏的「不该出现」清单（§4.x 末尾）。
4. 有差异，要么改代码，要么走 0.3 的流程。不能默默接受差异。
5. 交付说明里附上对比结论：哪些一致、哪些有差异、为什么。

截图对比的做法见第 6 节。

---

## 1. 当前状态

| 里程碑 | 状态 | 提交 |
|---|---|---|
| M0 设计补齐（原型、基线、TODO） | ✅ | `e86a029` |
| M1 底座：数据层、本机索引、设计系统、新骨架 | ✅ | `0fc4d6a` |
| M2 整理：待整理、知识地图、检查器、引用关系 | ✅ | `b92491f` |
| M3 阅读沉淀：读写分屏、知识卡、AI 解读、向量 | ✅ | `40ffd21` |
| M4 跨文献 AI：矩阵、比较、问书库 RAG | ✅ | `2a62536` |
| **M5 打磨上线** | **未开始** | — |

### 分支
- `feat/v3-m1`：全部 V3 代码（M0–M4），已推送。名字沿用 M1，内容包含到 M4。
- `design/v3-m0`：只有 M0 设计文件，已推送（历史已清理过，见第 7 节）。
- `gh-pages`：原型站，等于 `design/v3/site/`，已推送。**Pages 尚未开启**，需仓库管理员在 Settings → Pages 选择 `gh-pages` / `(root)`。
- `main`：仍是 v1.8.0（`7e17b9a`），是 `feat/v3-m1` 的祖先，可以快进合并。
- **还没有合并到 `main`**：用户的安排是 M5 做完、自测通过之后再合并，并发布 GitHub Page。

### 测试现状（M4 结束时的全量回归）
- iPad：44 项通过，6 项跳过（iPhone 专属用例和需要嵌入模型的那一项）。
- iPhone：38 项通过，12 项跳过（iPad 专属用例）。
- Debug 和 Release 都能编过。

---

## 2. 代码地图（`ipad-app/`）

工程使用文件夹同步：在 `Sources/`、`Tests/`、`UnitTests/` 里新增文件会自动编进对应 target，不需要改 `project.pbxproj`。

### 2.1 数据与服务 `Sources/Knowledge/`
| 文件 | 内容 | TODO 编号 |
|---|---|---|
| `KnowledgeModels.swift` | Topic、Triage、KnowledgeCard、Relation、MatrixSheet/Cell、AskSession；`Abbrev`（G-34 作者简称） | T-D1…T-D7 |
| `KnowledgeMigration.swift` | 旧库升级到 schemaVersion 2，主题实体化，确定性主题 id | T-D1、T-D9 |
| `KnowledgeFiles.swift` | `knowledge/*.json` 外层结构、墓碑、按 updatedAt 合并、冲突副本、iCloud 冲突版本 | T-D8 |
| `KnowledgeStore.swift` | 主题、卡片、关系、矩阵、会话的增删改与防抖保存；删除文献的连带处理与撤销 | T-D3、G-33 |
| `SearchIndex.swift` | 本机 SQLite FTS5（trigram）索引、增量重建、混合召回（全文 + 向量，RRF 融合） | T-D5 |
| `Embedder.swift` | 系统 `NLContextualEmbedding` 向量（拉丁文 / 中文两个模型） | D-2、T-A10 |
| `AtlasLayout.swift` | 地图力导向布局、超过 12 篇折叠、缓存 | G-12 |
| `CitationMatcher.swift` | 参考文献本机匹配（DOI / 标题 / 第一作者 + 年份） | T-A2 |
| `CardCapture.swift` | 段落 → 页码、收集摘录卡、卡片 AI 解读 | T-A3 |
| `CrossDocAI.swift` | 流式对话、矩阵抽取 / 综述 / 一句话比较、问书库检索 + 生成 + 追问、导出 | T-A4…T-A8 |

### 2.2 界面 `Sources/V3/`
| 文件 | 内容 |
|---|---|
| `V3Theme.swift` | 色板、玻璃（含「降低透明度」回退）、点阵画布、AI 徽标、引用 chip、按钮、chip、空态卡（T-U0） |
| `DocThumb.swift` | PDF 首页缩略图（两级缓存）与无 PDF 时的简化封面 |
| `ShellRouter.swift` | 全局导航状态：iPad 分区、iPhone 标签、各弹出层、读写页、问书库范围与会话 |
| `AppShell.swift` | 根视图；按 size class 选择 iPad / iPhone 布局（G-02）；挂载现有详情、PDF 阅读器、AI 重排、导入、设置；导入菜单（G-06） |
| `PadShell.swift` | iPad 悬浮侧栏、竖屏收起（G-01）、搜索面板、各分区内容、空态（G-32）、地图屏 |
| `PadPanels.swift` | 检查器位置的面板、待整理面板（T-U4）、地图检查器（T-U3） |
| `AtlasMapView.swift` | 地图画布、连线、节点、缩放平移、Dock（T-U2、G-11） |
| `TriageSupport.swift` | 建议、接受、稍后、换主题菜单（G-08）、AI 状态行（G-30） |
| `PhoneShell.swift` | iPhone 玻璃标签栏 + FAB、书库页（G-03） |
| `PhoneTriage.swift` | iPhone 卡堆（T-U5）、简化地图（G-04） |
| `ReaderCaptureBridge.swift` | 注入到现有 AI 重排网页的段落脚本：编号、把手、拖拽、长按、轻点、标记 |
| `ReaderPane.swift` | 读写页文献状态、左栏三种模式、PDF 选区菜单（G-15） |
| `ReaderScreens.swift` | iPad 读写分屏（T-U6）、iPhone 读写页（T-U7） |
| `KnowledgeCards.swift` | 三类知识卡、右栏主题笔记、卡片编辑表单（G-14、G-16） |
| `MatrixViews.swift` | iPad 文献矩阵（T-U8）、iPhone 比较（T-U9）、添加维度 / 导出 / 单元格菜单 |
| `AskViews.swift` | iPad 问书库（T-U10）、iPhone 问书库（T-U11）、范围、历史、引用表单 |
| `V3Search.swift` | 搜索结果三组（G-07） |
| `FakeAI.swift` | **仅 DEBUG**：`FLIB_AI_FAKE=1` 时返回固定回复，用来跑 UI 测试；`=fail` 时模拟失败 |

### 2.3 对现有代码的改动（尽量小）
- `Models.swift`：Doc 新增 `topicIds`、`tldr`、`triage`、`methods`；`LibraryData.schemaVersion`。
- `Store.swift`：迁移与备份、主题字段同步、待整理相关方法、知识层与索引挂载、删除连带处理、Toast 撤销后自动收起。
- `AIService.swift`：编目提示词追加一句话、归档建议、方法标签（T-A1）；待整理的文献不再被自动归档；失败按文献记录。
- `WebRenderer.swift`：`ReaderWebView` 新增可选参数 `capture`。不传时行为不变。
- `Theme.swift`：`Ink.gold` 一组改为 V3 靛紫（避免旧界面残留金色）。
- `FintechLibraryApp.swift`：根视图换成 `AppShell`。
- 旧界面文件（`LibraryView`、`BrowseView`、`LibraryHomeView`、`SearchResultsView`）**仍在工程里但不再使用**，M5 的 T-U13 负责清理。

### 2.4 测试
| Target / 文件 | 覆盖 |
|---|---|
| `UnitTests/`（单元测试 target，M1 新建） | 迁移、合并、简称、索引、混合召回、布局、引用匹配、页码映射、回答解析、导出、删除撤销 |
| `Tests/V3ShellUITests.swift` | 骨架、侧栏、导入、设置、搜索、空态、深色、iPhone 标签与书库 |
| `Tests/V3TriageUITests.swift` | 地图、检查器、Dock 筛选、待整理（接受 / 稍后 / 移回 / 换主题）、iPhone 卡堆左右滑、简化地图 |
| `Tests/V3ReaderUITests.swift` | 读写分屏长按、拖放、新建 / 编辑 / 删除卡片、三种模式；iPhone 轻点收集与高亮模式 |
| `Tests/V3CrossDocUITests.swift` | 矩阵、添加维度、单元格编辑、导出、问书库流式与引用、历史、范围、无依据、失败态；iPhone 比较与引用表单 |
| `Tests/FintechLibraryUITests.swift` | **旧界面的旧测试，已经不适用**。依赖仓库里没有的种子文件；M5 清理旧界面时一起删除或改写 |

---

## 3. 运行与自测

### 3.1 构建
```bash
cd ipad-app
xcodebuild -project FintechLibrary.xcodeproj -scheme FintechLibrary -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath <DerivedData 目录> \
  CODE_SIGNING_ALLOWED=NO -jobs 4 build
```
- Xcode 26.x，部署目标 iOS 17（决策 D-1：iOS 26 用原生 Liquid Glass，iOS 17–25 回退为材质）。
- 本机内存 16G：模拟器一次只开一台，构建和测试串行跑。

### 3.2 种子数据
- 文献永远不打包进仓库。DEBUG 构建通过环境变量 `FLIB_SEED_DIR` 指向一个本机目录，目录里放 `seed.json` 和 `pdfs/`，可选 `cache/`。启动参数 `-resetStore` 会清空资料库后按种子重建。
- UI 测试通过 `TEST_RUNNER_FLIB_SEED_DIR=<目录>` 传入种子；没有种子时相关用例会跳过。
- 待整理、读写的 UI 测试会自己复制种子并改写：标成待整理、写入重排缓存夹具。

### 3.3 跑测试
```bash
TEST_RUNNER_FLIB_SEED_DIR=<种子目录> xcodebuild test -project FintechLibrary.xcodeproj -scheme FintechLibrary \
  -destination 'platform=iOS Simulator,name=<iPad Pro 13" 或 iPhone 17 Pro 模拟器>' \
  -derivedDataPath <DerivedData 目录> \
  -only-testing:FintechLibraryUnitTests \
  -only-testing:FintechLibraryUITests/V3ShellUITests -only-testing:FintechLibraryUITests/V3TriageUITests \
  -only-testing:FintechLibraryUITests/V3ReaderUITests -only-testing:FintechLibraryUITests/V3CrossDocUITests \
  -resultBundlePath <结果.xcresult> CODE_SIGNING_ALLOWED=NO -jobs 4
```
- iPad 和 iPhone 各跑一遍。设备不对的用例会自动跳过。
- UI 测试不联网（`FLIB_UI_TEST=1`）。AI 流程用 `FLIB_AI_FAKE=1` 驱动；`FLIB_AI_FAKE=fail` 用来测失败态。
- 结果汇总：`xcrun xcresulttool get test-results summary --path <结果.xcresult>`

### 3.4 已知的测试坑
- 截图是设备原始方向。iPad 横屏截图要旋转 90° 才能和基线对比。
- 同屏同时有多条 Toast 时，测试里点「撤销」可能点错条。删除撤销已改由单元测试 `DeleteUndoTests` 覆盖。
- 按钮内嵌套很多文字时，XCUI 可能把它识别成按钮而不是文本，断言要用 `descendants(matching: .any)` 按 label 匹配。
- 带系统长按菜单的列表行要用点击手势，不能用 Button，否则长按会同时触发点击（书库行已这样处理）。
- 模拟器沙盒无法加载系统嵌入模型（日志里有 `e5bundlecache Permission denied`）。向量只在真机可用，模拟器上检索自动只用全文索引。
- 测试运行器偶发启动即崩溃（`Early unexpected exit`），属于模拟器问题，重跑即可。

---

## 4. 待确认事项（交付时必须提醒用户）

| 编号 | 内容 | 现状 |
|---|---|---|
| **G-35** | 文献详情入口：原型里点文献一律进入读写页，现有「文献详情」（编目信息、AI 文献管理员、标记已读、删除）失去入口 | **暂行**：iPhone 书库行、iPad 与 iPhone 地图文献节点长按出现系统菜单「文献详情」。**原型没有这一项，需先补原型、经用户 / 老板确认** |
| Pages | GitHub Pages 未开启 | 需要仓库管理员（老板账号）在 Settings → Pages 选择 `gh-pages` |
| 合并 main | 用户安排在 M5 完成后 | 见第 5 节 |

已记录在 `TODO-V3.md` §14、且与原型存在细微差别的实现说明（交付时请复述给用户）：
- 原文模式的「收进知识卡」：系统编辑菜单不能给文字上色，改用 tint 色图标。原文高亮只在本次打开期间显示，不写回 PDF 文件。
- 选中文字的「翻译」用系统翻译面板，需要 iOS 17.4 以上。
- 输入栏麦克风：聚焦输入框，使用键盘自带的听写。
- 引用关系解析在本机匹配，没有调用 AI。
- 「存为知识卡」存为概念卡（「问题：回答」）；「生成对比矩阵」由 AI 从问答中取一个维度名。

---

## 5. 剩余工作：M5 打磨上线 → 合并 main → GitHub Page

### 5.1 M5 任务（详见 `TODO-V3.md` §7、§8、§13）
| ID | 任务 | 要点 / 现状 |
|---|---|---|
| T-X1 | 深色模式 | 16 张浅 / 深基线逐张对照。颜色已用系统语义色和 V3 动态色，但还没有逐屏比过深色 |
| T-X2 | 降低透明度 | `V3Glass` 已有实色回退。需要逐屏检查，并核对对比度 ≥ 4.5:1 |
| T-X3 | 动态字体 | 当前多处用固定字号（照原型尺寸）。要改成随动态字体缩放，并保证最大档不截断关键文字、地图标签只显示一行省略 |
| T-X4 | VoiceOver | 地图节点、卡堆自定义动作、编号引用已部分处理；要整体走查，引用 chip 朗读改为「引用 {i}，{简称} 第 {p} 页」 |
| T-X5 | 减少动态效果 | 卡堆飞出、新卡入场、矩阵新列已处理；其余动画要走查 |
| T-X6 | 点击区 ≥ 44pt | 地图小节点已扩大点击区；其余元素要走查（例如引用 chip、表格单元格） |
| T-X7 | 性能 | 300 篇文献、1000 张卡：地图拖动 60fps、首屏 < 1s。需要造一份大数据种子来测 |
| T-X8 | 离线 | 原型「离线」状态：iPad 顶部 / iPhone 底部 98pt 的玻璃提示条「离线 · 已缓存的内容可以正常查看，AI 功能暂不可用」，问书库输入栏改为离线文案。**尚未实现**（需要网络监测） |
| T-I18N | 本地化 | 新建 `Localizable.xcstrings`，key 用英文，简体中文**逐字等于原型文案**；英文翻译另行确认（G-31）。当前代码里的中文多数直接写在 `Text("…")` 里（`LocalizedStringKey`），抽取时注意带插值的字符串 |
| T-A9 | AI 用量 | 设置里「AI 用量 · 本月（千 tokens）」按 5 类能力的条形图 + 合计（G-29，基线 `ix-atlas-ipad-settings`）。需要在各 AI 调用处记录 token 用量。设置页的分组也要按 G-05 对齐原型 |
| T-U13 | 清理旧界面 | 删除 `LibraryView`、`BrowseView`、`LibraryHomeView`、`SearchResultsView` 及旧 Tab 逻辑；删除或改写 `FintechLibraryUITests.swift`；确认没有入口还在引用 |
| T-Q | 截图对比全部通过 | 119 张基线逐张对照（第 6 节）。只有用真实数据替换示例数据造成的差异可以接受，并要在说明里逐条列出 |

### 5.2 合并到 main（M5 全部自测通过后，且用户确认）
1. 在 `feat/v3-m1` 上把 M5 提交推送，iPad 和 iPhone 全量回归通过。
2. `git fetch` 后确认 `origin/main` 仍是 `feat/v3-m1` 的祖先，然后快进合并：`git checkout main && git merge --ff-only feat/v3-m1 && git push origin main`。如果 main 期间有新提交，先变基或合并、重跑全量测试，并告知用户。
3. 版本号：`MARKETING_VERSION` 目前仍是 1.8.0，V3 应升到 1.9.0（原型设置页显示「版本 1.9.0」）。
4. 决策 D-5：TestFlight 发独立的 V3 测试版给老板验收。签名、上传需要老板的开发者账号，交给用户决定。

### 5.3 GitHub Page
- 现在的 `gh-pages` 是 M0 的原型规格站（`design/v3/site/` 用 `git subtree split --prefix design/v3/site` 生成），内容只有设计原型和基线截图。
- 用户要「写一个 GitHub Page」：建议在现有原型站首页（`design/v3/site/index.html`）上增加 V3 版本介绍和功能说明，放上真机或模拟器截图与原型的对照，再重新 `subtree split` 推送到 `gh-pages`。**页面风格和文案先给用户看过再发布**，因为它是公开页面。
- 仓库和 Pages 都是**公开**的：页面里不能放任何安全问题细节、密钥、个人数据或本机路径。
- Pages 需要管理员在仓库设置里开启一次（见第 4 节）。

---

## 6. 截图对比方法（每个界面任务都要做）

1. UI 测试里在关键状态调用 `XCTAttachment(screenshot:)`，设置 `lifetime = .keepAlways`，命名尽量和基线文件对应。例如：基线 `atlas-ipad-light.webp` 对应测试截图 `atlas-ipad-light`。
2. 导出：`xcrun xcresulttool export attachments --path <结果.xcresult> --output-path <目录>`。目录里的 `manifest.json` 给出附件名和文件名的对应关系。
3. iPad 横屏截图旋转 90°，缩放到 1x（1376×1032），和 `design/v3/site/baseline/m0/` 里的同名基线左右并排，或做差值图。
4. 逐项核对：
   - 位置和尺寸（±2pt）；
   - 颜色（§3.2）；
   - 文案（逐字）；
   - 玻璃只出现在 §3.3 列出的元素上；
   - 「不该出现」清单。
5. 示例数据与真实数据不同（文献、计数、页码）造成的差异可以接受，其余差异都要处理。

基线文件命名：`{屏}-{设备}-{浅/深}`（30 张）、`state-{状态}-{屏}-{设备}`（50 张）、`ix-{屏}-{设备}-{交互}`（39 张）。设备代号：`ipad` 为横屏、`ipadp` 为竖屏、`iphone`。

---

## 7. 安全与协作约束

- **仓库是公开的**。安全问题细节只放在单独提交给老板的审计报告里，不进仓库、不进 Pages。M0 时 TODO §12 里的一处安全描述已从提交历史中改写清除，不要再写回去。
- 不提交密钥、Token、个人数据；文献 PDF 不进仓库（`.gitignore` 已排除）。
- 不直接改 `main`，功能都在分支上做。合并 `main`、开启 Pages、TestFlight 都要用户确认。
- 和用户沟通用中文；代码标识符、提交信息、AI 提示词用英文；代码注释可以写中文。
