import AppKit
import Darwin
import SwiftUI

@main
struct Lc0TrainingApp: App {
    @NSApplicationDelegateAdaptor(TrainingAppDelegate.self) private var delegate

    var body: some Scene {
        Window("Lc0 Training", id: "training") {
            Dashboard(model: delegate.model, systemMonitor: delegate.systemMonitor)
                .frame(minWidth: 650, minHeight: 530)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1130, height: 720)
    }
}

@MainActor
final class TrainingAppDelegate: NSObject, NSApplicationDelegate {
    let model = TrainingModel()
    let systemMonitor = SystemMonitor()

    func applicationWillFinishLaunching(_ notification: Notification) {
        umask(0o077)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isActive else { return .terminateNow }
        model.stopForQuit { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
