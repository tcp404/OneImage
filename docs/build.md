# ImageShift 构建系统

## 分层职责

- `justfile`：本地操作入口，只描述任务与参数。
- `scripts/build-app.sh`：SwiftPM release 编译 → 生成图标 → 组装 `.app` → 注入版本 → 复制 WebP 许可声明 → 签名。
- `scripts/notarize-app.sh`：使用显式凭据提交 Apple 公证并装订。
- `scripts/rebuild-webp.mjs`：按需重建 `Vendor/WebP` 中的静态库。
- `.github/workflows/`：`ci.yml` 做 PR/main 验证；`release-please.yml` 维护版本与发布 PR；`release.yml` 构建并上传发布资产。
- `scripts/Info.plist`：应用包元数据模板，其中的版本号是本地构建默认值，发版时由工作流覆盖。

## 产物

| 路径 | 说明 |
| --- | --- |
| `dist/ImageShift.app` | 本地构建与发布的应用包 |
| `dist/ImageShift-macOS-arm64.zip` | `just package` 生成的发布压缩包 |
| `.build/` | SwiftPM 缓存与图标中间产物 |
| `dist/SHA256SUMS` | 仅发布工作流生成 |

`.build/`、`dist/` 等构建产物不提交；`Vendor/WebP` 中的静态库和许可文件是需要提交的源码依赖。

## 常用命令

| 命令 | 作用 |
| --- | --- |
| `just test` | 运行转换核心、AppModel 与界面渲染测试 |
| `just build` | 编译、打包并本地签名；先正常退出旧实例 |
| `just check` | `just test` + `just build`，提交前与 CI 默认检查 |
| `just dev` | 构建并启动 |
| `just inspect` | 检查架构、Info.plist、链接依赖与签名 |
| `just package` | 生成 `dist/ImageShift-macOS-arm64.zip` |
| `just notarize` | 需要 `CODESIGN_IDENTITY` 与 `NOTARY_PROFILE`，显式确认后提交 Apple |
| `just release` | 确认后备份并更新 `/Applications/ImageShift.app`；是本机安装更新，不是公证分发 |
| `just clean` | 把 `.build/`、`dist/` 移到废纸篓（先正常退出应用） |
| `just rebuild` | `clean` + `build` |
| `just preview` | 打开 `docs/design/design-wireframe.html` |

## 版本注入

- `scripts/build-app.sh` 复制 `scripts/Info.plist` 后，如果设置了 `VERSION` / `BUILD_NUMBER`，会写入 `CFBundleShortVersionString` / `CFBundleVersion` 再签名。
- 发布工作流把 release-please 标签去掉 `v` 前缀后作为 `VERSION`，把 `github.run_number` 作为 `BUILD_NUMBER`。
- 本地构建不设置这两个变量时使用 `scripts/Info.plist` 中的默认值；源码中的版本号不是发布版本的唯一来源。

## 平台与签名

- 当前只构建 Apple Silicon（arm64）版本；`scripts/build-app.sh` 会拒绝非 arm64 主机，原因是 `Vendor/WebP` 内置的静态库为 arm64。
- 默认 ad-hoc 签名，方便没有证书的机器本地开发；签名身份只通过 `CODESIGN_IDENTITY` 显式提供，不自动从钥匙串选择证书。
- 设置 `CODESIGN_IDENTITY` 后使用 Developer ID 与 Hardened Runtime 签名；`just notarize` 还需要 `NOTARY_PROFILE`。
- 普通 `package` 和 `release` 都不等于 Developer ID 签名与 Apple 公证；未公证的发布包首次打开需要按系统提示手动允许。
- 构建会把 `Vendor/WebP/LICENSE` 与 `Vendor/WebP/PATENTS` 复制进应用包资源，更新 WebP 静态库时必须保留这两个文件。

## CI 与发版

- `ci.yml`：PR 与 main 推送在 `macos-15`（Apple Silicon）runner 上安装 `just@1.59.0`，执行 `just check` 与 `just inspect`。
- `release-please.yml`：根据 main 上的 Conventional Commits 生成发布 PR 和 `CHANGELOG.md`；创建 release 后调用 `release.yml`。
- `release.yml`：检出标签 → 执行 `just check` 与 `just package`（注入版本）→ 上传 `dist/ImageShift-macOS-arm64.zip` → 生成 `SHA256SUMS` → 上传到 GitHub Release 草稿。
- 发布版本与 CHANGELOG 由 release-please 维护，不手改。

## 生成物边界

- 应用图标由 `scripts/MakeIcon.swift` 在构建时生成，源码中不保留 `.icns`/`.png`；README 用的 `docs/app-icon.png` 是唯一提交的图标资源。
- 转换测试可能生成临时图片并写入系统临时目录；这些文件不进入仓库。
- 产物命名、图标、版本注入与签名规则只在脚本和 justfile 中维护；CI 不重复声明。
