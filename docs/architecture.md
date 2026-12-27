# ImageShift 架构规范

## 设计目标

- 转换全程本地完成，不联网、不上传；原图只作为输入，不被修改。
- 体积上限是硬约束；无法达标时明确失败，不保存超限文件。
- 输出可验证：预览与真实转换共用同一编码管线，预览不写文件。
- 设置与图片分离；不持久化队列或图片内容。

## 目录职责

| 路径 | 职责 |
| --- | --- |
| `Sources/ImageShiftCore/Models.swift` | 输出格式、转换设置、导出位置、图片信息、结果与错误 |
| `Sources/ImageShiftCore/ConversionEngine.swift` | 检查、解码、缩放、编码、体积拟合与输出写入 |
| `Sources/ImageShift` | AppModel、导入与队列、设置/预设、SwiftUI 界面、对比视图、批量统计 |
| `Sources/CWebP` | WebP C API 的 SwiftPM 目标与 module map |
| `Vendor/WebP` | `libwebp`/`libsharpyuv` 静态库及许可文件 |
| `Tests/` | 转换核心、AppModel 与设计快照测试 |
| `scripts/` | 构建、图标、签名、公证与 WebP 重建脚本 |

## 依赖方向

- `ImageShift` → `ImageShiftCore` → `CWebP` → `Vendor/WebP` 静态库。
- `ImageShiftCore` 只依赖 Foundation、CoreGraphics、ImageIO、CWebP 等转换能力，不依赖 SwiftUI/AppKit。
- 界面不直接编解码图片；预览、对比与实际转换都通过 `ConversionEngine`。

## 转换管线

- **检查**：`inspect` 读取格式、尺寸、帧数与缩略图；输入限制为 256 MiB 与 8000 万像素。
- **校验与准备**：`prepare`/`convert` 校验格式可用性、体积上限、最低质量、最长边/最低长边、元数据与透明策略；动画图片会被拒绝。
- **体积拟合**：先尝试有损编码质量搜索；仍超限时在允许范围内缩小最长边，再继续搜索。每个候选都通过实际编码验证，不依赖体积预测；在最低尺寸/质量限制内无法达标时以 `tooLarge` 失败，不产生文件。
- **编码**：系统格式经 ImageIO，WebP 经内置 CWebP；PNG 无损、TIFF 使用 LZW、ICO 放入 256 像素以内的方形透明画布；元数据只对支持的格式保留。
- **输出**：导出位置由 `ConversionSettings.destination` 决定（`Converted`、原图旁或自选文件夹）；使用 `O_EXCL` 创建文件，重名追加 `_1` 等后缀，绝不覆盖已有文件；失败或取消时清理未完成的文件。

## 状态与持久化

- `AppModel` 维护导入项、队列状态、批量进度/统计、设置与预设；转换在后台任务中执行，支持取消与失败项重试。
- 设置由 `SettingsStore` 保存到 `~/Library/Application Support/ImageShift/settings.json`，格式为 `SettingsDocument`（schemaVersion 1），包含设置与预设，不包含图片内容和队列。
- 读取时拒绝符号链接和超过 2 MiB 的文件；保存使用原子写入并把权限设为 `0600`；写入失败通过 `persistenceError` 暴露。
- 目录导入使用文件夹范围与书签式访问，一次最多导入 10,000 张；不扫描整块磁盘。

## 并发与取消

- 解码、预转换与编码是同步的纯函数，调用方通过 detached task 在后台执行，并在阶段边界检查任务取消。
- 取消后已完成的输出保留；未完成的文件删除；失败项可重试，重试只处理失败项且不重复计数。
- 预览/对比使用相同设置和编码路径，但不写入图片文件。

## 界面

- 原生 SwiftUI；`ContentView` 组织队列页与设置页，`QueuePane` 负责拖放/导入/转换操作，`SettingsPane` 负责格式、体积、尺寸、质量、元数据与导出位置，`ComparisonView` 显示真实编码结果。
- `DesignSystem`/`DesignGlyphs` 提供共享视觉；交互设计稿在 `docs/design/design-wireframe.html`。
- 格式能力在启动后由 `ConversionEngine.probeFormats()` 探测，界面据此禁用不可用格式。

## 测试

- `ConversionEngineTests`：格式往返与能力探测、体积/分辨率/质量限制、失败不写文件、原图与既有输出保护、元数据与方向、WebP 透明/无损、动画拒绝、取消、并发命名、试转换不写文件。
- `AppModelTests`：设置持久化与预设、队列保护、导入错误/取消、损坏设置、失败重试与统计、目录导入范围、原生渲染。
- `DesignSnapshotTests`：渲染主要界面到 `/tmp/imageshift-design-*.png` 供人工对照设计稿。

## 架构回归检查

- 不要新增网络能力，不要把图片内容或队列写入设置文件。
- 不要在界面层直接编解码图片；不要绕开 `ConversionEngine` 的校验和体积拟合。
- 不要修改原图或覆盖已有输出；失败/取消不能留下超限或半成品文件。
- 更新 WebP 依赖必须保留 `Vendor/WebP/LICENSE` 与 `PATENTS`，并维持构建时的复制逻辑。
- 修改格式能力、体积算法、元数据策略或 ICO 行为时，同步测试和本文件。
