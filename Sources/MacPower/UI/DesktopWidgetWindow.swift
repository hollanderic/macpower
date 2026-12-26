import AppKit
import SwiftUI

/// Custom borderless vibrant macOS window capable of acting as a pinned Desktop Widget,
/// a normal window, or an always-on-top Floating HUD while still accepting key focus for search & hover.
public final class DesktopWidgetWindow: NSWindow {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }
}

@MainActor
public final class DesktopWidgetWindowController: NSObject, NSWindowDelegate {
    public let window: DesktopWidgetWindow
    private let vm: PowerMonitorViewModel

    private static let compactSize = NSSize(width: 420, height: 390)
    private static let expandedSize = NSSize(width: 920, height: 740)

    public init(vm: PowerMonitorViewModel) {
        self.vm = vm
        let initialSize = vm.isExpanded ? Self.expandedSize : Self.compactSize

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultOrigin = NSPoint(
            x: screenFrame.maxX - initialSize.width - 28,
            y: screenFrame.maxY - initialSize.height - 28
        )

        let win = DesktopWidgetWindow(
            contentRect: NSRect(origin: defaultOrigin, size: initialSize),
            styleMask: [.borderless, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.isMovableByWindowBackground = true
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.minSize = Self.compactSize
        win.setFrameAutosaveName("MacPowerDesktopWidgetFrame")

        // Translucent macOS desktop widget vibrancy backing
        let visualEffect = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialSize))
        visualEffect.autoresizingMask = [.width, .height]
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 18
        visualEffect.layer?.cornerCurve = .continuous
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 1.0
        visualEffect.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        let hosting = NSHostingView(rootView: WidgetRootView(vm: vm))
        hosting.frame = visualEffect.bounds
        hosting.autoresizingMask = [.width, .height]
        visualEffect.addSubview(hosting)

        win.contentView = visualEffect
        self.window = win
        super.init()
        win.delegate = self

        applyPinMode(vm.pinMode)
        applySizeForLayout(expanded: vm.isExpanded, animated: false)

        vm.onPinModeChanged = { [weak self] mode in
            self?.applyPinMode(mode)
        }
        vm.onLayoutModeChanged = { [weak self] expanded in
            self?.applySizeForLayout(expanded: expanded, animated: true)
        }
    }

    public func show() {
        window.makeKeyAndOrderFront(nil)
        if vm.pinMode != .desktopWidget {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    public func applyPinMode(_ mode: WindowPinMode) {
        switch mode {
        case .desktopWidget:
            // Sits right above desktop icons like a native desktop widget, across all Spaces
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            window.level = NSWindow.Level(rawValue: desktopLevel)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        case .normalWindow:
            window.level = .normal
            window.collectionBehavior = [.managed, .participatesInCycle]
        case .floatingHUD:
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
        window.orderFrontRegardless()
    }

    public func applySizeForLayout(expanded: Bool, animated: Bool) {
        let targetSize = expanded ? Self.expandedSize : Self.compactSize
        window.minSize = expanded ? NSSize(width: 760, height: 560) : Self.compactSize

        var frame = window.frame
        // Anchor top-right corner so expanding/collapsing near right desktop edge stays cleanly on screen
        let topRightX = frame.maxX
        let topY = frame.maxY
        frame.size = targetSize
        frame.origin.x = topRightX - targetSize.width
        frame.origin.y = topY - targetSize.height

        if let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            frame.origin.x = max(screen.minX + 12, min(frame.origin.x, screen.maxX - frame.width - 12))
            frame.origin.y = max(screen.minY + 12, min(frame.origin.y, screen.maxY - frame.height - 12))
        }

        window.setFrame(frame, display: true, animate: animated)
    }
}
