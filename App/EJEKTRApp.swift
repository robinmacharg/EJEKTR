import AppKit
import Combine
import SwiftUI

enum Prefs {
    static let popUpKey = "popUpOnEjectFailure"
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private lazy var panel = makePanel()
    private var alertObserver: AnyCancellable?

    static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Prefs.popUpKey: true])
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "eject.circle", accessibilityDescription: "EJEKTR")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        popover.behavior = .transient
        popover.contentViewController = hosting()
        model.onEjectFailure = { [weak self] in self?.showPanelForFailure() }
        // The disk has gone, so the panel has nothing left to say.
        alertObserver = model.$alertedDisk.dropFirst().removeDuplicates().filter { $0 == nil }
            .sink { [weak self] _ in self?.panel.orderOut(nil) }
    }

    private func hosting() -> NSViewController {
        let controller = NSHostingController(rootView: ContentView(model: model))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        model.alertedDisk = nil // also hides the panel
        model.refresh()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showPanelForFailure() {
        if UserDefaults.standard.bool(forKey: Prefs.popUpKey), !popover.isShown { showPanel() }
    }

    /// Opening the app again is the way in when the menu bar has no room for the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.refresh()
        showPanel()
        return false
    }

    /// A panel rather than the popover: the menu bar icon may be hidden behind the notch.
    private func showPanel() {
        panel.layoutIfNeeded()
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 16, y: screen.maxY - 16))
        }
        panel.orderFrontRegardless() // without taking focus from whatever the person is doing
    }

    func windowWillClose(_ notification: Notification) { model.alertedDisk = nil }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentViewController: hosting())
        panel.styleMask = [.titled, .closable, .nonactivatingPanel, .utilityWindow]
        panel.title = "EJEKTR"
        panel.delegate = self
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }
}
