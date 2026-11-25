# iOS 自动发布指南（TestFlight）

推 tag 即发布：`git tag v1.0.0 && git push origin v1.0.0`，GitHub Actions 会自动
构建 → 签名 → 上传 TestFlight。配置一次，之后无需本机参与。

## 一次性配置

### 1. 创建 App Store Connect API 密钥

1. 登录 [App Store Connect](https://appstoreconnect.apple.com) → 用户和访问 → 集成
   （页面顶部「App Store Connect API」标签页）。
2. 生成 API 密钥：名字随意（如 `fintech-library-ci`），访问权限选 **Admin**。
3. 下载 `.p8` 密钥文件（只能下载一次），记下页面上的 **Key ID**，以及
   「密钥上方」显示的 **Issuer ID**。

### 2. 查询签名团队 ID

```bash
security find-identity -v -p codesigning | grep -o '([A-Z0-9]\{10\})'
```

### 3. 配置仓库 Secrets

GitHub 仓库 → Settings → Secrets and variables → Actions → New repository secret：

| Secret 名称 | 值 |
|---|---|
| `APPSTORE_P8` | p8 文件内容（base64）：`base64 -i AuthKey_XXX.p8 \| pbcopy` |
| `APPSTORE_KEY_ID` | API 密钥的 Key ID（10 位） |
| `APPSTORE_ISSUER_ID` | Issuer ID（UUID） |
| `APPSTORE_TEAM_ID` | 上一步查到的团队 ID（10 位） |

### 4. 在 App Store Connect 创建 App 记录

1. 如尚未注册 Bundle ID：证书、标识符与描述文件 → 标识符 → 添加
   `com.liaosong.fintechlibrary`。
2. 我的 App → 新建 App → 名称 / 语言，Bundle ID 选
   `com.liaosong.fintechlibrary`，SKU 任意（如 `fintechlibrary`）。

> 首次上传前必须完成这一步，否则 altool 会报
> "No suitable application records were found"。

> **密钥复用**：ASC API 密钥是账户级的，同一份 `.p8` / Key ID / Issuer ID /
> 团队 ID（369YZ6L79Z）可直接配到其他仓库（如 Snowball-Pilot 的 iOS 发布
> workflow，那边 secrets 名为 `ASC_P8` / `ASC_KEY_ID` / `ASC_ISSUER_ID` /
> `ASC_TEAM_ID`），发布任意 App。若密钥泄露需在 ASC 停用，两个仓库会同时失效，
> 届时换新密钥重配即可。

## 日常发布

```bash
# 版本号取 tag（v 去掉），构建号自动用时间戳
git tag v1.0.0 && git push origin v1.0.0
```

也可以在 GitHub 仓库 Actions 页面手动运行「发布 iOS（TestFlight）」：
可填版本号（留空用工程里的 `MARKETING_VERSION`），并可关闭上传只拿 ipa。

## 流水线行为

1. **Archive**：Release 配置，注入 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`
   / `DEVELOPMENT_TEAM`，用 API 密钥做 `-allowProvisioningUpdates` 云端签名
   （无需管理证书与描述文件，Xcode 自动创建云签名 Profile）。
2. **Export ipa**：`ipad-app/ExportOptions.plist`（method =
   `app-store-connect`）。
3. **上传 TestFlight**：`xcrun altool --upload-app`，密钥自动从
   `~/private_keys/AuthKey_<KEY_ID>.p8` 读取。
4. **产物备份**：签名好的 `.ipa` 存为 workflow artifact（保留 30 天）。

> **SDK 时限**：runner 用 `macos-26`（Xcode 26.5 / iOS 26.5 SDK，满足 ASC
> 现行要求）。2027 年 4 月起 ASC 要求 iOS 27 SDK（Xcode 27+），届时把
> workflow 的 `runs-on` 换成 `macos-27` 或用 setup-xcode 选 Xcode 27。

上传成功后，TestFlight 处理约需 5–30 分钟，处理完即可在
TestFlight App 中安装（内测人员需先在 ASC 添加）。

## 常见问题

- **签名失败 / Provisioning 失败**：确认 `APPSTORE_TEAM_ID` 是拥有该 App 的
  团队；确认 API 密钥角色为 Admin（或至少具备「开发者」+ 账户持有者已开通云签名）。
- **构建号冲突**：TestFlight 要求构建号单调递增，流水线用时间戳天然递增；
  手动本地上传过相同构建号时需换号。
- **首次运行想只验证构建不上传**：手动触发并取消勾选「构建后上传 TestFlight」。

## 文献合规

**任何构建产物不包含用户文献**（原 PDF、重排缓存、页图、元数据）。仓库仅含
`Seed/katex`（MIT 开源字体）；本机开发/测试用 `FLIB_SEED_DIR` 环境变量从
`ipad-app/Seed` 磁盘目录注入文献（仅 DEBUG 生效）。因此 CI 构建的 TestFlight
包全新安装为空库，属预期行为。
