import AppKit
import Foundation
import ImageShiftCore
import SwiftUI
import UniformTypeIdentifiers

enum QueueStatus {
    case waiting, converting, succeeded, failed, cancelled
}

struct QueueItem: Identifiable {
    let id = UUID()
    let info: ImageInfo
    var selected = true
    var status: QueueStatus = .waiting
    var result: ConversionResult?
    var error: String?
}

struct ImportIssue: Identifiable {
    let id = UUID()
    let filename: String
    let message: String
}

enum SizePreset: String, CaseIterable, Identifiable, Codable {
    case small = "500 KB", medium = "1 MB", large = "2 MB", custom = "自定义"
    var id: String { rawValue }
    var bytes: Int? {
        switch self {
        case .small: return 500_000
        case .medium: return 1_000_000
        case .large: return 2_000_000
        case .custom: return nil
        }
    }
}

enum SizeUnit: String, CaseIterable, Identifiable, Codable {
    case kb = "KB", mb = "MB"
    var id: String { rawValue }
    var multiplier: Double { self == .kb ? 1_000 : 1_000_000 }
}

private struct ConversionInput: Sendable {
    let id: UUID
    let source: URL
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var items: [QueueItem] = []
    @Published private(set) var importIssues: [ImportIssue] = []
    @Published private(set) var isImporting = false
    @Published private(set) var importCompleted = 0
    @Published private(set) var importTotal = 0
    @Published private(set) var isConverting = false
    @Published private(set) var cancelRequested = false
    @Published private(set) var processedCount = 0
    @Published private(set) var batchTotal = 0
    @Published private(set) var batchSummary: String?
    @Published private(set) var completedOutputs: [URL] = []
    @Published var settingsPresented = false
    @Published var format: OutputFormat = .png { didSet { scheduleSettingsSave() } }
    @Published var limitEnabled = true { didSet { scheduleSettingsSave() } }
    @Published var sizePreset: SizePreset = .small { didSet { scheduleSettingsSave() } }
    @Published var customSize = "800" { didSet { scheduleSettingsSave() } }
    @Published var sizeUnit: SizeUnit = .kb { didSet { scheduleSettingsSave() } }
    @Published var allowResize = true { didSet { scheduleSettingsSave() } }
    @Published var keepMetadata = false { didSet { scheduleSettingsSave() } }
    @Published var flattenTransparency = false { didSet { scheduleSettingsSave() } }
    @Published var destination: ExportDestination = .convertedFolder { didSet { scheduleSettingsSave() } }
    @Published private(set) var customDirectory: URL? { didSet { scheduleSettingsSave() } }
    @Published var maximumEdgeEnabled = false { didSet { scheduleSettingsSave() } }
    @Published var maximumEdge = "2048" { didSet { scheduleSettingsSave() } }
    @Published var minimumEdgeEnabled = false { didSet { scheduleSettingsSave() } }
    @Published var minimumEdge = "800" { didSet { scheduleSettingsSave() } }
    @Published var minimumQuality = 0.12 { didSet { scheduleSettingsSave() } }
    @Published var webPMode: WebPMode = .lossy { didSet { scheduleSettingsSave() } }
    @Published var includeSubdirectories = false { didSet { scheduleSettingsSave() } }
    @Published private(set) var presets: [UserPreset] = []
    @Published private(set) var persistenceError: String?
    @Published private(set) var batchStatistics: BatchStatistics?
    @Published private(set) var capabilities: [OutputFormat: Bool] = [:]
    @Published private(set) var checkingCapabilities = false
    private let store: SettingsStore?
    private var saveWork: DispatchWorkItem?
    private var applyingSettings = false
    private var persistenceBlocked = false
    private var settingsDirty = false
    private var currentBatchOriginalBytes = 0
    private var currentBatchOutputBytes = 0
    private var currentBatchResized = 0

    init(store: SettingsStore? = .local, probeCapabilities: Bool = true) {
        self.store = store
        do {
            if let document = try store?.load() {
                apply(document.settings)
                presets = document.presets
            }
        } catch {
            persistenceBlocked = true
            persistenceError = "无法恢复本地设置：\(error.localizedDescription) 原文件未覆盖，可恢复默认设置重新保存。"
        }
        if probeCapabilities { checkCapabilities() }
    }

    func isFormatAvailable(_ format: OutputFormat) -> Bool {
        format.isAvailable && (capabilities[format] ?? true)
    }

    func checkCapabilities() {
        guard !checkingCapabilities else { return }
        checkingCapabilities = true
        Task.detached(priority: .utility) { [weak self] in
            let results = ConversionEngine.probeFormats()
            await self?.finishCapabilityCheck(results)
        }
    }
    private func finishCapabilityCheck(_ results: [OutputFormat: Bool]) {
        capabilities = results
        checkingCapabilities = false
    }

    var savedSettings: SavedSettings {
        var saved = SavedSettings()
        saved.format = format; saved.limitEnabled = limitEnabled; saved.sizePreset = sizePreset
        saved.customSize = customSize; saved.sizeUnit = sizeUnit; saved.allowResize = allowResize
        saved.keepMetadata = keepMetadata; saved.flattenTransparency = flattenTransparency
        saved.destination = destination; saved.customDirectory = customDirectory
        saved.maximumEdgeEnabled = maximumEdgeEnabled; saved.maximumEdge = maximumEdge
        saved.minimumEdgeEnabled = minimumEdgeEnabled; saved.minimumEdge = minimumEdge
        saved.minimumQuality = minimumQuality; saved.webPMode = webPMode
        saved.includeSubdirectories = includeSubdirectories
        return saved
    }

    private func apply(_ saved: SavedSettings) {
        applyingSettings = true
        defer { applyingSettings = false }
        format = saved.format; limitEnabled = saved.limitEnabled; sizePreset = saved.sizePreset
        customSize = saved.customSize; sizeUnit = saved.sizeUnit; allowResize = saved.allowResize
        keepMetadata = saved.keepMetadata; flattenTransparency = saved.flattenTransparency
        destination = saved.destination; customDirectory = saved.customDirectory
        maximumEdgeEnabled = saved.maximumEdgeEnabled; maximumEdge = saved.maximumEdge
        minimumEdgeEnabled = saved.minimumEdgeEnabled; minimumEdge = saved.minimumEdge
        minimumQuality = (0.01...0.94).contains(saved.minimumQuality) ? saved.minimumQuality : 0.12
        webPMode = saved.webPMode
        includeSubdirectories = saved.includeSubdirectories
    }

    private func scheduleSettingsSave() {
        guard !applyingSettings else { return }
        settingsDirty = true
        saveWork?.cancel()
        guard store != nil, !persistenceBlocked else { return }
        let work = DispatchWorkItem { [weak self] in self?.flushSettings() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
    func flushSettings() {
        saveWork?.cancel(); saveWork = nil
        guard settingsDirty, let store, !persistenceBlocked else { return }
        do {
            try store.save(SettingsDocument(settings: savedSettings, presets: presets))
            settingsDirty = false; persistenceError = nil
        } catch { persistenceError = "本地设置保存失败：\(error.localizedDescription)" }
    }
    func resetSettings() {
        guard !isConverting else { return }
        apply(SavedSettings())
        persistenceBlocked = false; persistenceError = nil
        scheduleSettingsSave(); flushSettings()
    }
    func savePreset(named name: String) {
        guard !isConverting else { return }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 40, presets.count < 100, settingsError == nil else { return }
        // Same name updates an existing preset rather than producing duplicates.
        if let index = presets.firstIndex(where: { $0.name == cleaned }) { presets[index].settings = savedSettings }
        else { presets.append(UserPreset(name: cleaned, settings: savedSettings)) }
        scheduleSettingsSave(); flushSettings()
    }
    func applyPreset(_ preset: UserPreset) {
        guard !isConverting else { return }
        apply(preset.settings); scheduleSettingsSave()
    }
    func deletePreset(_ id: UUID) {
        guard !isConverting else { return }
        presets.removeAll { $0.id == id }; scheduleSettingsSave(); flushSettings()
    }
    var failedCount: Int { items.filter { $0.status == .failed }.count }
    var canRetryFailures: Bool { !queueLocked && !checkingCapabilities && failedCount > 0 && settingsError == nil }

    private var conversionTask: Task<Void, Never>?
    private var importTask: Task<Void, Never>?
    private var knownURLs: Set<URL> = []
    private var batchSucceeded = 0
    private var batchFailed = 0

    var queueLocked: Bool { isConverting || isImporting }
    var selectedCount: Int { items.filter(\.selected).count }
    var allSelected: Bool { !items.isEmpty && selectedCount == items.count }
    var selectedBytes: Int { items.filter(\.selected).reduce(0) { $0 + $1.info.byteCount } }
    var canStart: Bool { !queueLocked && !checkingCapabilities && selectedCount > 0 && settingsError == nil }

    var maximumBytes: Int? {
        guard limitEnabled else { return nil }
        if let bytes = sizePreset.bytes { return bytes }
        guard let value = Double(customSize.trimmingCharacters(in: .whitespacesAndNewlines)),
              value.isFinite, value > 0 else { return nil }
        let bytes = value * sizeUnit.multiplier
        guard bytes.isFinite, bytes >= 1, bytes < Double(Int.max) else { return nil }
        return Int(bytes.rounded(.down))
    }

    var sizeError: String? {
        limitEnabled && maximumBytes == nil ? "请输入有效的体积上限：有限正数，至少 1 字节。" : nil
    }

    var settingsError: String? {
        if let sizeError { return sizeError }
        if !isFormatAvailable(format) { return "当前系统未通过 \(format.rawValue) 编码回读检查，请选择其他格式。" }
        if maximumEdgeEnabled && validatedEdge(maximumEdge) == nil { return "最长边必须是 1–100000 的整数像素。" }
        if minimumEdgeEnabled && validatedEdge(minimumEdge) == nil { return "最低可接受长边必须是 1–100000 的整数像素。" }
        if maximumEdgeEnabled, minimumEdgeEnabled, let max = validatedEdge(maximumEdge), let min = validatedEdge(minimumEdge), min > max {
            return "最低可接受长边不能大于最长边上限。"
        }
        if !minimumQuality.isFinite || !(0.01...0.94).contains(minimumQuality) { return "最低编码质量必须在 1%–94% 之间。" }
        if destination == .customFolder && customDirectory == nil { return "请选择导出文件夹。" }
        return nil
    }

    private func validatedEdge(_ text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), (1...100_000).contains(value) else { return nil }
        return value
    }
    func conversionSettings() -> ConversionSettings {
        var settings = ConversionSettings()
        settings.format = format; settings.maximumBytes = maximumBytes; settings.allowResize = allowResize
        settings.maximumLongestEdge = maximumEdgeEnabled ? validatedEdge(maximumEdge) : nil
        settings.minimumLongestEdge = minimumEdgeEnabled ? validatedEdge(minimumEdge) : nil
        settings.minimumQuality = minimumQuality; settings.webPMode = webPMode
        settings.keepMetadata = format.supportsMetadata && keepMetadata
        settings.flattenTransparency = !format.supportsTransparency || flattenTransparency
        settings.destination = destination; settings.customDirectory = customDirectory
        return settings
    }

    var limitSummary: String {
        guard limitEnabled else { return "不限制体积" }
        guard let maximumBytes else { return "体积上限无效" }
        let size = maximumBytes < 1_000 ? "\(maximumBytes) B" : ByteSize.display(maximumBytes)
        return "每张 ≤ \(size)"
    }

    /// Compact cap used by the settings tab subtitle ("PNG · 500 KB").
    var capSummary: String {
        guard limitEnabled else { return "不限体积" }
        guard let maximumBytes else { return "上限无效" }
        return maximumBytes < 1_000 ? "\(maximumBytes) B" : ByteSize.display(maximumBytes)
    }

    /// What the size policy does, as the tab subtitle and footer line show it.
    var sizeStrategySummary: String {
        var parts: [String] = []
        if maximumEdgeEnabled, let value = validatedEdge(maximumEdge) { parts.append("≤ \(value) px") }
        if minimumEdgeEnabled, let value = validatedEdge(minimumEdge) { parts.append("≥ \(value) px") }
        if parts.isEmpty { return limitEnabled && allowResize ? "自动缩小" : "保持尺寸" }
        return parts.joined(separator: " / ")
    }

    var exportSummary: String {
        switch destination {
        case .convertedFolder: return "Converted"
        case .besideOriginal: return "原图目录"
        case .customFolder: return "自选文件夹"
        }
    }

    /// "JPG（有损）· 每张 ≤ 500 KB · 自动缩小" — the footer's settings line.
    var settingsLine: String {
        let formatPart = format == .webp ? "\(format.rawValue)（\(webPMode.rawValue)）" : format.rawValue
        let capPart = limitEnabled ? "每张 ≤ \(capSummary)" : "不限体积"
        return "\(formatPart) · \(capPart) · \(sizeStrategySummary)"
    }

    var destinationSummary: String {
        switch destination {
        case .convertedFolder: return "每个原图目录下新建 Converted 文件夹"
        case .besideOriginal: return "输出与原图放在同一目录，重名加编号"
        case .customFolder: return customDirectory?.path ?? "尚未选择文件夹"
        }
    }

    var progressSummary: String {
        if isImporting { return importTotal == 0 ? "正在读取所选图片列表…" : "正在读取图片 \(importCompleted) / \(importTotal)" }
        if isConverting {
            if cancelRequested { return "正在取消 · 已处理 \(processedCount) / \(batchTotal)" }
            return "正在转换 \(min(processedCount + 1, batchTotal)) / \(batchTotal) 张"
        }
        return batchSummary ?? (selectedCount == 0 ? "等待添加或选择图片" : "已选 \(selectedCount) 张 · \(ByteSize.display(selectedBytes))")
    }

    func select(_ id: UUID, selected: Bool) {
        guard !queueLocked, let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].selected = selected
        batchSummary = nil
    }

    func selectAll(_ selected: Bool) {
        guard !queueLocked else { return }
        for index in items.indices { items[index].selected = selected }
        batchSummary = nil
    }

    func remove(_ id: UUID) {
        guard !queueLocked, let item = items.first(where: { $0.id == id }) else { return }
        knownURLs.remove(item.info.url.standardizedFileURL)
        items.removeAll { $0.id == id }
        batchSummary = nil
    }

    func clearQueue() {
        guard !queueLocked else { return }
        items.removeAll()
        knownURLs.removeAll()
        importIssues.removeAll()
        batchSummary = nil
        batchStatistics = nil
    }

    func dismissImportIssues() { importIssues.removeAll() }

    func chooseImages() {
        guard !queueLocked else { return }
        let panel = NSOpenPanel()
        panel.title = "添加图片"
        panel.message = "可选择多张图片；不会扫描文件夹。"
        panel.prompt = "添加图片"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        let extensions = ["heic", "heif", "jpg", "jpeg", "png", "webp", "tif", "tiff", "bmp", "gif", "avif", "ico"]
        panel.allowedContentTypes = [.image] + extensions.compactMap { UTType(filenameExtension: $0) }
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor [weak self] in self?.importImages(urls) }
        }
    }

    func chooseImportFolder() {
        guard !queueLocked else { return }
        let panel = NSOpenPanel()
        panel.title = "添加文件夹中的图片"
        panel.message = "只读取图片列表，不会移动、删除或修改原图。转换须另点开始；跳过隐藏文件、符号链接和 Converted 目录。"
        panel.prompt = "添加图片"
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        let recursive = NSButton(checkboxWithTitle: "包含子目录", target: nil, action: nil)
        recursive.state = includeSubdirectories ? .on : .off
        panel.accessoryView = recursive
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls, include = recursive.state == .on
            Task { @MainActor [weak self] in
                self?.includeSubdirectories = include
                self?.importFolders(urls, recursive: include)
            }
        }
    }
    func importFolders(_ roots: [URL], recursive: Bool) {
        guard !queueLocked else { return }
        beginImport(total: 0)
        let excluded = destination == .customFolder ? customDirectory : nil
        importTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let urls = try FolderImport.images(in: roots, recursive: recursive, excluding: excluded)
                try Task.checkCancellation()
                await self?.finishFolderDiscovery(urls)
            } catch {
                if !(error is CancellationError) { await self?.recordImportIssue(filename: "所选文件夹", message: error.localizedDescription) }
                await self?.finishImport()
            }
        }
    }
    private func finishFolderDiscovery(_ urls: [URL]) {
        if urls.isEmpty { recordImportIssue(filename: "所选文件夹", message: "没有找到支持的图片文件。") }
        inspectInBackground(urls)
    }

    func chooseDirectory() {
        guard !isConverting else { return }
        let panel = NSOpenPanel()
        panel.title = "选择导出文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = customDirectory
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.isConverting else { return }
                self.customDirectory = url
                self.destination = .customFolder
            }
        }
    }

    func importImages(_ urls: [URL]) {
        guard !queueLocked else { return }
        beginImport(total: urls.count)
        inspectInBackground(urls)
    }

    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !queueLocked else { return false }
        let providers = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !providers.isEmpty else { return false }
        beginImport(total: providers.count)
        Task { [weak self] in
            var urls: [URL] = []
            for provider in providers {
                do {
                    urls.append(try await Self.fileURL(from: provider))
                } catch {
                    self?.recordImportIssue(filename: "拖入的文件", message: error.localizedDescription)
                }
            }
            self?.inspectInBackground(urls)
        }
        return true
    }

    private static func fileURL(from provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                if let error { continuation.resume(throwing: error); return }
                let url: URL?
                if let value = item as? URL { url = value }
                else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let text = item as? String { url = URL(string: text) }
                else { url = nil }
                guard let url, url.isFileURL else {
                    continuation.resume(throwing: ConversionError.cannotRead("请拖入本地图片文件。"))
                    return
                }
                continuation.resume(returning: url)
            }
        }
    }

    private func beginImport(total: Int) {
        isImporting = true
        importCompleted = 0
        importTotal = total
        batchSummary = nil
    }

    private func inspectInBackground(_ urls: [URL]) {
        var unique: [URL] = []
        for original in urls {
            let url = original.standardizedFileURL
            if knownURLs.insert(url).inserted { unique.append(url) }
        }
        importTotal = unique.count
        importTask = Task.detached(priority: .userInitiated) { [weak self] in
            for url in unique {
                do {
                    try Task.checkCancellation()
                    guard url.isFileURL else { throw ConversionError.cannotRead("仅支持本地图片文件。") }
                    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
                    guard values.isRegularFile == true, values.isDirectory != true else {
                        throw ConversionError.cannotRead("请选择图片文件，不会自动扫描文件夹。")
                    }
                    let info = try ConversionEngine.inspect(url)
                    await self?.appendInspected(info)
                } catch {
                    if error is CancellationError || Task.isCancelled { break }
                    await self?.failInspection(url, message: error.localizedDescription)
                }
                await self?.advanceImport()
            }
            await self?.finishImport()
        }
    }

    private func appendInspected(_ info: ImageInfo) { items.append(QueueItem(info: info)) }

    private func recordImportIssue(filename: String, message: String) {
        importIssues.append(ImportIssue(filename: filename, message: message))
    }

    private func failInspection(_ url: URL, message: String) {
        knownURLs.remove(url.standardizedFileURL)
        recordImportIssue(filename: url.lastPathComponent, message: message)
    }

    private func advanceImport() { importCompleted += 1 }
    private func finishImport() { isImporting = false; importTask = nil }

    func startConversion() {
        guard canStart else { return }
        runConversion(items.filter(\.selected))
    }
    func retryFailures() {
        guard canRetryFailures else { return }
        runConversion(items.filter { $0.status == .failed })
    }
    private func runConversion(_ targets: [QueueItem]) {
        let settings = conversionSettings()
        let inputs = targets.map { ConversionInput(id: $0.id, source: $0.info.url) }
        let ids = Set(inputs.map(\.id))
        for index in items.indices where ids.contains(items[index].id) {
            items[index].status = .waiting
            items[index].error = nil
            items[index].result = nil
        }
        isConverting = true
        cancelRequested = false
        processedCount = 0
        batchTotal = inputs.count
        batchSucceeded = 0
        batchFailed = 0
        batchSummary = nil
        batchStatistics = nil
        currentBatchOriginalBytes = 0; currentBatchOutputBytes = 0; currentBatchResized = 0
        flushSettings()
        let snapshot = settings
        // 直接持有底层任务，取消会传入核心的同步编码循环。
        conversionTask = Task.detached(priority: .userInitiated) { [weak self] in
            var cancelled = false
            for input in inputs {
                if Task.isCancelled { cancelled = true; break }
                await self?.markConverting(input.id)
                do {
                    try Task.checkCancellation()
                    let result = try ConversionEngine.convert(input.source, settings: snapshot)
                    // 取消瞬间已写出的成功结果仍保留并可在 Finder 中显示。
                    await self?.recordSuccess(input.id, result: result)
                } catch {
                    if error is CancellationError || Task.isCancelled { cancelled = true; break }
                    await self?.recordFailure(input.id, message: error.localizedDescription)
                }
            }
            await self?.finishConversion(cancelled: cancelled || Task.isCancelled, inputs: inputs)
        }
    }

    func cancelConversion() {
        guard isConverting, !cancelRequested else { return }
        cancelRequested = true
        conversionTask?.cancel()
    }

    /// Await cancellation cleanup before the process exits, so no half-written output remains.
    func stopBeforeQuit() async {
        flushSettings()
        let task = conversionTask
        cancelConversion()
        if let task { await task.value }
        let reading = importTask
        importTask?.cancel()
        if let reading { await reading.value }
    }

    private func markConverting(_ id: UUID) {
        if let index = items.firstIndex(where: { $0.id == id }) { items[index].status = .converting }
    }

    private func recordSuccess(_ id: UUID, result: ConversionResult) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].status = .succeeded
            items[index].result = result
        }
        completedOutputs.append(result.output)
        currentBatchOriginalBytes += result.originalByteCount
        currentBatchOutputBytes += result.byteCount
        if result.width < result.originalWidth || result.height < result.originalHeight { currentBatchResized += 1 }
        batchSucceeded += 1
        processedCount += 1
    }

    private func recordFailure(_ id: UUID, message: String) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].status = .failed
            items[index].error = message
        }
        batchFailed += 1
        processedCount += 1
    }

    private func finishConversion(cancelled: Bool, inputs: [ConversionInput]) {
        if cancelled {
            let ids = Set(inputs.map(\.id))
            for index in items.indices where ids.contains(items[index].id) {
                if items[index].status == .waiting || items[index].status == .converting {
                    items[index].status = .cancelled
                }
            }
        }
        let remaining = batchTotal - processedCount
        batchSummary = "\(cancelled ? "已取消" : "转换完成") · 成功 \(batchSucceeded) 张"
            + (batchFailed > 0 ? "，失败 \(batchFailed) 张" : "")
            + (cancelled && remaining > 0 ? "，取消 \(remaining) 张" : "")
        batchStatistics = BatchStatistics(succeeded: batchSucceeded, failed: batchFailed,
                                          cancelled: cancelled ? remaining : 0,
                                          originalBytes: currentBatchOriginalBytes, outputBytes: currentBatchOutputBytes,
                                          resized: currentBatchResized)
        isConverting = false
        cancelRequested = false
        conversionTask = nil
    }

    func revealOutputs() {
        guard !isConverting, !completedOutputs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(completedOutputs)
    }

    func reveal(_ output: URL) { NSWorkspace.shared.activateFileViewerSelecting([output]) }
}
