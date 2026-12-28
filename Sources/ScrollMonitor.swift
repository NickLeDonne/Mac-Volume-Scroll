import ApplicationServices
import Cocoa

final class ScrollMonitor {
    var onVolumeChanged: ((VolumeState, CGPoint, ScrollTarget) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    var isRunning: Bool {
        eventTap != nil
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }

        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<ScrollMonitor>.fromOpaque(refcon).takeUnretainedValue()
                return monitor.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func handleEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .scrollWheel, Preferences.shared.isEnabled else {
            return Unmanaged.passUnretained(event)
        }

        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)

        let location = event.location
        let shouldForceRefresh = !isContinuous || scrollPhase == 1 // NSEvent.Phase.began
        guard let target = DockDetector.shared.scrollTarget(at: location, forceRefresh: shouldForceRefresh) else {
            return Unmanaged.passUnretained(event)
        }

        // Consume inertia/momentum tail on trackpads so a quick flick doesn't overshoot volume.
        if isContinuous && momentumPhase != 0 {
            return nil
        }

        let sensitivity = Preferences.shared.sensitivity
        var volumeDelta: Float = 0

        if isContinuous {
            let pointDeltaY = Double(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
            if pointDeltaY == 0 {
                return nil
            }
            volumeDelta = Float(pointDeltaY) * sensitivity.continuousScale
        } else {
            let notchDeltaY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            if notchDeltaY == 0 {
                return nil
            }
            let direction: Float = notchDeltaY > 0 ? 1.0 : -1.0
            volumeDelta = direction * sensitivity.notchStep
        }

        // Normalize for macOS "Natural Scrolling" so physically scrolling/swiping UP increases volume.
        if let nsEvent = NSEvent(cgEvent: event), nsEvent.isDirectionInvertedFromDevice {
            volumeDelta = -volumeDelta
        }

        if Preferences.shared.invertScroll {
            volumeDelta = -volumeDelta
        }

        if let newState = VolumeController.shared.adjustVolume(by: volumeDelta) {
            DispatchQueue.main.async { [weak self] in
                self?.onVolumeChanged?(newState, location, target)
            }
        }

        // Consume the scroll event so it doesn't scroll a window behind the Dock or menu bar.
        return nil
    }
}
