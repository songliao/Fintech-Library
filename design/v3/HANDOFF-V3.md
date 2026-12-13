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

## 1. 当前状态（2026-12-13 更新）

| 里程碑 | 状态 |
|---|---|
| M0 设计补齐 · M1 底座 · M2 整理 · M3 阅读沉淀 · M4 跨文献 AI | ✅ |
| M5 打磨上线（含合并前对 M0–M4 的审计与修复） | ✅ |

- 版本 1.9.0，代码在 `main`。M5 的改动清单、审计修复、与基线保留的差异，见 `TODO-V3.md` §14 的最后三行。
- 发布 TestFlight：仓库所有者打 `v1.9.0` 标签触发（见根目录 `RELEASE.md`）。推送 `main` 不会触发发布。
- GitHub Pages：`gh-pages` 分支已推送，仓库管理员需在 Settings → Pages 选择 `gh-pages` / `(root)`。

### 还没做、需要真机或真实 Key 的验收
- T-Q6：真机验证（iOS 17 的玻璃回退、iPhone 小屏）。开发时只有 iOS 26 模拟器。
- T-Q7：用真实 API Key 跑问书库，核对每条引用的页码。自动化测试用的是固定回复。
- 本机向量检索：模拟器加载不了系统嵌入模型，只验证了全文检索。
- iCloud 两台设备同步：合并、占位符、镜像逻辑有单元测试，没有在两台真机上跑过。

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
- 旧界面文件（`LibraryView`、`BrowseView`、`LibraryHomeView`、`SearchResultsView`、`CardView`）已在 M5 删除。

### 2.4 测试
| Target / 文件 | 覆盖 |
|---|---|
| `UnitTests/`（单元测试 target，M1 新建） | 迁移、合并、简称、索引、混合召回、布局、引用匹配、页码映射、回答解析、导出、删除撤销 |
| `Tests/V3ShellUITests.swift` | 骨架、侧栏、导入、设置、搜索、空态、深色、iPhone 标签与书库 |
| `Tests/V3TriageUITests.swift` | 地图、检查器、Dock 筛选、待整理（接受 / 稍后 / 移回 / 换主题）、iPhone 卡堆左右滑、简化地图 |
| `Tests/V3ReaderUITests.swift` | 读写分屏长按、拖放、新建 / 编辑 / 删除卡片、三种模式；iPhone 轻点收集与高亮模式 |
| `Tests/V3CrossDocUITests.swift` | 矩阵、添加维度、单元格编辑、导出、问书库流式与引用、历史、范围、无依据、失败态；iPhone 比较与引用表单 |
| `Tests/AtlasSeed.swift` + `Fixtures/atlas-seed/` | 与原型相同的 8 篇示例数据，UI 测试公用 |
| `Tests/V3BaselineUITests.swift` | 按基线同名逐屏截图（T-Q2 / T-Q3），用 `design/v3/tests/compare-baseline.py` 并排核对 |
| `Tests/V3QualityUITests.swift` | 最大动态字体、系统辅助功能审计、英文界面无中文、300 篇文献性能 |
| `Tests/V3ExistingFeaturesUITests.swift` | 用学术骇客打开、链接导入、详情与删除撤销、关于 |
| `UnitTests/AuditTests.swift` | 合并前审计修复的回归用例 |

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
- 测试固定用简体中文界面（scheme 的 Test 语言设置），英文界面由 `testEnglishInterfaceHasNoChinese` 单独覆盖。
- 按钮内嵌套很多文字时，XCUI 可能把它识别成按钮而不是文本，断言要用 `descendants(matching: .any)` 按 label 匹配。
- 带系统长按菜单的列表行要用点击手势，不能用 Button，否则长按会同时触发点击（书库行已这样处理）。
- 模拟器沙盒无法加载系统嵌入模型（日志里有 `e5bundlecache Permission denied`）。向量只在真机可用，模拟器上检索自动只用全文索引。
- 测试运行器偶发启动即崩溃（`Early unexpected exit`），属于模拟器问题，重跑即可。

---

## 4. 待确认事项（交付时必须提醒用户）

| 编号 | 内容 |
|---|---|
| **G-35** | 文献详情入口：暂为长按书库行 / 地图文献节点出现「文献详情」，原型没有 |
| **G-36** | 「AI 用量」按原型只有 5 类，不含「重排与翻译」；这部分已记录但不显示 |
| **G-37** | 设置里 API Key、模型的下一层页面，原型没有画 |
| G-31 | 英文文案已全部翻译，待确认 |
| Pages | 需要仓库管理员在 Settings → Pages 开启一次 |

实现上的约定：
- 界面文案的 key 是英文，中文在 `Sources/Localizable.xcstrings`；新增文案两种语言都要写，中文逐字照原型。
- AI 归纳、解读、回答的语言跟随界面语言；逐段翻译的目标语言固定为中文。
- 字号用 `Font.v3(...)`，会随系统文字大小缩放；默认档等于原型数值。
- 控件视觉尺寸按原型，点击区用 `.v3TapArea(...)` 外扩。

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
