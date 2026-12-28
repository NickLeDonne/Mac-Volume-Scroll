import ApplicationServices
import Cocoa
import ServiceManagement

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let scrollMonitor = ScrollMonitor()
    private var permissionTimer: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()

        scrollMonitor.onVolumeChanged = { [weak self] state, quartzPoint, target in
            self?.updateStatusIcon(state: state)
            VolumeHUD.shared.show(state: state, nearQuartzPoint: quartzPoint, target: target)
        }

        VolumeController.shared.onExternalVolumeChange = { [weak self] state in
            self?.updateStatusIcon(state: state)
        }
        VolumeController.shared.startObservingChanges()

        if AXIsProcessTrusted() {
            startMonitoring()
        } else {
            promptForAccessibilityPermission()
            startPermissionPolling()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        scrollMonitor.stop()
        VolumeController.shared.stopObservingChanges()
    }

    // MARK: - Status Bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon(state: VolumeController.shared.getState())

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatusIcon(state: VolumeState) {
        guard let button = statusItem.button else { return }

        let trusted = AXIsProcessTrusted()
        let symbolName: String
        if !trusted {
            symbolName = "speaker.badge.exclamationmark.fill"
        } else if !Preferences.shared.isEnabled {
            symbolName = "speaker.slash"
        } else {
            symbolName = VolumeHUD.symbolName(for: state)
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Volume Scroll")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading

        if trusted && Preferences.shared.showPercentageInMenuBar && state.isSupported {
            let text = state.isMuted ? " 0%" : " \(state.percentage)%"
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .medium)
            button.attributedTitle = NSAttributedString(
                string: text,
                attributes: [.font: font]
            )
        } else {
            button.title = ""
        }

        let zonesText = Preferences.shared.scrollOnMenuBar ? "Dock or Menu Bar" : "Dock"
        button.toolTip = trusted
            ? "Volume Scroll — Scroll on \(zonesText) to adjust volume (\(state.isMuted ? "Muted" : "\(state.percentage)%"))"
            : "Volume Scroll — Accessibility permission required"
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let trusted = AXIsProcessTrusted()
        let state = VolumeController.shared.getState()
        updateStatusIcon(state: state)

        if !trusted {
            let warnItem = NSMenuItem(title: "Accessibility Permission Required", action: nil, keyEquivalent: "")
            warnItem.isEnabled = false
            menu.addItem(warnItem)

            let openSettingsItem = NSMenuItem(
                title: "Open Accessibility Settings…",
                action: #selector(openAccessibilitySettings),
                keyEquivalent: ""
            )
            openSettingsItem.target = self
            menu.addItem(openSettingsItem)
            menu.addItem(.separator())
        }

        let volumeTitle = state.isSupported
            ? (state.isMuted ? "Volume: Muted (Click to Unmute)" : "Volume: \(state.percentage)% (Click to Mute)")
            : "Volume: Output device unsupported"
        let volumeItem = NSMenuItem(title: volumeTitle, action: #selector(toggleMute), keyEquivalent: "")
        volumeItem.target = self
        volumeItem.isEnabled = state.isSupported
        menu.addItem(volumeItem)

        let enabledItem = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
        enabledItem.target = self
        enabledItem.state = Preferences.shared.isEnabled ? .on : .off
        menu.addItem(enabledItem)

        menu.addItem(.separator())

        // Dock Active Zone submenu
        let zoneMenu = NSMenu()
        for zone in ActiveZone.allCases {
            let item = NSMenuItem(title: zone.displayName, action: #selector(selectActiveZone(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = zone.rawValue
            item.state = Preferences.shared.activeZone == zone ? .on : .off
            zoneMenu.addItem(item)
        }
        let zoneRoot = NSMenuItem(title: "Dock Active Zone", action: nil, keyEquivalent: "")
        zoneRoot.submenu = zoneMenu
        menu.addItem(zoneRoot)

        let menuBarScrollItem = NSMenuItem(title: "Scroll on Menu Bar", action: #selector(toggleScrollOnMenuBar), keyEquivalent: "")
        menuBarScrollItem.target = self
        menuBarScrollItem.state = Preferences.shared.scrollOnMenuBar ? .on : .off
        menu.addItem(menuBarScrollItem)

        // Sensitivity submenu
        let sensMenu = NSMenu()
        for sens in ScrollSensitivity.allCases {
            let item = NSMenuItem(title: sens.displayName, action: #selector(selectSensitivity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sens.rawValue
            item.state = Preferences.shared.sensitivity == sens ? .on : .off
            sensMenu.addItem(item)
        }
        let sensRoot = NSMenuItem(title: "Scroll Sensitivity", action: nil, keyEquivalent: "")
        sensRoot.submenu = sensMenu
        menu.addItem(sensRoot)

        let invertItem = NSMenuItem(title: "Invert Scroll Direction", action: #selector(toggleInvertScroll), keyEquivalent: "")
        invertItem.target = self
        invertItem.state = Preferences.shared.invertScroll ? .on : .off
        menu.addItem(invertItem)

        menu.addItem(.separator())

        let showPctItem = NSMenuItem(title: "Show Percentage in Menu Bar", action: #selector(toggleShowPercentage), keyEquivalent: "")
        showPctItem.target = self
        showPctItem.state = Preferences.shared.showPercentageInMenuBar ? .on : .off
        menu.addItem(showPctItem)

        let hudItem = NSMenuItem(title: "Show Volume HUD", action: #selector(toggleShowHUD), keyEquivalent: "")
        hudItem.target = self
        hudItem.state = Preferences.shared.showHUD ? .on : .off
        menu.addItem(hudItem)

        let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Volume Scroll", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    @objc private func toggleMute() {
        if let state = VolumeController.shared.toggleMute() {
            updateStatusIcon(state: state)
        }
    }

    @objc private func toggleEnabled() {
        Preferences.shared.isEnabled.toggle()
        updateStatusIcon(state: VolumeController.shared.getState())
    }

    @objc private func selectActiveZone(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let zone = ActiveZone(rawValue: raw) {
            Preferences.shared.activeZone = zone
            DockDetector.shared.invalidateCache()
        }
    }

    @objc private func toggleScrollOnMenuBar() {
        Preferences.shared.scrollOnMenuBar.toggle()
        updateStatusIcon(state: VolumeController.shared.getState())
    }

    @objc private func selectSensitivity(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let sens = ScrollSensitivity(rawValue: raw) {
            Preferences.shared.sensitivity = sens
        }
    }

    @objc private func toggleInvertScroll() {
        Preferences.shared.invertScroll.toggle()
    }

    @objc private func toggleShowPercentage() {
        Preferences.shared.showPercentageInMenuBar.toggle()
        updateStatusIcon(state: VolumeController.shared.getState())
    }

    @objc private func toggleShowHUD() {
        Preferences.shared.showHUD.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Volume Scroll: failed to update Launch at Login: \(error)")
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Accessibility & Monitoring

    private func promptForAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func startPermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if AXIsProcessTrusted() {
                timer.invalidate()
                self.permissionTimer = nil
                self.startMonitoring()
            }
        }
    }

    private func startMonitoring() {
        if scrollMonitor.start() {
            updateStatusIcon(state: VolumeController.shared.getState())
        }
    }
}
