# AGENTS.md instructions

## 基本约定

- 始终使用简体中文回复。
- 保留用户已有改动。不要执行 `git reset --hard`、`git checkout -- <file>` 等会丢弃改动的命令，除非用户明确要求。
- 不要主动提交或推送，除非用户明确要求。提交必须使用 commit skill 并遵循 Conventional Commits；不要添加 AI 署名（如 `Co-Authored-By`、`Generated with`）。
- 本地操作入口是 `justfile`；提交前至少运行 `just check`（`just test` + `just build`）。

## 开始修改前

- 先阅读 [README.md](README.md)、[docs/architecture.md](docs/architecture.md)、[docs/development.md](docs/development.md)；涉及构建或发版时再读 [docs/build.md](docs/build.md)。
- 用 `git status --short --branch` 确认已有改动和任务边界。
- 涉及界面时先确认 [docs/design/design-wireframe.html](docs/design/design-wireframe.html) 的设计。
- 不要把短期任务过程、聊天记录或临时计划写进长期文档。

## 代码规范

### Swift 与架构边界

- `Sources/ImageShiftCore` 负责格式定义、转换管线、体积与尺寸拟合、输出命名；不依赖 SwiftUI/AppKit。
- `Sources/ImageShift` 负责 AppModel、导入/队列、设置与预设、界面；不直接调用 ImageIO/CWebP 编码图片。
- `Sources/CWebP` 是 WebP C API 的 SwiftPM 包装，静态库来自 `Vendor/WebP`；保持其 `LICENSE`/`PATENTS` 与构建时复制进应用包的逻辑。
- 预览与真实转换必须走同一条 `ConversionEngine` 管线；预览不得写文件。真实转换不修改原图，输出重名用 `_1` 等后缀，绝不覆盖现有文件。
- 体积上限是硬约束：无法在最低尺寸/质量限制内达标时必须明确失败且不留下超限输出；取消时已完成的输出保留，未完成文件要清理。
- 转换全程本地进行，不新增网络能力；不持久化图片内容或队列，只保存设置与预设（`SettingsDocument` schemaVersion 1，位于 `~/Library/Application Support/ImageShift/settings.json`）。
- 动画图片、损坏输入、符号链接或无效输出目录等错误必须有明确提示；设置文件损坏时不得静默覆盖。
- 修改格式能力、体积拟合、元数据/透明策略或 ICO 行为时，同步更新测试与 [docs/architecture.md](docs/architecture.md)。
- 测试在临时目录内构造图片，不读写用户真实文件；新增测试优先验证行为，不要为了测试暴露生产 API。

### 构建与生成物

- 应用入口是 `justfile`，构建、图标、签名与版本注入规则在 `scripts/`；CI 调用 `just`，不要在 workflow 中重复压缩包命名、版本或签名规则。
- 本地构建要求 arm64（`Vendor/WebP` 内置 arm64 静态库）；修改构建脚本时保持这个检查。
- 更新 WebP 静态库使用 `scripts/rebuild-webp.mjs`，并保留许可证与专利声明；不要提交 `.build/`、`dist/` 或本地压缩包。
- 版本号与 `CHANGELOG.md` 由 release-please 维护；不要手改 `CHANGELOG.md` 或把版本号硬编码进发版脚本。

### 原生桌面界面

- 界面使用原生 SwiftUI；设置页、队列页与对比视图共享 `AppModel`，不要在视图里另存一份批量状态或设置。
- 转换前后对比使用实际编码结果，试转换不生成或修改图片文件；调整预览行为时保持这个约束。
- 界面改动先对齐 `docs/design/design-wireframe.html`，再改 Swift 实现；不要重新引入 WebView 或分散的布局样式。

## 文档规则

- 面向用户的说明放 `README.md`；面向维护者的构建、开发和架构约定放 `docs/`。
- 修改配置、目录职责、生成物、构建入口或发版流程时，同步更新对应文档。
- 不要把短期任务过程、聊天记录或临时计划写进长期文档。

## 提交与协作流程

- 任何提交都必须使用 commit skill，并使用 Conventional Commits。
- 提交前确认 staged 文件只包含本次任务相关改动；不要提交 `dist/`、`.build/`、本地配置或临时文件。
- 创建 PR 时使用 `.github/PULL_REQUEST_TEMPLATE.md`，保留 Summary、Impact、Test Plan 和 Checklist。
- 默认使用 squash merge，除非维护者明确要求其他方式。
- 每次推送前确认当前分支、远端和用户意图；不要在用户只要求本地提交时推送。

## 发版

- release-please 根据 main 上的 Conventional Commits 生成版本 PR 和 `CHANGELOG.md`；发版配置在 `release-please-config.json`，不要手改版本记录。
- 版本标签（`vX.Y.Z`）触发 release workflow：测试、构建、打包并上传 ZIP 与 `SHA256SUMS` 到 GitHub Release 草稿。发布前确认草稿内容与资产。
- `just release` 只做本机安装更新，不是 Apple 公证分发；`just notarize` 需要显式提供 `CODESIGN_IDENTITY` 与 `NOTARY_PROFILE`。
