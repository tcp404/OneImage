# ImageShift 开发规范

## 基本约定

- 使用 Swift 5.9、macOS 13+；应用是原生 SwiftUI 桌面应用。
- 本地操作统一通过 `justfile`；构建、图标、签名与版本注入规则集中在 `scripts/`，不要在 CI 或文档里另写一套。
- 面向维护者的文档使用简体中文；`README.md` 面向用户。

## 代码组织

- `Sources/ImageShiftCore`：格式定义与转换管线（`Models.swift`、`ConversionEngine.swift`）。
- `Sources/ImageShift`：AppModel、队列与导入、设置与预设、SwiftUI 界面、对比视图。
- `Sources/CWebP`：WebP C API 的 SwiftPM 包装与 module map。
- `Vendor/WebP`：WebP 静态库、`LICENSE` 与 `PATENTS`。
- `Tests/ImageShiftCoreTests`、`Tests/ImageShiftAppTests`：转换核心、AppModel 与渲染快照测试。
- `scripts/`：`build-app.sh`、`notarize-app.sh`、`Info.plist`、`MakeIcon.swift`、`rebuild-webp.mjs`。
- `docs/`：构建、开发、架构文档与交互设计稿。

## 行为与架构约定

- 转换只在 `ConversionEngine` 中进行；界面不直接调用 ImageIO/CWebP 编码图片。
- 原图只读；输出重名使用 `_1`、`_2` 等后缀，不覆盖已有文件；失败或取消时清理未完成的输出，已完成的输出保留。
- 体积上限是硬约束：在最低尺寸、最低质量与允许缩小的策略内仍无法达标时，必须明确失败，不生成超限文件。
- 预览和对比走与实际转换相同的编码管线，但不得写入图片文件。
- 音频/动画处理不在当前范围；动画图片会被拒绝并提示。
- 转换全程本地进行，不新增网络能力；不持久化图片内容或队列，只保存 `SettingsDocument`（schemaVersion 1）中的设置与预设。
- 设置文件位于 `~/Library/Application Support/ImageShift/settings.json`；遇到损坏、过大或符号链接时不得静默覆盖。
- 格式能力以 `OutputFormat.isAvailable` 和运行时探测为准；WebP 编解码内置，其他格式取决于系统 ImageIO。
- 修改转换、体积拟合、元数据/透明策略、ICO 或格式能力时，同步测试与 `docs/architecture.md`。

## 构建与验证

- 提交前运行 `just check`（`just test` + `just build`）。
- 涉及界面时运行 `just dev` 手动检查；涉及发版时验证 `just package`、`just inspect`。
- 构建脚本要求 arm64 主机；Intel 主机不能完成当前构建。
- 更新 WebP 静态库时按 `scripts/rebuild-webp.mjs` 的流程操作，并确认构建仍复制许可文件。
- 设计稿在 `docs/design/design-wireframe.html`；改界面前先对齐设计。

## 测试规范

- `ConversionEngineTests` 覆盖格式往返、体积上限、分辨率与最低质量限制、原图/已有输出保护、元数据与方向、WebP 透明与无损、动画拒绝、取消、并发输出命名与试转换不写文件。
- `AppModelTests` 覆盖设置持久化、预设、队列保护、导入错误与取消、损坏设置、失败重试、批量统计、目录导入范围与原生渲染。
- `DesignSnapshotTests` 使用 `NSHostingView` 渲染界面并把 PNG 写到 `/tmp/imageshift-design-*.png` 供人工检查；不要把这些文件提交进仓库。
- 测试在临时目录内构造图片，不读写用户的真实图片；不要为了测试暴露生产 API。

## PR 规范

- 标题使用 Conventional Commits；使用 `.github/PULL_REQUEST_TEMPLATE.md`。
- 不提交 `.build/`、`dist/`、本地压缩包或临时文件。
- 不手改 release-please 维护的 `CHANGELOG.md`。
- 不添加 AI 署名（如 `Co-Authored-By`、`Generated with`）。
- 默认使用 squash merge，除非维护者明确要求其他方式。

## 发版规范

- 合入 main 的 Conventional Commits 由 release-please 汇总为版本 PR；合并后创建 `vX.Y.Z` 标签和 GitHub Release 草稿。
- release workflow 在标签上运行 `just check` 与 `just package`，注入 `VERSION`/`BUILD_NUMBER`，并上传 ZIP 与 `SHA256SUMS`。
- 发布前确认草稿内容、版本号和资产；不手改 `CHANGELOG.md`。
- `just release` 只是本机安装更新，不是 Apple 公证分发；`just notarize` 需要显式提供证书与公证凭据。
