import ImageShiftCore
import SwiftUI

@MainActor
struct QueuePane: View {
    @ObservedObject var model: AppModel
    let compare: (QueueItem) -> Void
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            heading
            dropZone
            if !model.importIssues.isEmpty { importIssues }
            if let error = model.persistenceError {
                Text(error)
                    .font(DS.font(13))
                    .foregroundStyle(DS.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            toolbar
            fileList
            safetyNote
        }
        .padding(.horizontal, 27)
        .padding(.top, 27)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDrop(of: ["public.file-url"], isTargeted: $dropTargeted) { providers in
            model.acceptDrop(providers)
        }
    }

    // MARK: Heading

    private var heading: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                Text("待转换图片").font(DS.font(18, .semibold)).foregroundStyle(DS.ink)
                Text("\(model.items.count) 张")
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(DS.countChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            Spacer(minLength: 8)
            LinkButton(title: "添加图片", systemImage: "plus", size: 14, shortcut: ("o", .command)) {
                model.chooseImages()
            }
            .disabled(model.queueLocked)
            Menu {
                Button("添加文件夹…") { model.chooseImportFolder() }
                    .disabled(model.queueLocked)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DS.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .disabled(model.queueLocked)
            .help("添加文件夹（不会扫描整块磁盘）")
        }
    }

    // MARK: Drop zone

    private var dropZone: some View {
        VStack(spacing: 6) {
            Glyph(kind: .upload, size: 25,
                  tint: dropTargeted && !model.queueLocked ? DS.blue : DS.iconMuted)
                .padding(.bottom, 1)
            Text(model.isImporting ? model.progressSummary : "把图片拖到这里")
                .font(DS.font(17, .medium))
                .foregroundStyle(DS.ink)
            Text("一次添加多张，原图不会被修改")
                .font(DS.font(13))
                .foregroundStyle(DS.secondary)
            if model.isImporting {
                ProgressView().controlSize(.small).padding(.top, 2)
            } else {
                LinkButton(title: "或选择图片…", size: 14) { model.chooseImages() }
                    .disabled(model.queueLocked)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 146)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(dropTargeted && !model.queueLocked ? DS.soft : Color.white.opacity(0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    dropTargeted && !model.queueLocked ? DS.blue : DS.dashedBorder,
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("图片拖入区域")
    }

    private var importIssues: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12))
                Text("\(model.importIssues.count) 个文件无法添加").font(DS.font(13, .medium))
                Spacer(minLength: 8)
                Button { model.dismissImportIssues() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭导入错误提示")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.importIssues) { issue in
                        Text("\(issue.filename)：\(issue.message)")
                            .font(DS.font(13))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: 66)
        }
        .foregroundStyle(DS.danger)
        .padding(10)
        .background(DS.danger.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.radiusControl, style: .continuous))
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Toggle("全选", isOn: Binding(get: { model.allSelected }, set: { model.selectAll($0) }))
                    .labelsHidden()
                    .toggleStyle(SquareCheckboxStyle())
                    .disabled(model.queueLocked || model.items.isEmpty)
                Text("全选 · 已选 \(model.selectedCount) 张")
                    .font(DS.font(14))
                    .foregroundStyle(DS.secondary)
            }
            Spacer(minLength: 8)
            Button { model.clearQueue() } label: {
                Text("清空队列").font(DS.font(13)).foregroundStyle(DS.secondary)
            }
            .buttonStyle(.plain)
            .disabled(model.queueLocked || model.items.isEmpty)
        }
    }

    // MARK: Rows

    private var fileList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(model.items) { item in
                    QueueRow(
                        item: item,
                        format: model.format,
                        locked: model.queueLocked,
                        select: { model.select(item.id, selected: $0) },
                        remove: { model.remove(item.id) },
                        reveal: { model.reveal($0) },
                        compare: { compare(item) }
                    )
                }
                if model.items.isEmpty { emptyState }
            }
            .padding(.bottom, 2)
        }
        .frame(maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Glyph(kind: .photo, size: 35, tint: DS.iconFaint)
            Text("添加图片后，它们会出现在这里")
                .font(DS.font(14))
                .foregroundStyle(DS.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 130)
        .padding(.vertical, 24)
    }

    private var safetyNote: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock").font(.system(size: 12, weight: .light))
            Text("原图保留 · 重名自动编号，不覆盖")
        }
        .font(DS.font(13))
        .foregroundStyle(DS.secondary)
    }
}

// MARK: - Row

@MainActor
private struct QueueRow: View {
    let item: QueueItem
    let format: OutputFormat
    let locked: Bool
    let select: (Bool) -> Void
    let remove: () -> Void
    let reveal: (URL) -> Void
    let compare: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 12) {
                Toggle("选择 \(item.info.url.lastPathComponent)", isOn: Binding(get: { item.selected }, set: select))
                    .labelsHidden()
                    .toggleStyle(SquareCheckboxStyle())
                    .disabled(locked)
                Button(action: compare) {
                    Image(decorative: item.info.thumbnail, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 49)
                        .background(DS.thumbBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .help("转换前后对比（无输出时仅试转换，不保存）")
                .accessibilityLabel("预览 \(item.info.url.lastPathComponent)")

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.info.url.lastPathComponent)
                        .font(DS.font(15, .medium))
                        .foregroundStyle(DS.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.info.url.path)
                    Text(metaLine)
                        .font(DS.font(13))
                        .foregroundStyle(DS.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                resultColumn
                    .fixedSize(horizontal: true, vertical: false)

                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: 0x7A8799))
                        .frame(width: 25, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .help("移除 \(item.info.url.lastPathComponent)")
                .accessibilityLabel("移除 \(item.info.url.lastPathComponent)")
            }
            if let error = item.error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(DS.font(13))
                    .foregroundStyle(DS.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.leading, 29)
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 12)
        .frame(minHeight: 83)
        .background(
            RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous)
                .fill(item.selected ? DS.surface : DS.surface.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.radiusCard, style: .continuous)
                .strokeBorder(item.status == .failed ? DS.danger.opacity(0.25) : DS.line, lineWidth: 1)
        )
        .opacity(item.selected ? 1 : 0.6)
    }

    private var metaLine: String {
        var parts = [item.info.formatLabel, ByteSize.display(item.info.byteCount),
                     "\(item.info.width) × \(item.info.height)"]
        if item.info.frameCount > 1 { parts.append("仅处理主图") }
        return parts.joined(separator: " · ")
    }

    private var resultColumn: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let result = item.result {
                Button { reveal(result.output) } label: {
                    Text(ByteSize.display(result.byteCount))
                        .font(DS.font(14, .medium))
                        .foregroundStyle(DS.blue)
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .help("在 Finder 中显示 \(result.output.lastPathComponent)")
                Text("\(result.width) × \(result.height)")
                    .font(DS.font(13))
                    .foregroundStyle(DS.secondary)
            } else {
                Text("→ \(format.rawValue)")
                    .font(DS.font(14))
                    .foregroundStyle(DS.secondary)
            }
            HStack(spacing: 4) {
                if item.status == .converting { ProgressView().controlSize(.mini) }
                Text(statusLabel)
                    .font(DS.font(13))
                    .foregroundStyle(statusColor)
            }
        }
        .frame(minWidth: 80, alignment: .trailing)
    }

    private var statusLabel: String {
        switch item.status {
        case .waiting: return item.selected ? "待转换" : "不转换"
        case .converting: return "处理中"
        case .succeeded: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }

    private var statusColor: Color {
        switch item.status {
        case .succeeded: return Color(hex: 0x2A7A59)
        case .failed: return DS.danger
        default: return DS.secondary
        }
    }
}
