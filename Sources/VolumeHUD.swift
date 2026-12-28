import Cocoa

final class VolumeHUD {
    static let shared = VolumeHUD()

    private var panel: NSPanel?
    private var iconView: NSImageView?
    private var barFillView: NSView?
    private var barTrackView: NSView?
    private var percentLabel: NSTextField?
    private var hideWorkItem: DispatchWorkItem?

    private let hudWidth: CGFloat = 216
    private let hudHeight: CGFloat = 46

    private init() {}

    func show(state: VolumeState, nearQuartzPoint quartzPoint: CGPoint, target: ScrollTarget) {
        guard Preferences.shared.showHUD else { return }

        ensurePanel()
        guard let panel, let iconView, let barTrackView, let barFillView, let percentLabel else { return }

        let symbolName = Self.symbolName(for: state)
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Volume")?
            .withSymbolConfiguration(symbolConfig)
        iconView.contentTintColor = state.isMuted ? .secondaryLabelColor : .labelColor

        let effectiveVolume: CGFloat = state.isMuted ? 0 : CGFloat(max(0, min(1, state.volume)))
        let trackWidth = barTrackView.bounds.width
        barFillView.frame = CGRect(x: 0, y: 0, width: trackWidth * effectiveVolume, height: barTrackView.bounds.height)
        barFillView.layer?.backgroundColor = (state.isMuted ? NSColor.tertiaryLabelColor : NSColor.labelColor).cgColor

        percentLabel.stringValue = state.isMuted ? "Muted" : "\(state.percentage)%"

        positionPanel(panel, nearQuartzPoint: quartzPoint, target: target)

        hideWorkItem?.cancel()
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        let workItem = DispatchWorkItem { [weak self] in
            self?.fadeOut()
        }
        hideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15, execute: workItem)
    }

    static func symbolName(for state: VolumeState) -> String {
        if state.isMuted || state.volume <= 0.001 {
            return "speaker.slash.fill"
        } else if state.volume < 0.33 {
            return "speaker.wave.1.fill"
        } else if state.volume < 0.66 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }

    private func ensurePanel() {
        if panel != nil { return }

        let rect = NSRect(x: 0, y: 0, width: hudWidth, height: hudHeight)
        let p = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let visualEffect = NSVisualEffectView(frame: rect)
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = hudHeight / 2
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 0.5
        visualEffect.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let icon = NSImageView(frame: NSRect(x: 16, y: (hudHeight - 20) / 2, width: 22, height: 20))
        icon.imageScaling = .scaleProportionallyDown
        visualEffect.addSubview(icon)

        let trackFrame = NSRect(x: 46, y: (hudHeight - 6) / 2, width: 112, height: 6)
        let track = NSView(frame: trackFrame)
        track.wantsLayer = true
        track.layer?.cornerRadius = 3
        track.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.18).cgColor
        track.layer?.masksToBounds = true

        let fill = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: 6))
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 3
        fill.layer?.backgroundColor = NSColor.labelColor.cgColor
        track.addSubview(fill)
        visualEffect.addSubview(track)

        let label = NSTextField(labelWithString: "50%")
        label.frame = NSRect(x: 162, y: (hudHeight - 16) / 2, width: 42, height: 16)
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .right
        visualEffect.addSubview(label)

        p.contentView = visualEffect

        self.panel = p
        self.iconView = icon
        self.barTrackView = track
        self.barFillView = fill
        self.percentLabel = label
    }

    private func positionPanel(_ panel: NSPanel, nearQuartzPoint quartzPoint: CGPoint, target: ScrollTarget) {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return }
        let nsPoint = NSPoint(x: quartzPoint.x, y: primaryHeight - quartzPoint.y)

        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(nsPoint) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        let visible = screen.visibleFrame
        let x = visible.midX - hudWidth / 2
        let y: CGFloat

        switch target {
        case .dock:
            y = max(visible.minY + 24, screen.frame.minY + 110)
        case .menuBar:
            y = visible.maxY - hudHeight - 18
        }

        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    private func fadeOut() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0.0
        }, completionHandler: {
            if panel.alphaValue <= 0.01 {
                panel.orderOut(nil)
            }
        })
    }
}
