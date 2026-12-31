import SwiftUI

/// Owns the menu bar item and its panel. This is AppKit because SwiftUI's MenuBarExtra can't be closed from code.
@main @MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let shared = AppDelegate()
    private static let escapeKeyCode: UInt16 = 53

    private let monitor = Monitor()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var lastClosed = Date.distantPast

    static func main() {
        NSApplication.shared.delegate = shared
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpPopover()
        setUpStatusItem()
        updateStatusItem()
        monitor.start()
    }

    private func setUpPopover() {
        let content = NSHostingController(rootView: Panel(monitor: monitor) { [weak self] url in self?.open(url) })
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        // A transient popover would swallow the first click on a link, so the app closes it itself.
        popover.behavior = .applicationDefined
        popover.delegate = self
        popover.hasFullSizeContent = true

        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.popover.close()
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKeyCode else { return event }
            self?.popover.close()
            return nil
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationActivated),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.sendAction(on: .leftMouseDown)
        item.button?.imagePosition = .imageLeading
        statusItem = item
    }

    /// Runs again whenever one of the values it reads changes.
    private func updateStatusItem() {
        withObservationTracking {
            let count = monitor.waitingCount
            let isConnected = monitor.connectionError == nil
            statusItem?.button?.image = statusIcon
            statusItem?.button?.title = count > 0 ? " \(count)" : ""
            statusItem?.button?.setAccessibilityLabel(
                isConnected ? "Pawproval, \(count) waiting" : "Pawproval, not connected")
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateStatusItem() }
        }
    }

    private var statusIcon: NSImage {
        if monitor.connectionError != nil { return PawIcon.disconnected }
        if monitor.waitingCount > 0 { return PawIcon.waiting }
        if monitor.updater.availableVersion != nil { return PawIcon.updateAvailable }
        return PawIcon.idle
    }

    @objc private func togglePopover() {
        guard !popover.isShown, let button = statusItem?.button else { return popover.close() }
        // The click that closed the panel arrives here too and must not open it again.
        guard Date.now.timeIntervalSince(lastClosed) > 0.2 else { return }
        monitor.refreshSettings()
        // An inactive app doesn't receive the Escape key.
        NSApplication.shared.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverWillClose(_ notification: Notification) { lastClosed = .now }

    @objc private func applicationActivated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app != .current { popover.close() }
    }

    private func open(_ url: URL) {
        popover.close()
        NSWorkspace.shared.open(url)
    }
}
