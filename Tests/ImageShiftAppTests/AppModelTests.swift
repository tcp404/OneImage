import XCTest
import AppKit
import SwiftUI
import ImageIO
import ImageShiftCore
@testable import ImageShift

@MainActor
final class AppModelTests: XCTestCase {
    private func fixture(in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = NSImage(size: NSSize(width: 96, height: 64), flipped: false) { rect in
            NSColor.systemBlue.setFill(); rect.fill(); return true
        }
        var rect = NSRect(x: 0, y: 0, width: 96, height: 64)
        let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
        let url = directory.appendingPathComponent("image.png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
    private func waitUntil(_ predicate: @escaping @MainActor () -> Bool) async throws {
        let start = ContinuousClock.now
        while !predicate() {
            if ContinuousClock.now - start > .seconds(20) { XCTFail("Operation did not finish"); return }
            await Task.yield()
        }
    }
    func testDefaultCollapsedAndSettingsPreserved() {
        let model = AppModel(store: nil, probeCapabilities: false)
        XCTAssertFalse(model.settingsPresented)
        model.format = .webp
        model.sizePreset = .custom
        model.customSize = "1.5"
        model.sizeUnit = .mb
        model.settingsPresented = true
        model.settingsPresented = false
        XCTAssertEqual(model.maximumBytes, 1_500_000)
        XCTAssertEqual(model.format, .webp)
        XCTAssertEqual(model.limitSummary, "每张 ≤ 1.50 MB")
    }
    func testCustomSizeValidation() {
        let model = AppModel(store: nil, probeCapabilities: false)
        model.sizePreset = .custom
        for value in ["", "0", "-1", "nan", "inf", "1e100", "0.0001"] {
            model.customSize = value
            XCTAssertNotNil(model.sizeError, value)
            XCTAssertFalse(model.canStart)
        }
        model.customSize = "0.001"
        XCTAssertEqual(model.maximumBytes, 1)
        XCTAssertNil(model.sizeError)
        model.limitEnabled = false
        XCTAssertNil(model.maximumBytes)
        XCTAssertNil(model.sizeError)
    }
    func testImportDedupeConvertAndQueueProtection() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftModel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = try fixture(in: directory)
        let original = try Data(contentsOf: input)
        let model = AppModel(store: nil, probeCapabilities: false)
        model.importImages([input, input])
        XCTAssertTrue(model.isImporting)
        XCTAssertFalse(model.canStart)
        try await waitUntil { !model.isImporting }
        XCTAssertEqual(model.items.count, 1)
        XCTAssertTrue(model.canStart)
        model.startConversion()
        XCTAssertTrue(model.isConverting)
        model.clearQueue()
        XCTAssertEqual(model.items.count, 1)
        try await waitUntil { !model.isConverting }
        XCTAssertEqual(model.items.first?.status, .succeeded)
        XCTAssertEqual(model.completedOutputs.count, 1)
        XCTAssertEqual(try Data(contentsOf: input), original)
        model.startConversion()
        try await waitUntil { !model.isConverting }
        XCTAssertEqual(model.completedOutputs.count, 2)
        XCTAssertEqual(Set(model.completedOutputs).count, 2)
    }
    func testImportErrorAndCancelState() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftModel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = try fixture(in: directory)
        let invalid = directory.appendingPathComponent("invalid.heic")
        try Data("invalid".utf8).write(to: invalid)
        let model = AppModel(store: nil, probeCapabilities: false)
        model.importImages([input, invalid])
        try await waitUntil { !model.isImporting }
        XCTAssertEqual(model.items.count, 1)
        XCTAssertEqual(model.importIssues.count, 1)
        model.startConversion()
        model.cancelConversion()
        try await waitUntil { !model.isConverting }
        XCTAssertTrue(model.batchSummary?.contains("已取消") == true)
        XCTAssertNotEqual(model.items.first?.status, .converting)
    }
    func testHiddenInvalidLimitAndFailureState() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftModel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = try fixture(in: directory)
        let model = AppModel(store: nil, probeCapabilities: false)
        model.importImages([input])
        try await waitUntil { !model.isImporting }
        model.sizePreset = .custom
        model.customSize = "0"
        model.settingsPresented = false
        XCTAssertFalse(model.canStart)
        XCTAssertNotNil(model.settingsError)
        model.customSize = "0.001"
        model.allowResize = false
        model.startConversion()
        try await waitUntil { !model.isConverting }
        XCTAssertEqual(model.items.first?.status, .failed)
        XCTAssertNotNil(model.items.first?.error)
        XCTAssertTrue(model.completedOutputs.isEmpty)
    }
    func testPersistenceAndPresetLifecycleNoQueueStored() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftPersistence-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = try fixture(in: directory)
        let store = SettingsStore(url: directory.appendingPathComponent("settings.json"))
        let model = AppModel(store: store, probeCapabilities: false)
        model.format = .webp; model.webPMode = .lossless
        model.minimumEdgeEnabled = true; model.minimumEdge = "80"
        model.maximumEdgeEnabled = true; model.maximumEdge = "1000"
        model.importImages([input])
        try await waitUntil { !model.isImporting }
        model.savePreset(named: "截图无损")
        model.flushSettings()
        let reloaded = AppModel(store: store, probeCapabilities: false)
        XCTAssertEqual(reloaded.format, .webp)
        XCTAssertEqual(reloaded.webPMode, .lossless)
        XCTAssertEqual(reloaded.minimumEdge, "80")
        XCTAssertEqual(reloaded.presets.count, 1)
        XCTAssertTrue(reloaded.items.isEmpty)
        let json = try String(contentsOf: store.url)
        XCTAssertFalse(json.contains("image.png"))
        XCTAssertFalse(json.contains("thumbnail"))
        reloaded.format = .jpeg
        reloaded.applyPreset(reloaded.presets[0])
        XCTAssertEqual(reloaded.format, .webp)
        reloaded.resetSettings()
        XCTAssertEqual(reloaded.format, .png)
        XCTAssertEqual(reloaded.presets.count, 1)
        reloaded.deletePreset(reloaded.presets[0].id)
        XCTAssertTrue(try store.load()!.presets.isEmpty)
    }
    func testCorruptSettingsDoNotGetSilentlyOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftPersistence-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SettingsStore(url: directory.appendingPathComponent("settings.json"))
        let broken = Data("invalid-json".utf8)
        try broken.write(to: store.url)
        let model = AppModel(store: store, probeCapabilities: false)
        XCTAssertNotNil(model.persistenceError)
        model.format = .jpeg; model.flushSettings()
        XCTAssertEqual(try Data(contentsOf: store.url), broken)
        model.resetSettings()
        XCTAssertNil(model.persistenceError)
        XCTAssertEqual(try store.load()?.settings.format, .png)
    }
    func testRetryOnlyFailedAndStatisticsDoNotDoubleCount() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftRetry-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try fixture(in: directory)
        let second = directory.appendingPathComponent("second.png")
        try FileManager.default.copyItem(at: first, to: second)
        let model = AppModel(store: nil, probeCapabilities: false)
        model.importImages([first, second])
        try await waitUntil { !model.isImporting }
        // Make one input unreadable after import; preserve the other as a completed output.
        let secondData = try Data(contentsOf: second)
        try Data("corrupt".utf8).write(to: second)
        model.startConversion()
        try await waitUntil { !model.isConverting }
        XCTAssertEqual(model.failedCount, 1)
        XCTAssertEqual(model.batchStatistics?.succeeded, 1)
        let previousOutput = model.completedOutputs[0]
        let previousBytes = try Data(contentsOf: previousOutput)
        try secondData.write(to: second)
        model.retryFailures()
        try await waitUntil { !model.isConverting }
        XCTAssertEqual(model.failedCount, 0)
        XCTAssertEqual(model.batchTotal, 1)
        XCTAssertEqual(model.completedOutputs.count, 2)
        XCTAssertEqual(try Data(contentsOf: previousOutput), previousBytes)
        XCTAssertEqual(model.batchStatistics?.originalBytes, secondData.count)
        XCTAssertEqual(model.batchStatistics?.succeeded, 1)
    }
    func testFolderImportScopeAndNoFileChanges() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftFolder-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = try fixture(in: directory)
        let child = try fixture(in: directory.appendingPathComponent("child"))
        _ = try fixture(in: directory.appendingPathComponent("Converted"))
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("linked.png"), withDestinationURL: input)
        let original = try Data(contentsOf: input)
        let flat = try FolderImport.images(in: [directory], recursive: false)
        XCTAssertEqual(flat, [input])
        let recursive = try FolderImport.images(in: [directory], recursive: true)
        XCTAssertEqual(Set(recursive), Set([input, child]))
        let model = AppModel(store: nil, probeCapabilities: false)
        model.importFolders([directory], recursive: true)
        try await waitUntil { !model.isImporting }
        XCTAssertEqual(model.items.count, 2)
        XCTAssertEqual(try Data(contentsOf: input), original)
        XCTAssertTrue(model.completedOutputs.isEmpty)
    }
    func testDimensionSettingsValidationAndSizeIncreaseSummary() {
        let model = AppModel(store: nil, probeCapabilities: false)
        model.maximumEdgeEnabled = true; model.maximumEdge = "0"
        XCTAssertNotNil(model.settingsError)
        model.maximumEdge = "100"; model.minimumEdgeEnabled = true; model.minimumEdge = "200"
        XCTAssertNotNil(model.settingsError)
        model.minimumEdge = "80"
        XCTAssertNil(model.settingsError)
        XCTAssertEqual(model.conversionSettings().minimumLongestEdge, 80)
        let statistics = BatchStatistics(succeeded: 1, failed: 0, cancelled: 0, originalBytes: 1000, outputBytes: 2000, resized: 0)
        XCTAssertTrue(statistics.summary.contains("增加"))
        XCTAssertEqual(statistics.savedBytes, -1000)
    }

    func testNativeRenderingCollapsedAndSettings() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftView-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = try fixture(in: directory)
        let model = AppModel(store: nil, probeCapabilities: false)
        model.importImages([input])
        try await waitUntil { !model.isImporting }
        for open in [false, true] {
            model.settingsPresented = open
            let host = NSHostingView(rootView: ContentView(model: model))
            host.appearance = NSAppearance(named: .aqua)
            host.frame = NSRect(x: 0, y: 0, width: 800, height: 690)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)
            XCTAssertGreaterThan(host.fittingSize.height, 0)
            if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                if let data = bitmap.representation(using: .png, properties: [:]) {
                    try data.write(to: URL(fileURLWithPath: open ? "/tmp/imageshift-native-settings.png" : "/tmp/imageshift-native-main.png"))
                }
            }
        }
    }
}
