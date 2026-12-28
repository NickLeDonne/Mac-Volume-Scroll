import ApplicationServices
import Cocoa

enum ScrollTarget {
    case dock
    case menuBar
}

final class DockDetector {
    static let shared = DockDetector()

    private var cachedDockRect: CGRect?
    private var cacheTimestamp: CFAbsoluteTime = 0
    private let cacheTTL: CFAbsoluteTime = 0.25

    private init() {}

    func invalidateCache() {
        cacheTimestamp = 0
    }

    /// Returns which enabled scroll zone (`.dock` or `.menuBar`) contains `cgPoint`
    /// (in global Quartz coordinates, top-left origin), or `nil` if outside both.
    func scrollTarget(at cgPoint: CGPoint, forceRefresh: Bool = false) -> ScrollTarget? {
        if Preferences.shared.scrollOnMenuBar && isPointOverMenuBar(cgPoint) {
            return .menuBar
        }
        if isPointOverDock(cgPoint, forceRefresh: forceRefresh) {
            return .dock
        }
        return nil
    }

    /// Returns true if `cgPoint` (in global Quartz coordinates, top-left origin)
    /// lies over the macOS menu bar on any screen.
    func isPointOverMenuBar(_ cgPoint: CGPoint) -> Bool {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return false }

        for screen in NSScreen.screens {
            let quartzScreen = nsRectToQuartz(screen.frame, primaryScreenHeight: primaryHeight)
            guard quartzScreen.contains(cgPoint) else { continue }

            let visibleTopGap = screen.frame.maxY - screen.visibleFrame.maxY
            let menuBarHeight: CGFloat
            if visibleTopGap > 0 {
                menuBarHeight = visibleTopGap
            } else if NSMenu.menuBarVisible() {
                menuBarHeight = max(NSStatusBar.system.thickness, 24)
            } else {
                return false
            }

            let menuBarRect = CGRect(
                x: quartzScreen.minX,
                y: quartzScreen.minY,
                width: quartzScreen.width,
                height: menuBarHeight
            )
            return menuBarRect.contains(cgPoint)
        }

        return false
    }

    /// Returns true if `cgPoint` (in global Quartz coordinates, top-left origin)
    /// lies over the macOS Dock (respecting the user's ActiveZone preference).
    func isPointOverDock(_ cgPoint: CGPoint, forceRefresh: Bool = false) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        let dockRect: CGRect?

        if !forceRefresh, (now - cacheTimestamp) < cacheTTL {
            dockRect = cachedDockRect
        } else {
            let computed = computeActiveDockRect()
            cachedDockRect = computed
            cacheTimestamp = now
            dockRect = computed
        }

        guard let rect = dockRect, !rect.isEmpty else {
            return false
        }
        return rect.contains(cgPoint)
    }

    private func computeActiveDockRect() -> CGRect? {
        let mode = Preferences.shared.activeZone
        let pillRect = queryDockPillRectViaAccessibility()

        switch mode {
        case .dockBar:
            if let pill = pillRect {
                return expandPillToScreenEdge(pill)
            }
            return fallbackDockStripFromScreens()

        case .fullDockEdge:
            if let pill = pillRect, let strip = expandPillToFullEdge(pill) {
                return strip
            }
            return fallbackDockStripFromScreens()
        }
    }

    /// Queries com.apple.dock's AXList element to get the exact visual Dock bar frame.
    /// Works with bottom, left, right Dock positions, multi-monitor, resizing, and auto-hide.
    private func queryDockPillRectViaAccessibility() -> CGRect? {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        for child in children {
            var roleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef) == .success,
                  let role = roleRef as? String,
                  role == (kAXListRole as String) else {
                continue
            }

            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let posValue = posRef,
                  let sizeValue = sizeRef else {
                continue
            }

            var origin = CGPoint.zero
            var size = CGSize.zero
            guard AXValueGetValue(posValue as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(sizeValue as! AXValue, .cgSize, &size),
                  size.width > 10, size.height > 10 else {
                continue
            }

            let rect = CGRect(origin: origin, size: size)

            let screenRects = quartzScreenRects()
            let visibleOnAnyScreen = screenRects.contains { screenRect in
                let intersection = screenRect.intersection(rect)
                return !intersection.isNull && intersection.width > 4 && intersection.height > 4
            }
            if visibleOnAnyScreen {
                return rect
            }
        }

        return nil
    }

    /// Expands the AXList rect slightly to include the Dock's glass border and the gap to the screen edge.
    private func expandPillToScreenEdge(_ pill: CGRect) -> CGRect {
        let padding: CGFloat = 14
        var expanded = pill.insetBy(dx: -padding, dy: -padding)

        guard let screen = screenContaining(rect: pill) else {
            return expanded
        }

        let isHorizontal = pill.width >= pill.height
        if isHorizontal {
            if abs(screen.maxY - pill.maxY) < 60 {
                expanded.size.height = screen.maxY - expanded.minY
            }
        } else {
            if abs(pill.minX - screen.minX) < 60 {
                let right = expanded.maxX
                expanded.origin.x = screen.minX
                expanded.size.width = right - screen.minX
            } else if abs(screen.maxX - pill.maxX) < 60 {
                expanded.size.width = screen.maxX - expanded.minX
            }
        }

        return expanded.intersection(screen)
    }

    /// Expands the Dock rect across the entire screen edge (bottom, left, or right).
    private func expandPillToFullEdge(_ pill: CGRect) -> CGRect? {
        guard let screen = screenContaining(rect: pill) else { return nil }
        let padding: CGFloat = 14

        if pill.width >= pill.height {
            let top = max(screen.minY, pill.minY - padding)
            return CGRect(x: screen.minX, y: top, width: screen.width, height: screen.maxY - top)
        } else if abs(pill.minX - screen.minX) < abs(screen.maxX - pill.maxX) {
            let right = min(screen.maxX, pill.maxX + padding)
            return CGRect(x: screen.minX, y: screen.minY, width: right - screen.minX, height: screen.height)
        } else {
            let left = max(screen.minX, pill.minX - padding)
            return CGRect(x: left, y: screen.minY, width: screen.maxX - left, height: screen.height)
        }
    }

    /// Fallback using NSScreen frame vs visibleFrame when Dock is not auto-hidden.
    private func fallbackDockStripFromScreens() -> CGRect? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }

        for screen in NSScreen.screens {
            let frame = screen.frame
            let visible = screen.visibleFrame

            let bottomGap = visible.minY - frame.minY
            if bottomGap > 20 {
                let nsRect = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: bottomGap)
                return nsRectToQuartz(nsRect, primaryScreenHeight: primaryHeight)
            }
            let leftGap = visible.minX - frame.minX
            if leftGap > 20 {
                let nsRect = CGRect(x: frame.minX, y: frame.minY, width: leftGap, height: frame.height)
                return nsRectToQuartz(nsRect, primaryScreenHeight: primaryHeight)
            }
            let rightGap = frame.maxX - visible.maxX
            if rightGap > 20 {
                let nsRect = CGRect(x: visible.maxX, y: frame.minY, width: rightGap, height: frame.height)
                return nsRectToQuartz(nsRect, primaryScreenHeight: primaryHeight)
            }
        }
        return nil
    }

    private func quartzScreenRects() -> [CGRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        return NSScreen.screens.map { nsRectToQuartz($0.frame, primaryScreenHeight: primaryHeight) }
    }

    private func screenContaining(rect: CGRect) -> CGRect? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let screens = quartzScreenRects()
        if let match = screens.first(where: { $0.contains(center) }) {
            return match
        }
        return screens.max(by: {
            $0.intersection(rect).width * $0.intersection(rect).height <
            $1.intersection(rect).width * $1.intersection(rect).height
        })
    }

    private func nsRectToQuartz(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }
}
