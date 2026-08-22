import AppKit
import SwiftUI

/// A translucent dropdown panel anchored under the menu-bar item. Unlike
/// NSPopover (which paints an opaque bubble), this hosts the SwiftUI content in
/// a real behind-window NSVisualEffectView, so it's genuine frosted glass that
/// blurs the desktop/apps behind it and adapts to light/dark.
final class MenuPanelController: NSObject, NSWindowDelegate {

    private let panel: NSPanel
    private weak var statusItem: NSStatusItem?
    private var globalMonitor: Any?
    private let panelSize = NSSize(width: 320, height: 480)

    init<Content: View>(statusItem: NSStatusItem, rootView: Content) {
        self.statusItem = statusItem
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false
        )
        super.init()

        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: panelSize))
        effect.autoresizingMask = [.width, .height]
        effect.material = .popover          // vibrant, theme-adaptive
        effect.blendingMode = .behindWindow // blur what's actually behind the window
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 16
        effect.layer?.masksToBounds = true

        let host = NSHostingView(rootView: rootView)
        host.frame = effect.bounds
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)

        panel.contentView = effect
    }

    var isShown: Bool { panel.isVisible }

    func toggle() { isShown ? hide() : show() }

    func show() {
        guard let button = statusItem?.button, let buttonWindow = button.window else { return }
        let inWindow = button.convert(button.bounds, to: nil)
        let onScreen = buttonWindow.convertToScreen(inWindow)

        var x = onScreen.midX - panelSize.width / 2
        let y = onScreen.minY - panelSize.height - 6
        if let vf = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame {
            x = min(max(vf.minX + 8, x), vf.maxX - panelSize.width - 8)
        }
        panel.setFrame(NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height), display: true)

        // Non-activating: show without stealing focus from the user's app, so
        // dictation still types where their cursor is even with the panel open.
        panel.orderFrontRegardless()
        statusItem?.button?.highlight(true)
        addOutsideClickMonitor()
    }

    func hide() {
        removeOutsideClickMonitor()
        statusItem?.button?.highlight(false)
        panel.orderOut(nil)
    }

    private func addOutsideClickMonitor() {
        removeOutsideClickMonitor()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hide()
        }
    }

    private func removeOutsideClickMonitor() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
    }
}
