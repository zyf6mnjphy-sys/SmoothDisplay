import SwiftUI
import AppKit
import Combine
import SmoothDisplayCore

@main
struct SmoothDisplayLauncher {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--list") || args.contains("--set") || args.contains("--help") || args.contains("-h") {
            let code = runCLI(args: args)
            exit(code)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard !ToolHubBridge.hasEarlierInstance(of: "com.local.SmoothDisplay") else { return }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    @MainActor
    private static func runCLI(args: [String]) -> Int32 {
        if args.contains("--help") || args.contains("-h") {
            print("""
            SmoothDisplay - macOS HiDPI & Smooth Resolution Switcher
            Usage:
              SmoothDisplay                 Launch menu bar app
              SmoothDisplay --list          List connected displays and HiDPI status
              SmoothDisplay --set WxH       Switch main display to logical WxH (prefers HiDPI & current Hz)
              SmoothDisplay --set WxH@Hz    Switch main display to logical WxH at specified refresh rate
            """)
            return 0
        }

        let manager = DisplayManager()
        if args.contains("--list") {
            for d in manager.displays {
                print("[\(d.id)] \(d.name) (Vendor: 0x\(d.vendorHex), Product: 0x\(d.productHex))")
                print("  Current: \(d.currentWidth)×\(d.currentHeight) (\(d.currentPixelWidth)×\(d.currentPixelHeight) \(d.currentIsHiDPI ? "HiDPI" : "LoDPI")) @ \(String(format: "%.2f", d.currentRefreshRate))Hz")
                print("  Native:  \(d.nativePixelWidth)×\(d.nativePixelHeight) | Modes: \(d.hidpiCount) HiDPI, \(d.lodpiCount) LoDPI")
                print("  Override: \(d.hidpiOverrideStatus.summaryText)")
            }
            return 0
        }

        if let idx = args.firstIndex(of: "--set"), idx + 1 < args.count {
            let spec = args[idx + 1]
            let parts = spec.split(separator: "@")
            let dims = parts[0].lowercased().split(separator: "x")
            guard dims.count == 2,
                  let w = Int(dims[0]),
                  let h = Int(dims[1]),
                  let display = manager.selectedDisplay else {
                fputs("Invalid resolution format. Expected WxH or WxH@Hz (e.g. 1920x1080@144)\n", stderr)
                return 1
            }
            let hz: Double? = parts.count > 1 ? Double(parts[1]) : nil
            let preferHiDPI = !args.contains("--lodpi")
            guard let option = display.resolutions.first(where: { $0.width == w && $0.height == h && $0.isHiDPI == preferHiDPI })
                    ?? display.resolutions.first(where: { $0.width == w && $0.height == h }) else {
                fputs("Resolution \(w)x\(h) not found on \(display.name).\n", stderr)
                return 1
            }
            let ok = manager.applyResolution(displayID: display.id, option: option, preferredRefreshRate: hz, recordUndo: false)
            if ok {
                print("Switched \(display.name) to \(option.label) (\(option.isHiDPI ? "HiDPI" : "LoDPI"))")
                return 0
            } else {
                fputs("Failed to switch display mode.\n", stderr)
                return 1
            }
        }

        return 0
    }
}

/// Borderless keyable NSPanel matching SwiftDown / XStats menu bar panel architecture:
/// auto-fits exact SwiftUI content height (no scrollbars) and re-anchors reliably across resolution switches.
final class MenuBarPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var externalAnchorRect: NSRect?
    private var externalAnchorScreen: (id: CGDirectDisplayID, frame: NSRect)?
    private var hubBridge: ToolHubBridge?
    private var panel: MenuBarPanel!
    private var hostingView: NSHostingView<PopoverContentView>!
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?

    let displayManager = DisplayManager()
    let virtualDisplayManager = VirtualDisplayManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupPanel()
        bindStatusAndReanchor()
        setupEventMonitors()
        let hubBridge = ToolHubBridge(
            tool: "smoothdisplay",
            onMergedMode: { [weak self] in self?.setMergedMode($0) },
            onRequestStatus: { [weak self] in self?.publishHubStatus() },
            onCommand: { [weak self] in self?.handleHubCommand($0, anchorRect: $1) }
        )
        self.hubBridge = hubBridge
        hubBridge.start()
        MacUpdater.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hubBridge?.stop()
        virtualDisplayManager.destroyAll()
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    private func setupStatusItem() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = statusItem
        guard let button = statusItem.button else { return }

        if let image = NSImage(systemSymbolName: "display", accessibilityDescription: "SmoothDisplay") {
            image.isTemplate = true
            button.image = image
        }
        button.action = #selector(togglePanel(_:))
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusItemTitle()
    }

    private func setMergedMode(_ merged: Bool) {
        if merged, let statusItem {
            closePanel()
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        } else if !merged, statusItem == nil {
            closePanel()
            setupStatusItem()
        }
    }

    private func publishHubStatus() {
        let display = displayManager.selectedDisplay
        hubBridge?.publish([
            "displayName": display?.name ?? "",
            "resolution": display.map { "\($0.currentWidth)×\($0.currentHeight)" } ?? "",
            "refreshRate": Int((display?.currentRefreshRate ?? 0).rounded()),
            "isHiDPI": display?.currentIsHiDPI ?? false,
            "displayCount": displayManager.displays.count,
            "virtualCount": virtualDisplayManager.activeDisplays.count
        ])
    }

    private func handleHubCommand(_ action: String, anchorRect: NSRect?) {
        switch action {
        case "openPanel":
            if let anchorRect {
                showPanel(anchorRect: anchorRect, onBackToHub: { [weak self] in
                    self?.closePanel()
                    self?.hubBridge?.returnToHub()
                })
            }
        case "closePanel": closePanel()
        case "refresh": displayManager.refreshDisplays()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }

    private func setupPanel() {
        let rootView = PopoverContentView(
            displayManager: displayManager,
            virtualDisplayManager: virtualDisplayManager,
            onLayoutChange: { [weak self] in
                self?.schedulePanelRefit()
            },
            onQuit: { NSApp.terminate(nil) }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        self.hostingView = hosting

        let fx = NSVisualEffectView()
        fx.material = .popover
        fx.state = .active
        fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.75
        fx.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        fx.addSubview(hosting)

        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: fx.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: fx.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: fx.bottomAnchor)
        ])

        hosting.layoutSubtreeIfNeeded()
        let initialSize = hosting.fittingSize

        let p = MenuBarPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.onEscape = { [weak self] in
            self?.closePanel()
        }
        p.contentView = fx
        self.panel = p
    }

    private func bindStatusAndReanchor() {
        displayManager.$displays
            .combineLatest(displayManager.$selectedDisplayID)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                guard let self else { return }
                self.publishHubStatus()
                self.updateStatusItemTitle()
                self.schedulePanelRefit()
            }
            .store(in: &cancellables)

        displayManager.$showResolutionInMenuBar
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusItemTitle()
                self?.schedulePanelRefit()
            }
            .store(in: &cancellables)

        displayManager.$pendingRevert
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.schedulePanelRefit()
            }
            .store(in: &cancellables)

        virtualDisplayManager.$activeDisplays
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.publishHubStatus()
                self?.schedulePanelRefit()
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refitAndPositionIfVisible()
                try? await Task.sleep(nanoseconds: 120_000_000)
                self.refitAndPositionIfVisible()
                try? await Task.sleep(nanoseconds: 250_000_000)
                self.refitAndPositionIfVisible()
            }
        }
    }

    private func updateStatusItemTitle() {
        guard let statusItem, let button = statusItem.button else { return }
        let summary = displayManager.menuBarSummary
        button.toolTip = summary.isEmpty ? "SmoothDisplay" : "SmoothDisplay · \(summary)"

        if displayManager.showResolutionInMenuBar {
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.title = summary.isEmpty ? "" : " \(summary)"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        } else {
            statusItem.length = NSStatusItem.squareLength
            button.imagePosition = .imageOnly
            button.title = ""
        }
    }

    private func setupEventMonitors() {
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.panel.isVisible else { return }
                self.closePanel()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53, let self, self.panel.isVisible { // Escape
                self.closePanel()
                return nil
            }
            return event
        }
    }

    private func schedulePanelRefit() {
        guard panel.isVisible else { return }
        DispatchQueue.main.async { [weak self] in
            self?.refitAndPositionIfVisible()
        }
    }

    private func refitAndPositionIfVisible() {
        guard panel.isVisible else { return }
        positionPanelUnderStatusItem()
    }

    private func positionPanelUnderStatusItem() {
        guard var buttonFrame = externalAnchorRect ?? statusItem?.button?.window?.frame else { return }
        let screen: NSScreen?
        if let anchorScreen = externalAnchorScreen,
           let current = NSScreen.screens.first(where: { screenID($0) == anchorScreen.id }) {
            // Preserve the anchor's offset from the upper-right screen corner across mode changes.
            buttonFrame.origin.x += current.frame.maxX - anchorScreen.frame.maxX
            buttonFrame.origin.y += current.frame.maxY - anchorScreen.frame.maxY
            screen = current
        } else {
            screen = screenContaining(buttonFrame) ?? NSScreen.main
        }

        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let width = max(340, fitting.width)
        let height = min(max(180, fitting.height), max(240, visibleFrame.height - 16))

        var x = buttonFrame.midX - width / 2
        let minX = visibleFrame.minX + 8
        let maxX = visibleFrame.maxX - width - 8
        x = min(max(x, minX), max(minX, maxX))

        let y = max(visibleFrame.minY + 8, min(buttonFrame.minY - 5, visibleFrame.maxY) - height)

        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded()), display: true)
    }

    private func screenContaining(_ rect: NSRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) }
    }

    private func screenID(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private func showPanel(anchorRect: NSRect? = nil, onBackToHub: (() -> Void)? = nil) {
        // The hosting view is reused, so replace the navigation action on every opening.
        hostingView.rootView.onBackToHub = onBackToHub
        externalAnchorRect = anchorRect
        externalAnchorScreen = nil
        if let anchorRect, let screen = screenContaining(anchorRect), let id = screenID(screen) {
            externalAnchorScreen = (id, screen.frame)
        }
        displayManager.refreshDisplays()
        positionPanelUnderStatusItem()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        // Re-check once after first SwiftUI layout pass
        DispatchQueue.main.async { [weak self] in
            self?.refitAndPositionIfVisible()
        }
    }

    private func closePanel() {
        panel.orderOut(nil)
        externalAnchorRect = nil
        externalAnchorScreen = nil
    }

    @objc private func togglePanel(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }

        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            closePanel()
            showQuickContextMenu(from: button)
            return
        }

        if panel.isVisible {
            closePanel()
        } else {
            showPanel()
        }
    }

    private func showQuickContextMenu(from button: NSStatusBarButton) {
        guard let statusItem else { return }
        let menu = NSMenu()
        if let d = displayManager.selectedDisplay {
            let header = NSMenuItem(title: "\(d.name) · \(d.currentWidth)×\(d.currentHeight)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())

            for fav in displayManager.favorites {
                if let match = d.resolutions.first(where: { $0.width == fav.width && $0.height == fav.height && $0.isHiDPI == fav.isHiDPI })
                    ?? d.resolutions.first(where: { $0.width == fav.width && $0.height == fav.height && d.isNativeResolution($0) }) {
                    let suffix = match.isHiDPI ? "  HiDPI" : (d.isNativeResolution(match) ? "  原生 100%" : "")
                    let title = "\(match.label)\(suffix)"
                    let item = NSMenuItem(title: title, action: #selector(selectQuickResolution(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = match
                    if match.width == d.currentWidth && match.height == d.currentHeight && match.isHiDPI == d.currentIsHiDPI {
                        item.state = .on
                    }
                    menu.addItem(item)
                }
            }
            menu.addItem(.separator())
        }

        let refreshItem = NSMenuItem(title: "刷新显示器列表", action: #selector(refreshAction), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        menu.addItem(MacUpdater.shared.menuItem())

        let quitItem = NSMenuItem(title: "退出 SmoothDisplay", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectQuickResolution(_ sender: NSMenuItem) {
        guard let option = sender.representedObject as? ResolutionOption,
              let display = displayManager.selectedDisplay else { return }
        displayManager.applyResolution(displayID: display.id, option: option)
    }

    @objc private func refreshAction() {
        displayManager.refreshDisplays()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
