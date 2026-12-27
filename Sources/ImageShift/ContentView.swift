import AppKit
import ImageShiftCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ContentView: View {
    @ObservedObject var model: AppModel

    @State private var tab: SettingsTab = .output
    @State private var comparison: ComparisonRequest?
    @State private var showAppSettings = false
    @State private var showPresets = false
    @State private var confirmReset = false

    init(model: AppModel, initialTab: SettingsTab = .output) {
        self.model = model
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Rectangle().fill(DS.line).frame(height: 1)
                HStack(spacing: 0) {
                    QueuePane(model: model) { item in
                        comparison = ComparisonRequest(
                            source: item.info.url,
                            output: item.result?.output,
                            settings: model.conversionSettings()
                        )
                    }
                    .frame(maxWidth: model.settingsPresented ? .infinity : 900, maxHeight: .infinity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if model.settingsPresented {
                        SettingsPane(model: model, tab: $tab, savePresetRequested: $showPresets)
                            .frame(width: 420)
                            .transition(.move(edge: .trailing))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                footer
            }
            .background(DS.window)
            .foregroundStyle(DS.ink)

            if showAppSettings || showPresets || confirmReset {
                dialogOverlay
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 1000, minHeight: 720)
        .preferredColorScheme(.light)
        .animation(.easeInOut(duration: 0.18), value: model.settingsPresented)
        .sheet(item: $comparison) { ComparisonView(request: $0) }
        .onExitCommand {
            if confirmReset { confirmReset = false }
            else if showPresets { showPresets = false }
            else if showAppSettings { showAppSettings = false }
            else if model.settingsPresented { model.settingsPresented = false }
            else if model.isConverting { model.cancelConversion() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 18) {
            // Space kept for the system traffic lights: 25 leading + 44 + 6 + 18
            // puts the title at x≈93, where the design稿 puts it.
            Color.clear
                .frame(width: 44, height: 10)
                .padding(.trailing, 6)
            HStack(spacing: 9) {
                Glyph(kind: .stack, size: 19, tint: DS.ink)
                Text("图片转换").font(DS.font(16, .semibold))
            }
            Spacer(minLength: 8)
            IconButton(systemImage: "gearshape", size: 15, label: "应用设置") { showAppSettings = true }
                .help("应用设置：保存位置、预设管理、格式检查")
            Button {
                model.settingsPresented.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 13, weight: .medium))
                    Text(model.settingsPresented ? "收起设置" : "转换设置").font(DS.font(14, .medium))
                }
                .foregroundStyle(model.settingsPresented ? DS.blue : DS.secondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 38)
                .background(
                    RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                        .fill(model.settingsPresented ? DS.soft : DS.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous)
                        .strokeBorder(model.settingsPresented ? Color(hex: 0xC7DCFA) : Color(hex: 0xDCE3ED), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.settingsPresented ? "收起转换设置（Esc）" : "展开转换设置")
            .accessibilityLabel(model.settingsPresented ? "收起转换设置" : "展开转换设置")
        }
        .padding(.leading, 25)
        .padding(.trailing, 25)
        .frame(height: 70)
        .background(DS.window)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            if model.isConverting {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color(hex: 0xE5EDF7))
                        Rectangle().fill(DS.blue)
                            .frame(width: geometry.size.width * progressFraction)
                    }
                }
                .frame(height: 3)
                .animation(.linear(duration: 0.2), value: progressFraction)
                .accessibilityLabel("转换进度")
            }
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.progressSummary)
                        .font(DS.font(15, .medium))
                        .foregroundStyle(DS.ink)
                        .lineLimit(2)
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { model.settingsPresented = true }
                    } label: {
                        HStack(spacing: 7) {
                            Text(model.settingsLine)
                            Image(systemName: "slider.horizontal.3").font(.system(size: 12))
                        }
                        .font(DS.font(13))
                        .foregroundStyle(model.settingsError == nil ? DS.secondary : DS.danger)
                    }
                    .buttonStyle(.plain)
                    .help("展开设置，调整格式与体积上限")

                    if let error = model.settingsError {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) { model.settingsPresented = true }
                        } label: {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(DS.font(13))
                                .foregroundStyle(DS.danger)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain)
                    }
                    if let statistics = model.batchStatistics {
                        Text(statistics.summary)
                            .font(DS.font(13))
                            .foregroundStyle(DS.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if model.isConverting || !model.completedOutputs.isEmpty {
                        Text("已完成的文件会保留，取消不会删除输出。")
                            .font(DS.font(13))
                            .foregroundStyle(DS.secondary)
                    }
                    HStack(spacing: 14) {
                        if model.failedCount > 0 && !model.isConverting {
                            LinkButton(title: "重试失败项（\(model.failedCount)）", size: 13) { model.retryFailures() }
                                .disabled(!model.canRetryFailures)
                        }
                        if !model.completedOutputs.isEmpty && !model.isConverting {
                            LinkButton(title: "在 Finder 中显示结果", size: 13) { model.revealOutputs() }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    if model.isConverting { model.cancelConversion() } else { model.startConversion() }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: model.isConverting ? "xmark" : "arrow.right")
                            .font(.system(size: 13, weight: .semibold))
                        Text(model.isConverting ? (model.cancelRequested ? "正在取消…" : "取消转换") : "开始转换")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(cancel: model.isConverting))
                .disabled(model.isConverting ? model.cancelRequested : !model.canStart)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 18)
        }
        .frame(minHeight: 92)
        .background(DS.surface)
        .overlay(alignment: .top) { Rectangle().fill(DS.line).frame(height: 1) }
    }

    private var progressFraction: CGFloat {
        let total = max(1, model.batchTotal)
        return min(1, CGFloat(model.processedCount) / CGFloat(total))
    }

    // MARK: Dialogs

    private var dialogOverlay: some View {
        ZStack {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color(hex: 0x1D3045).opacity(0.3)
            }
                .ignoresSafeArea()
                .onTapGesture {
                    showAppSettings = false
                    showPresets = false
                    confirmReset = false
                }
            if showAppSettings {
                AppSettingsDialog(
                    model: model,
                    onClose: { showAppSettings = false },
                    onManagePresets: { showAppSettings = false; showPresets = true },
                    onReset: { showAppSettings = false; confirmReset = true }
                )
            }
            if showPresets {
                PresetDialog(model: model) { showPresets = false }
            }
            if confirmReset {
                ResetDialog(
                    onCancel: { confirmReset = false },
                    onConfirm: { model.resetSettings(); confirmReset = false }
                )
            }
        }
    }
}
