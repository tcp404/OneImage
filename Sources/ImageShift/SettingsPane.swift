import ImageShiftCore
import SwiftUI

// MARK: - Tab model

enum SettingsTab: String, CaseIterable, Identifiable {
    case output, size, export

    var id: String { rawValue }
    var title: String {
        switch self {
        case .output: return "格式与体积"
        case .size: return "尺寸与清晰度"
        case .export: return "导出与隐私"
        }
    }
    var glyph: Glyph.Kind {
        switch self {
        case .output: return .photo
        case .size: return .size
        case .export: return .folder
        }
    }
    var intro: String {
        switch self {
        case .output: return "转换成什么格式，文件控制在多大。"
        case .size: return "决定图片能缩多小，以及最低质量。"
        case .export: return "保存到哪里，以及保留哪些图片信息。"
        }
    }
}

// MARK: - Settings column

@MainActor
struct SettingsPane: View {
    @ObservedObject var model: AppModel
    @Binding var tab: SettingsTab
    @Binding var savePresetRequested: Bool

    @State private var applied: (id: UUID, name: String, snapshot: SavedSettings)?
    @Namespace private var underline

    var body: some View {
        VStack(spacing: 0) {
            heading
            presetBar
            tabBar
            ScrollFade {
                VStack(alignment: .leading, spacing: 0) {
                    intro
                    switch tab {
                    case .output: OutputPanel(model: model, goToSize: { tab = .size })
                    case .size: SizePanel(model: model)
                    case .export: ExportPanel(model: model)
                    }
                }
                .padding(.horizontal, 23)
                .padding(.top, 22)
                .padding(.bottom, 23)
                .disabled(model.isConverting)
            }
        }
        .background(DS.panel)
        .overlay(alignment: .leading) {
            Rectangle().fill(DS.line).frame(width: 1)
        }
    }

    // MARK: Header

    private var heading: some View {
        HStack(spacing: 10) {
            Text("转换设置").font(DS.font(18, .semibold)).foregroundStyle(DS.ink)
            Spacer(minLength: 8)
            Text("应用于已选图片").font(DS.font(13)).foregroundStyle(DS.secondary)
        }
        .padding(.horizontal, 23)
        .padding(.top, 25)
        .padding(.bottom, 17)
    }

    private var presetBar: some View {
        HStack(spacing: 8) {
            SelectField(
                options: presetOptions,
                selection: presetSelection,
                fontSize: 14,
                accessibilityLabel: "应用转换预设"
            )
            Button { savePresetRequested = true } label: {
                Image(systemName: "bookmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DS.secondary)
                    .frame(width: 39, height: 40)
                    .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                            .strokeBorder(Color(hex: 0xD0DAE6), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(model.isConverting || model.settingsError != nil)
            .help("保存当前为预设")
            .accessibilityLabel("保存当前为预设")
        }
        .padding(.horizontal, 23)
        .padding(.bottom, 17)
    }

    private var presetOptions: [(value: String, text: String, enabled: Bool)] {
        var options: [(value: String, text: String, enabled: Bool)] = [("custom", "自定义设置", true)]
        options += model.presets.map { ("preset-\($0.id.uuidString)", $0.name, true) }
        options.append(("save", "保存当前为预设…", model.settingsError == nil))
        return options
    }

    private var presetSelection: Binding<String> {
        Binding(
            get: {
                guard let applied, applied.snapshot == model.savedSettings else { return "custom" }
                return "preset-" + applied.id.uuidString
            },
            set: { value in
                guard value != "custom" else { applied = nil; return }
                if value == "save" { savePresetRequested = true; return }
                guard let preset = model.presets.first(where: { "preset-\($0.id.uuidString)" == value }) else { return }
                model.applyPreset(preset)
                applied = (preset.id, preset.name, preset.settings)
            }
        )
    }

    private var tabBar: some View {
        HStack(spacing: 3) {
            ForEach(SettingsTab.allCases) { item in
                let active = item == tab
                Button { tab = item } label: {
                    VStack(spacing: 7) {
                        Text(item.title)
                            .font(DS.font(14, .medium))
                            .foregroundStyle(active ? DS.blue : DS.secondary)
                        Text(summary(for: item))
                            .font(DS.font(13))
                            .foregroundStyle(DS.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 15)
                    .padding(.bottom, 20)
                    .overlay(alignment: .bottom) {
                        if active {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(DS.blue)
                                .frame(height: 3)
                                .padding(.horizontal, 13)
                                .offset(y: 1)
                                .matchedGeometryEffect(id: "underline", in: underline)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title)，\(summary(for: item))")
            }
        }
        .padding(.horizontal, 16)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.strongLine).frame(height: 1)
        }
        .animation(.easeInOut(duration: 0.18), value: tab)
    }

    private func summary(for item: SettingsTab) -> String {
        switch item {
        case .output: return "\(model.format.rawValue) · \(model.capSummary)"
        case .size: return model.sizeStrategySummary
        case .export: return model.exportSummary
        }
    }

    private var intro: some View {
        HStack(spacing: 9) {
            Glyph(kind: tab.glyph, size: 19, tint: DS.introIcon)
                .frame(width: 19)
            Text(tab.intro).font(DS.font(13)).foregroundStyle(DS.secondary)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 18)
    }
}

// MARK: - 格式与体积

@MainActor
private struct OutputPanel: View {
    @ObservedObject var model: AppModel
    let goToSize: () -> Void

    private let primaryFormats: [OutputFormat] = [.png, .jpeg, .webp]

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            formatBlock
            sizeBlock
            Text("无法在尺寸与质量要求内达标时，明确失败，不导出超限文件。")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var formatBlock: some View {
        Block {
            BlockHead("输出格式")
                .padding(.bottom, 13)
            HStack(spacing: 7) {
                ForEach(primaryFormats) { format in
                    formatButton(format)
                }
            }
            HStack(spacing: 12) {
                Text("其他格式").font(DS.font(14)).foregroundStyle(DS.ink)
                Spacer(minLength: 8)
                SelectField(
                    options: otherFormats,
                    selection: Binding(get: { model.format }, set: { model.format = $0 }),
                    width: 158,
                    height: 37,
                    fontSize: 13,
                    accessibilityLabel: "其他输出格式"
                )
            }
            .padding(.top, 12)
            if model.format == .webp {
                Rectangle().fill(DS.line).frame(height: 1).padding(.top, 13)
                VStack(alignment: .leading, spacing: 9) {
                    Text("WebP 编码方式").font(DS.font(13)).foregroundStyle(DS.secondary)
                    SegmentedField(options: WebPMode.allCases.map {
                        (value: $0, text: $0 == .lossy ? "有损 · 照片" : "无损 · 截图")
                    }, selection: $model.webPMode)
                    Text(model.webPMode == .lossless
                         ? "无损编码保留当前像素；若为了体积上限缩小尺寸，仍会损失细节。"
                         : "有损编码可调整质量，适合照片。")
                        .font(DS.font(13))
                        .foregroundStyle(DS.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 13)
            }
            Text(model.format.note)
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 11)
        }
    }

    private func formatButton(_ format: OutputFormat) -> some View {
        let active = model.format == format
        return Button { model.format = format } label: {
            VStack(spacing: 4) {
                Text(format.rawValue)
                    .font(DS.font(15, .semibold))
                    .foregroundStyle(active ? DS.blue : DS.ink)
                Text(format.subtitle)
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                    .fill(active ? DS.soft : DS.chipBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                    .strokeBorder(active ? DS.activeBorder : Color(hex: 0xE0E5ED), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.isFormatAvailable(format) || model.isConverting)
        .opacity(model.isFormatAvailable(format) ? 1 : 0.45)
        .help(model.isFormatAvailable(format) ? format.note : "当前系统不支持此格式")
    }

    private var otherFormats: [(value: OutputFormat, text: String, enabled: Bool)] {
        OutputFormat.allCases
            .filter { !primaryFormats.contains($0) }
            .map { ($0, $0.rawValue, model.isFormatAvailable($0)) }
    }

    private var sizeBlock: some View {
        Block {
            HStack(spacing: 10) {
                Text("每张文件体积上限").font(DS.font(15, .semibold)).foregroundStyle(DS.ink)
                Spacer(minLength: 8)
                Toggle("限制文件体积", isOn: $model.limitEnabled)
                    .labelsHidden()
                    .toggleStyle(PillSwitchStyle())
                    .disabled(model.isConverting)
            }
            .padding(.bottom, 13)

            if model.limitEnabled {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(SizePreset.allCases) { preset in
                        sizeChip(preset)
                    }
                }
                if model.sizePreset == .custom {
                    HStack(spacing: 8) {
                        FieldBox {
                            TextField("体积上限", text: $model.customSize)
                                .textFieldStyle(.plain)
                                .font(DS.font(14))
                                .accessibilityLabel("自定义体积上限")
                        }
                        .frame(maxWidth: .infinity)
                        SelectField(
                            options: SizeUnit.allCases.map { ($0, $0.rawValue, true) },
                            selection: $model.sizeUnit,
                            width: 80,
                            height: 42,
                            accessibilityLabel: "体积单位"
                        )
                    }
                    .padding(.top, 11)
                }
                if let error = model.sizeError {
                    Text(error)
                        .font(DS.font(13))
                        .foregroundStyle(DS.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 9)
                }
            }

            Text(model.limitEnabled ? "每张不超过上限，不要求恰好等于这个大小。" : "已关闭体积限制，仍按尺寸页的策略输出。")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 11)

            HStack(spacing: 10) {
                Text(model.limitEnabled && model.allowResize ? "必要时允许缩小尺寸" : "不为体积上限缩小尺寸")
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
                Spacer(minLength: 8)
                Button(action: goToSize) {
                    Text("调整尺寸策略 →").font(DS.font(13)).foregroundStyle(DS.blue)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 13)
        }
    }

    private func sizeChip(_ preset: SizePreset) -> some View {
        let active = model.sizePreset == preset
        return Button { model.sizePreset = preset } label: {
            Text(preset.rawValue)
                .font(DS.font(14))
                .foregroundStyle(active ? DS.blue : DS.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? DS.soft : DS.chipBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(active ? DS.activeBorder : DS.chipBorder, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isConverting)
    }
}

// MARK: - 尺寸与清晰度

@MainActor
private struct SizePanel: View {
    @ObservedObject var model: AppModel
    @State private var advancedExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Block {
                ToggleRow(title: "为体积上限自动缩小",
                          detail: "编码压缩不足时，等比例缩小。",
                          isOn: $model.allowResize)
                    .disabled(!model.limitEnabled || model.isConverting)
                if !model.limitEnabled {
                    Text("已关闭体积限制，此策略暂不使用。")
                        .font(DS.font(13))
                        .foregroundStyle(DS.secondary)
                        .padding(.top, 9)
                }
            }
            Block {
                ToggleRow(title: "最长边上限",
                          detail: "主动限制输出尺寸，只缩小不放大。",
                          isOn: $model.maximumEdgeEnabled)
                    .disabled(model.isConverting)
                if model.maximumEdgeEnabled {
                    HStack(spacing: 9) {
                        FieldBox(width: 116) {
                            TextField("2048", text: $model.maximumEdge)
                                .textFieldStyle(.plain)
                                .font(DS.font(14))
                                .accessibilityLabel("最长边上限")
                        }
                        Text("像素").font(DS.font(13)).foregroundStyle(DS.secondary)
                    }
                    .padding(.top, 13)
                }
            }
            disclosure
            Text("原图低于最低尺寸也会失败。ICO 使用 16–256 像素的方形规格。")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var disclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { advancedExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.muted)
                        .rotationEffect(.degrees(advancedExpanded ? 90 : 0))
                    Text("最低可接受标准").font(DS.font(14, .medium)).foregroundStyle(DS.ink)
                    Text(qualityBrief).font(DS.font(13)).foregroundStyle(DS.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, 15)

            if advancedExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    ToggleRow(title: "最低可接受长边",
                              detail: "低于此尺寸就失败，不继续压小。",
                              isOn: $model.minimumEdgeEnabled)
                    if model.minimumEdgeEnabled {
                        HStack(spacing: 9) {
                            FieldBox(width: 116) {
                                TextField("800", text: $model.minimumEdge)
                                    .textFieldStyle(.plain)
                                    .font(DS.font(14))
                                    .accessibilityLabel("最低可接受长边")
                            }
                            Text("像素").font(DS.font(13)).foregroundStyle(DS.secondary)
                        }
                        .padding(.top, 13)
                    }
                    if usesQualitySlider {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("最低编码质量").font(DS.font(15, .semibold)).foregroundStyle(DS.ink)
                            HStack(spacing: 14) {
                                Slider(value: $model.minimumQuality, in: 0.01...0.94, step: 0.01)
                                    .tint(DS.blue)
                                Text("\(Int((model.minimumQuality * 100).rounded()))%")
                                    .font(DS.font(14).monospacedDigit())
                                    .foregroundStyle(DS.ink)
                                    .frame(minWidth: 43, alignment: .trailing)
                            }
                            Text("编码器参数，不是清晰度评分；仍需预览判断。")
                                .font(DS.font(13))
                                .foregroundStyle(DS.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 13)
                    } else {
                        Text("当前是无损格式，不使用编码质量滑块。")
                            .font(DS.font(13))
                            .foregroundStyle(DS.secondary)
                            .padding(.top, 13)
                    }
                }
                .padding(.bottom, 2)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(DS.strongLine).frame(height: 1) }
    }

    private var usesQualitySlider: Bool {
        model.format.isLossy && !(model.format == .webp && model.webPMode == .lossless)
    }

    private var qualityBrief: String {
        model.minimumEdgeEnabled && Int(model.minimumEdge) != nil
            ? "· 长边 ≥ \(model.minimumEdge) px"
            : "· 未设最低尺寸"
    }
}

// MARK: - 导出与隐私

@MainActor
private struct ExportPanel: View {
    @ObservedObject var model: AppModel
    @State private var privacyExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Block {
                BlockHead("导出位置").padding(.bottom, 13)
                SelectField(
                    options: ExportDestination.allCases.map { ($0, $0.rawValue, true) },
                    selection: $model.destination,
                    fontSize: 14,
                    accessibilityLabel: "导出位置"
                )
                Text(model.destinationSummary)
                    .font(DS.font(13))
                    .foregroundStyle(model.destination == .customFolder && model.customDirectory == nil ? DS.danger : DS.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xF4F7FB), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.top, 10)
                    .textSelection(.enabled)
                if model.destination == .customFolder {
                    LinkButton(title: "更换文件夹…", size: 14) { model.chooseDirectory() }
                        .padding(.top, 9)
                }
                Text("不修改原图；输出重名自动加编号。")
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
                    .padding(.top, 11)
            }
            .onChange(of: model.destination) { value in
                if value == .customFolder && model.customDirectory == nil { model.chooseDirectory() }
            }

            Block {
                BlockHead("透明背景").padding(.bottom, 13)
                if model.format.supportsTransparency {
                    SegmentedField(
                        options: [(value: false, text: "保留透明"), (value: true, text: "填充白色")],
                        selection: $model.flattenTransparency
                    )
                } else {
                    SegmentedField(
                        options: [(value: false, text: "保留透明"), (value: true, text: "填充白色")],
                        selection: $model.flattenTransparency,
                        disabled: true
                    )
                    Text("\(model.format.rawValue) 当前方案不保留透明，自动填充白色。")
                        .font(DS.font(13))
                        .foregroundStyle(DS.secondary)
                        .padding(.top, 9)
                }
            }

            privacyDisclosure
            Text("输出为 sRGB / SDR，不保留 HDR；动画暂不支持，多页图片只处理主图。")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var privacyDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { privacyExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.muted)
                        .rotationEffect(.degrees(privacyExpanded ? 90 : 0))
                    Text("拍摄信息与隐私").font(DS.font(14, .medium)).foregroundStyle(DS.ink)
                    Text(model.keepMetadata && model.format.supportsMetadata ? "· 保留拍摄信息" : "· 不保留")
                        .font(DS.font(13))
                        .foregroundStyle(DS.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, 15)

            if privacyExpanded {
                ToggleRow(title: "保留拍摄信息",
                          detail: model.format.supportsMetadata ? "EXIF 可能包含 GPS 位置。" : "此输出格式不支持保留拍摄信息。",
                          isOn: $model.keepMetadata)
                    .disabled(!model.format.supportsMetadata || model.isConverting)
                    .padding(.bottom, 2)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(DS.strongLine).frame(height: 1) }
    }
}

// MARK: - Shared row

struct ToggleRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(DS.font(15, .semibold)).foregroundStyle(DS.ink)
                Text(detail)
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(PillSwitchStyle())
        }
    }
}
