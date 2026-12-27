import AppKit
import SwiftUI

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var stopping = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if stopping { return .terminateLater }
        model?.flushSettings()
        guard let model, model.queueLocked else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "正在处理图片，确认退出？"
        alert.informativeText = "退出会取消剩余任务。已完成的图片会保留，原文件不会修改。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "取消任务并退出")
        alert.addButton(withTitle: "继续处理")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        stopping = true
        Task { @MainActor in
            await model.stopBeforeQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
@MainActor
struct ImageShiftApp: App {
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var applicationDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("ImageShift · 图片转换", id: "main") {
            ContentView(model: model)
                .onAppear { applicationDelegate.model = model }
        }
        .defaultSize(width: 1184, height: 800)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
