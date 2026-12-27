# ImageShift — SwiftUI 原生图片格式转换
# 与 OnTime 共享同一套命令面：build / test / check / start / stop / restart / dev / clean / rebuild / package / notarize / release / inspect / preview
set shell := ["/bin/zsh", "-euo", "pipefail", "-c"]

ROOT := justfile_directory()
APP_NAME := "ImageShift"
APP_BUNDLE := ROOT + "/dist/" + APP_NAME + ".app"
ARCHIVE := ROOT + "/dist/" + APP_NAME + "-macOS-arm64.zip"
INSTALLED_APP := "/Applications/" + APP_NAME + ".app"
BUNDLE_ID := "xyz.boii.oneimage"

# 默认列出可用命令
default:
    @just --justfile "{{ justfile() }}" --list

# 编译并打包本地签名 .app；先正常退出旧实例，避免替换运行中的程序
build: stop
    zsh "{{ ROOT }}/scripts/build-app.sh"

# 测试转换核心、原生状态与界面渲染
test:
    swift test --disable-sandbox --package-path "{{ ROOT }}"

# 运行测试并构建应用（CI 与提交前使用）
check: test build

# 启动已构建的应用（首次使用先 just build）
start:
    @test -d "{{ APP_BUNDLE }}" || { print -u2 "应用尚未构建，请先运行 just build。"; exit 1; }
    open "{{ APP_BUNDLE }}"

# 正常退出并等待取消清理；处理中的退出确认由应用显示，不强杀进程
stop:
    @xcrun swift -e 'import AppKit; import Foundation; let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "{{ BUNDLE_ID }}"); for app in apps { guard app.terminate() else { fputs("无法请求正常退出 ImageShift。\n", stderr); exit(1) } }; let deadline = Date().addingTimeInterval(30); while apps.contains(where: { !$0.isTerminated }) { if Date() >= deadline { fputs("应用尚未退出：可能正在处理或等待确认；已中止后续操作，不会强杀进程。\n", stderr); exit(1) }; _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1)) }; print(apps.isEmpty ? "ImageShift 未运行。" : "ImageShift 已正常退出。")'

# 正常退出后重新启动
restart: stop start

# 仅清理项目 .build 和 dist 到废纸篓；保留源码、Vendor、设计稿和 .workbuddy-ai
clean: stop
    #!/bin/zsh
    set -euo pipefail
    command -v trash >/dev/null || { print -u2 "找不到废纸篓工具，未清理任何文件。"; exit 1; }
    for target in "{{ ROOT }}/.build" "{{ ROOT }}/dist"; do
        [[ ! -L "$target" ]] || { print -u2 "拒绝清理符号链接：$target"; exit 1; }
        if [[ -e "$target" ]]; then
            [[ -d "$target" ]] || { print -u2 "构建路径不是目录：$target"; exit 1; }
            trash "$target"
            [[ ! -e "$target" ]] || { print -u2 "清理失败：$target"; exit 1; }
        fi
    done
    print "构建缓存和打包产物已移至废纸篓，源码及项目记录未动。"

# 清理后重新编译
rebuild: clean build

# 编辑后构建并启动（SwiftPM 增量编译，不必每次删除缓存）
dev: build start

# 生成可分发 ZIP；不是 Developer ID 签名或 Apple 公证
package: build
    ditto -c -k --sequesterRsrc --keepParent "{{ APP_BUNDLE }}" "{{ ARCHIVE }}"

# 需显式提供 CODESIGN_IDENTITY 与 NOTARY_PROFILE；只在确认后向 Apple 提交
[confirm("将向 Apple 提交应用进行公证，确认已获证书和公证凭据使用授权并继续？")]
notarize: build
    zsh "{{ ROOT }}/scripts/notarize-app.sh"

# 本机安装更新到 /Applications：已有同标识应用先完整备份，再更新并启动
[confirm("将构建并更新 /Applications/ImageShift.app，已有应用会先备份。确认继续？")]
release: build
    #!/bin/zsh
    set -euo pipefail
    installed="{{ INSTALLED_APP }}"
    [[ -d /Applications && -w /Applications ]] || { print -u2 "无法写入 /Applications，请检查目录权限。"; exit 1; }
    [[ ! -L "$installed" ]] || { print -u2 "拒绝更新符号链接：$installed"; exit 1; }
    if [[ -e "$installed" ]]; then
        [[ -d "$installed" && -w "$installed" ]] || { print -u2 "安装位置不是可写应用目录：$installed"; exit 1; }
        identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$installed/Contents/Info.plist")"
        [[ "$identifier" == "{{ BUNDLE_ID }}" ]] || { print -u2 "该目录不是 ImageShift，拒绝覆盖：$installed"; exit 1; }
        backup="$(mktemp -d /Applications/ImageShift-backup.XXXXXX)"
        cp -R "$installed" "$backup/ImageShift.app"
        [[ -f "$backup/ImageShift.app/Contents/MacOS/ImageShift" ]] || { print -u2 "备份检查失败，未更新安装版。"; exit 1; }
        print "旧版备份：$backup/ImageShift.app"
    fi
    ditto "{{ APP_BUNDLE }}" "$installed"
    codesign --verify --strict "$installed"
    open "$installed"
    print "已更新并启动：$installed（本地签名，未公证）"

# 检查架构、包信息、链接依赖与签名
inspect:
    @test -d "{{ APP_BUNDLE }}" || { print -u2 "应用尚未构建，请先运行 just build。"; exit 1; }
    file "{{ APP_BUNDLE }}/Contents/MacOS/{{ APP_NAME }}"
    plutil -p "{{ APP_BUNDLE }}/Contents/Info.plist"
    otool -L "{{ APP_BUNDLE }}/Contents/MacOS/{{ APP_NAME }}"
    codesign --verify --strict "{{ APP_BUNDLE }}"

# 打开保留的 HTML/JS 交互设计稿
preview:
    open "{{ ROOT }}/docs/design/design-wireframe.html"
