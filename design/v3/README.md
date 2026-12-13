# 学术骇客 · V3「研究工作台」设计资料

V3 方案的唯一设计依据。开发实现必须与这里的可交互原型和基线截图一致；原型没有的界面不做，新的缺口先补原型、经确认后再开发（规则见 `TODO-V3.md` 第 1 节）。

> 接手开发前先读 [HANDOFF-V3.md](HANDOFF-V3.md)：当前进度、代码地图、自测方法，以及「UI / UE 不能偏离、必须逐屏对比基线」的验收流程。

## 目录

| 路径 | 内容 |
|---|---|
| `TODO-V3.md` | 落地计划：需求原话、防偏离规则、设计规范、逐屏界面清单、数据与 AI 任务、缺口补法、决策、里程碑、测试 |
| `site/` | 可交互原型站（部署到 GitHub Pages 的就是这个目录）：`index.html` 为 V3 介绍页（中英双语），`spec.html` 为设计规格，`v3-atlas.html` 为原型，`app/` 为 App 截图 |
| `site/baseline/m0/` | M0 设计基线：119 张 1:1 原尺寸截图（无损 WebP） |
| `baseline/m0-SHA256SUMS.txt` | M0 原型源码的 SHA-256 |
| `baseline/v1-frozen/` | 初版冻结原型（源码 + SHA-256 + 16 张截图），只用于追溯 |
| `tests/e2e-v3.cjs` | 原型交互自测（50 条） |
| `tests/baseline-v3.cjs` | 重新生成基线截图 |
| `tests/imgdiff.py` | 两组截图逐像素对比（实现阶段做 UI 回归） |
| `tests/compare-baseline.py` | 把 `V3BaselineUITests` 的截图与同名基线并排导出，供逐张核对 |

## 本机查看原型

```bash
cd design/v3/site && python3 -m http.server 8806 --bind 127.0.0.1
# 打开 http://127.0.0.1:8806/
```

## 自测

```bash
cd design/v3/tests && npm install            # 安装 playwright-core
npx playwright-core install chromium         # 首次需要下载浏览器
node e2e-v3.cjs http://127.0.0.1:8806/v3-atlas.html          # 期望：50/50 通过
node baseline-v3.cjs http://127.0.0.1:8806/v3-atlas.html /tmp/new-shots
python3 imgdiff.py ../site/baseline/m0 /tmp/new-shots         # 期望：全部 0.00%
```

## 部署（GitHub Pages）

原型站发布在 `gh-pages` 分支（内容等于 `design/v3/site/`，更新：`git subtree split --prefix design/v3/site -b gh-pages` 后推送）。仓库管理员在 Settings → Pages 中选择 Source = Deploy from a branch、Branch = `gh-pages` / `(root)` 后即可访问：`https://songliao.github.io/Fintech-Library/`。
注意：GitHub Pages 站点是公开可访问的（私有仓库开启 Pages 需要付费套餐）。站点里只有介绍页、设计原型、规格和示例数据截图，不含代码与用户数据。
