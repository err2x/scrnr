import AppKit
import SwiftUI
import Combine
import ServiceManagement

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var confirmationPanel: NSWindow?
    private var pendingConfirmationRevert: (() -> Void)?

    private let display = DisplayManager.shared
    private let recents = RecentsStore.shared
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "display", accessibilityDescription: "scrnr")
        }
        statusItem.menu = NSMenu()
        statusItem.button?.action = #selector(showMenu)
        statusItem.button?.target = self

        if let current = display.currentMode() {
            recents.addRecent(current.resolutionKey)
        }

        rebuildMenu()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(displayChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        recents.$recentResolutionKeys
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // Rebuild menu whenever modes are refreshed async (display change, mode switch, etc.)
        display.$modes
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // Rebuild menu when canRotate flips to false (private API returned unexpected result)
        display.$canRotate
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)
    }

    @objc private func showMenu() {
        statusItem.button?.performClick(nil)
    }

    @objc private func displayChanged() {
        display.refreshModes()
        // rebuildMenu() is driven by display.$modes subscription
    }

    func rebuildMenu() {
        let menu = NSMenu()
        let modes = display.modes
        let current = display.currentMode()
        let recentModes = recents.recentResolutions(from: modes)

        // Current resolution at top if it isn't already in recents
        let currentInRecents = recentModes.contains(where: { $0.resolutionKey == current?.resolutionKey })
        if let current, !currentInRecents {
            let item = NSMenuItem(
                title: current.resolutionTitle,
                action: #selector(switchResolution(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = current.resolutionKey
            item.state = .on
            menu.addItem(item)
        }

        if !recentModes.isEmpty {
            if current != nil && !currentInRecents {
                menu.addItem(.separator())
            }

            let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            let headerAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            headerItem.attributedTitle = NSAttributedString(string: "Recently used", attributes: headerAttrs)
            headerItem.isEnabled = false
            menu.addItem(headerItem)

            for mode in recentModes {
                let item = NSMenuItem(
                    title: mode.resolutionTitle,
                    action: #selector(switchResolution(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = mode.resolutionKey
                if let current, mode.resolutionKey == current.resolutionKey {
                    item.state = .on
                }
                menu.addItem(item)
            }

            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(title: "More resolutions…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        if display.canRotate {
            let rotation = display.currentRotation()
            let rotateTitle = rotation == 0 ? "Rotate 90°" : "Rotate 0°"
            let rotateItem = NSMenuItem(title: rotateTitle, action: #selector(toggleRotation), keyEquivalent: "")
            rotateItem.target = self
            menu.addItem(rotateItem)
        }

        // Refresh Rate submenu (only when multiple rates exist).
        // Color Format submenu always shown so the user can see the active format.
        // One pass over modes collects both sets.
        var rates: [Double] = []
        var formats: [PixelFormat] = []
        if let current {
            (rates, formats) = distinctVariants(for: current, in: modes)
        }
        let hasRefreshRate = rates.count > 1
        let hasColorFormat = !formats.isEmpty

        if let current, hasRefreshRate || hasColorFormat {
            menu.addItem(.separator())
            if hasRefreshRate { addRefreshRateSection(to: menu, current: current, rates: rates) }
            if hasColorFormat { addColorFormatSection(to: menu, current: current, formats: formats) }
        }

        menu.addItem(.separator())

        let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit scrnr", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Submenu helpers

    // Single pass over modes for the current resolution, returning unique refresh rates and pixel formats.
    private func distinctVariants(for current: DisplayMode, in modes: [DisplayMode]) -> (refreshRates: [Double], pixelFormats: [PixelFormat]) {
        var seenRates = Set<Int>()
        var seenFormats = Set<PixelFormat>()
        var rates: [Double] = []
        var formats: [PixelFormat] = []
        for mode in modes where mode.resolutionKey == current.resolutionKey {
            if seenRates.insert(Int(mode.refreshRate * 1000)).inserted { rates.append(mode.refreshRate) }
            if seenFormats.insert(mode.pixelFormat).inserted { formats.append(mode.pixelFormat) }
        }
        return (rates.sorted(by: >), formats.sorted { $0.sortKey < $1.sortKey })
    }

    private func addRefreshRateSection(to menu: NSMenu, current: DisplayMode, rates: [Double]) {
        let submenu = NSMenu(title: "Refresh Rate")
        for rate in rates {
            let label: String
            if rate == 0 {
                label = "Variable"
            } else if rate.truncatingRemainder(dividingBy: 1) == 0 {
                label = "\(Int(rate)) Hz"
            } else {
                label = String(format: "%.3g Hz", rate)
            }
            let item = NSMenuItem(title: label, action: #selector(switchRefreshRate(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = rate
            if abs(rate - current.refreshRate) < 0.01 { item.state = .on }
            submenu.addItem(item)
        }
        let parentItem = NSMenuItem(title: "Refresh Rate", action: nil, keyEquivalent: "")
        parentItem.submenu = submenu
        menu.addItem(parentItem)
    }

    private func addColorFormatSection(to menu: NSMenu, current: DisplayMode, formats: [PixelFormat]) {
        let submenu = NSMenu(title: "Color Format")
        for fmt in formats {
            let item = NSMenuItem(title: fmt.label, action: #selector(switchColorFormat(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = fmt
            if fmt == current.pixelFormat { item.state = .on }
            submenu.addItem(item)
        }
        let parentItem = NSMenuItem(title: "Color Format", action: nil, keyEquivalent: "")
        parentItem.submenu = submenu
        menu.addItem(parentItem)
    }

    // MARK: - Actions

    @objc private func switchResolution(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        applyResolutionWithConfirmation(key, newTitle: sender.title)
    }

    func applyResolutionWithConfirmation(_ resolutionKey: String, newTitle: String) {
        guard let previousMode = display.currentMode() else { return }
        do {
            let applied = try display.applyResolution(resolutionKey, permanently: false)
            recents.addRecent(resolutionKey)
            // rebuildMenu triggered by $recentResolutionKeys subscription
            showConfirmationPanel(
                question: "Keep this resolution?",
                newTitle: newTitle,
                confirm: { [weak self, applied] in try? self?.display.apply(applied) },
                revert: { [weak self] in
                    try? self?.display.apply(previousMode)
                    self?.display.refreshModes()
                }
            )
        } catch {
            showError(error)
        }
    }

    @objc private func switchRefreshRate(_ sender: NSMenuItem) {
        guard let rate = sender.representedObject as? Double else { return }
        guard let previousMode = display.currentMode() else { return }
        do {
            let applied = try display.apply(refreshRate: rate, permanently: false)
            display.refreshModes()
            showConfirmationPanel(
                question: "Keep this refresh rate?",
                newTitle: sender.title,
                confirm: { [weak self, applied] in try? self?.display.apply(applied) },
                revert: { [weak self] in
                    try? self?.display.apply(previousMode)
                    self?.display.refreshModes()
                }
            )
        } catch {
            showError(error)
        }
    }

    @objc private func switchColorFormat(_ sender: NSMenuItem) {
        guard let fmt = sender.representedObject as? PixelFormat else { return }
        guard let previousMode = display.currentMode() else { return }
        do {
            let applied = try display.apply(pixelFormat: fmt, permanently: false)
            display.refreshModes()
            showConfirmationPanel(
                question: "Keep this color format?",
                newTitle: fmt.label,
                confirm: { [weak self, applied] in try? self?.display.apply(applied) },
                revert: { [weak self] in
                    try? self?.display.apply(previousMode)
                    self?.display.refreshModes()
                }
            )
        } catch {
            showError(error)
        }
    }

    @objc private func toggleRotation() {
        let previousRotation = display.currentRotation()
        do {
            try display.toggleRotation()
            display.refreshModes()
            let newRotation = previousRotation == 0 ? 90 : 0
            showConfirmationPanel(question: "Keep this rotation?", newTitle: "\(newRotation)°") { [weak self] in
                guard let self else { return }
                try? self.display.toggleRotation()
                self.display.refreshModes()
            }
        } catch {
            showError(error)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            rebuildMenu()
        } catch {
            showError(error)
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView()
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 480),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "All Resolutions"
            window.contentView = NSHostingView(rootView: view)
            window.center()
            window.isReleasedWhenClosed = false
            window.delegate = self
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Confirmation panel

    private func showConfirmationPanel(
        question: String,
        newTitle: String,
        confirm: @escaping () -> Void = {},
        revert: @escaping () -> Void
    ) {
        // Close any existing panel without reverting (user made a new choice)
        pendingConfirmationRevert = nil
        confirmationPanel?.close()
        confirmationPanel = nil

        let view = ConfirmationView(
            question: question,
            newTitle: newTitle,
            onConfirm: { [weak self] in
                self?.pendingConfirmationRevert = nil
                confirm()
                self?.dismissConfirmationPanel()
            },
            onRevert: { [weak self] in
                self?.pendingConfirmationRevert = nil
                revert()
                self?.dismissConfirmationPanel()
            }
        )

        let panel = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        let hosting = NSHostingView(rootView: view)
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        confirmationPanel = panel
        pendingConfirmationRevert = revert
    }

    private func dismissConfirmationPanel() {
        pendingConfirmationRevert = nil
        confirmationPanel?.close()
        confirmationPanel = nil
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "scrnr Error"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        let w = notification.object as? NSWindow
        if w === settingsWindow {
            settingsWindow = nil
        } else if w === confirmationPanel {
            confirmationPanel = nil
            let revert = pendingConfirmationRevert
            pendingConfirmationRevert = nil
            revert?()
        }
    }
}
