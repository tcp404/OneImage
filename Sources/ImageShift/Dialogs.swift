import AppKit
import ImageShiftCore
import SwiftUI

/// Shell shared by the overlays: 530 pt card on `#f8f9fc`, 24 pt padding.
struct DialogCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(24)
            .frame(width: 530)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(DS.window)
                    .shadow(color: Color(hex: 0x172C4D).opacity(0.14), radius: 40, y: 20)
                    .overlay(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .strokeBorder(DS.line, lineWidth: 1)
                    )
            )
    }
}

/// White bordered group inside a dialog (`.dialog section` in the design稿).
struct DialogSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(DS.font(15, .semibold)).foregroundStyle(DS.ink)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(DS.line, lineWidth: 1)
        )
    }
}

struct DoneButton: View {
    let title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DS.font(14))
                .foregroundStyle(DS.blue)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(DS.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(hex: 0xD3DCE8), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private func dialogTitle(_ text: String) -> some View {
    Text(text).font(DS.font(19, .semibold)).foregroundStyle(DS.ink)
}

private func dialogParagraph(_ text: String) -> some View {
    Text(text)
        .font(DS.font(13))
        .foregroundStyle(DS.secondary)
        .lineSpacing(5)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 9)
}

private func dialogRow<Content: View>(_ label: String, @ViewBuilder trailing: () -> Content) -> some View {
    HStack(spacing: 12) {
        Text(label).font(DS.font(14)).foregroundStyle(DS.ink)
        Spacer(minLength: 8)
        trailing()
            .font(DS.font(13))
            .buttonStyle(.plain)
            .foregroundStyle(DS.blue)
    }
    .padding(.top, 15)
}

// MARK: - 应用设置

@MainActor
struct AppSettingsDialog: View {
    @ObservedObject var model: AppModel
    let onClose: () -> Void
    let onManagePresets: () -> Void
    let onReset: () -> Void

    var body: some View {
        DialogCard {
            HStack(spacing: 18) {
                dialogTitle("应用设置")
                Spacer(minLength: 8)
                DoneButton(title: "完成", action: onClose)
            }
            .padding(.bottom, 18)

            Text("管理应用本身，不影响本次转换的职责分组。")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)

            DialogSection(title: "本地设置") {
                dialogParagraph("仅保存转换选项和预设，不保存图片或队列。")
                Text("~/Library/Application Support/ImageShift/settings.json")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: 0x4F6381))
                    .textSelection(.enabled)
                    .padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
                dialogRow("设置文件") {
                    Button("查看保存位置") {
                        model.flushSettings()
                        let directory = SettingsStore.local.url.deletingLastPathComponent()
                        if FileManager.default.fileExists(atPath: directory.path) {
                            NSWorkspace.shared.open(directory)
                        }
                    }
                }
                dialogRow("当前转换选项") {
                    Button("恢复默认…") { onReset() }
                }
            }
            .padding(.top, 14)

            DialogSection(title: "转换预设") {
                dialogParagraph("应用预设在转换面板，命名、更新和删除在这里。")
                dialogRow("\(model.presets.count) 个预设") {
                    Button("管理预设…") { onManagePresets() }
                }
            }
            .padding(.top, 14)

            DialogSection(title: "格式兼容性") {
                dialogParagraph("原生应用通过真实编码回读确认支持能力。")
                dialogRow(model.checkingCapabilities ? "正在检查…" : "已进行真实编码回读检查") {
                    Button("重新检查") { model.checkCapabilities() }
                        .disabled(model.checkingCapabilities)
                }
            }
            .padding(.top, 14)
        }
    }
}

// MARK: - 转换预设

@MainActor
struct PresetDialog: View {
    @ObservedObject var model: AppModel
    let onClose: () -> Void
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        DialogCard {
            HStack(spacing: 18) {
                dialogTitle("转换预设")
                Spacer(minLength: 8)
                DoneButton(title: "完成", action: onClose)
            }
            .padding(.bottom, 18)

            Text("保存当前格式、体积、尺寸策略和导出选项。同名会更新已有预设。")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 9) {
                FieldBox {
                    TextField("预设名称，例如：上传 JPG 500KB", text: $name)
                        .textFieldStyle(.plain)
                        .font(DS.font(13))
                        .accessibilityLabel("预设名称")
                }
                Button(action: save) {
                    Text("保存")
                        .font(DS.font(14))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(DS.blue, in: RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(trimmed.isEmpty || model.presets.count >= 100 || model.settingsError != nil)
            }
            .padding(.top, 14)

            if let error {
                Text(error).font(DS.font(13)).foregroundStyle(DS.danger).padding(.top, 9)
            }

            if model.presets.isEmpty {
                Text("还没有预设。先调好设置，再到上面命名保存。")
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
                    .padding(.top, 14)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.presets) { preset in
                            HStack(spacing: 8) {
                                Text(preset.name)
                                    .font(DS.font(14))
                                    .foregroundStyle(DS.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Button("应用") { model.applyPreset(preset) }
                                    .buttonStyle(.plain)
                                    .font(DS.font(13))
                                    .foregroundStyle(DS.blue)
                                    .disabled(model.isConverting)
                                Button("删除") { model.deletePreset(preset.id) }
                                    .buttonStyle(.plain)
                                    .font(DS.font(13))
                                    .foregroundStyle(DS.blue)
                                    .disabled(model.isConverting)
                            }
                            .padding(.top, 12)
                            .overlay(alignment: .top) { Rectangle().fill(DS.line).frame(height: 1) }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !trimmed.isEmpty, trimmed.count <= 40 else {
            error = "请填写 40 个字符以内的预设名称。"
            return
        }
        guard model.settingsError == nil else {
            error = "请先修正转换设置再保存。"
            return
        }
        model.savePreset(named: trimmed)
        error = nil
        name = ""
    }
}

// MARK: - 恢复默认

struct ResetDialog: View {
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            dialogTitle("恢复默认转换设置？")
            dialogParagraph("只重置转换选项，保留预设和图片队列。")
            HStack(spacing: 10) {
                Spacer(minLength: 8)
                DoneButton(title: "取消", action: onCancel)
                DoneButton(title: "恢复默认", action: onConfirm)
            }
            .padding(.top, 17)
        }
        .padding(24)
        .frame(width: 400)
        .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(DS.window)
                .shadow(color: Color(hex: 0x172C4D).opacity(0.14), radius: 40, y: 20)
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(DS.line, lineWidth: 1)
                )
        )
    }
}
