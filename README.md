<p align="center"><img src="docs/app-icon.png" width="80" height="80" alt="ImageShift 图标"></p>

# ImageShift

**在 Mac 上批量转换图片格式，原图不动。**

ImageShift 是 OneImage 项目中的 macOS 原生图片格式转换工具。把一批图片拖进窗口，选好输出格式、体积上限和导出位置，剩下的交给它；转换全程在本机完成，不上传图片。

[下载 ImageShift](https://github.com/tcp404/OneImage/releases/latest) · [功能](#功能) · [使用](#使用) · [从源码运行](#从源码运行)

[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](LICENSE)

## 功能

- **批量转换**：一次最多导入 10,000 张图片，支持文件、文件夹与子目录；可取消，已完成的输出会保留。
- **多种格式**：PNG、JPG、WebP、TIFF、BMP、HEIC、AVIF、GIF（静态）与 ICO；具体可选格式取决于当前 macOS 的 ImageIO 支持，WebP 编解码内置于应用。
- **体积上限**：设置每张图片的最大体积（KB/MB）；必要时自动缩小尺寸，仍不达标则明确失败，不输出超限文件。
- **尺寸与质量**：可限制最长边、设置最低可接受长边与有损编码的最低质量；WebP 支持有损/无损两种编码。
- **保留选项**：可选择保留或移除拍摄信息（EXIF/GPS）、保留透明或填充白色；界面会提示各格式的能力限制。
- **导出位置**：默认保存到原图目录下的 `Converted`，也可放在原图旁或自选文件夹；不修改原图，重名输出自动编号。
- **预设与对比**：保存并应用转换预设；转换前后对比使用实际编码结果，试转换不会写入文件。
- **本机设置**：只保存偏好与预设，不保存图片内容。

## 使用

1. 从[发布页](https://github.com/tcp404/OneImage/releases/latest)下载 `ImageShift-macOS-arm64.zip` 并解压。
2. 将 `ImageShift.app` 移到「应用程序」。
3. 启动后点击「添加图片」或「添加文件夹…」，也可以把图片或文件夹拖进窗口。
4. 展开「转换设置」，选择输出格式、体积上限、尺寸与导出位置，然后点击「开始转换」。
5. 完成后可以在 Finder 中显示结果；失败项可以单独重试。

> 当前发布包使用 ad-hoc 签名，未经过 Apple 公证。首次打开如被系统拦截，请在 Finder 中右键选择「打开」，或按系统提示前往「隐私与安全性」允许。需要 macOS 13 或更高版本，以及 Apple Silicon Mac。

## 从源码运行

需要 macOS 13+、Xcode 命令行工具（Swift 5.9+）和 [just](https://github.com/casey/just)。

```bash
just test     # 运行转换核心、原生状态与界面渲染测试
just check    # 运行测试并构建
just build    # 编译并打包 dist/ImageShift.app
just dev      # 构建并启动
```

完整命令见 `just --list`。构建与发版细节在 [docs/build.md](docs/build.md)，开发约定在 [docs/development.md](docs/development.md)，架构说明在 [docs/architecture.md](docs/architecture.md)。交互设计稿保留在 [docs/design/design-wireframe.html](docs/design/design-wireframe.html)。

## 许可证

本项目以 [MITNC-1.1](LICENSE) 发布：[MIT + No Capture License](https://github.com/the-shop/mitnc)。它保留 MIT 式的使用、修改、分发与商用权利，但将协议定义的 Excluded Party 排除在外；这是 source-available 许可，不是 OSI 开源许可。

内置的 WebP 编解码静态库来自 Google WebP 项目，遵循其 BSD 许可；许可证与专利声明见 [Vendor/WebP/LICENSE](Vendor/WebP/LICENSE) 与 [Vendor/WebP/PATENTS](Vendor/WebP/PATENTS)，构建时会一并复制进应用包。
