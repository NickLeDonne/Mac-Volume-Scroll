import Foundation

enum ActiveZone: String, CaseIterable {
    case dockBar = "dockBar"
    case fullDockEdge = "fullDockEdge"

    var displayName: String {
        switch self {
        case .dockBar: return "Dock Bar Only"
        case .fullDockEdge: return "Full Dock Edge"
        }
    }
}

enum ScrollSensitivity: String, CaseIterable {
    case fine = "fine"
    case normal = "normal"
    case fast = "fast"

    var displayName: String {
        switch self {
        case .fine: return "Fine (2%)"
        case .normal: return "Normal (5%)"
        case .fast: return "Fast (8%)"
        }
    }

    /// Volume delta per discrete mouse scroll wheel notch (0.0...1.0)
    var notchStep: Float {
        switch self {
        case .fine: return 0.02
        case .normal: return 0.05
        case .fast: return 0.08
        }
    }

    /// Volume delta per pixel of continuous trackpad scroll
    var continuousScale: Float {
        switch self {
        case .fine: return 0.0012
        case .normal: return 0.0025
        case .fast: return 0.0042
        }
    }
}

final class Preferences {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let isEnabled = "isEnabled"
        static let activeZone = "activeZone"
        static let scrollOnMenuBar = "scrollOnMenuBar"
        static let showPercentageInMenuBar = "showPercentageInMenuBar"
        static let sensitivity = "sensitivity"
        static let invertScroll = "invertScroll"
        static let showHUD = "showHUD"
    }

    private init() {
        defaults.register(defaults: [
            Keys.isEnabled: true,
            Keys.activeZone: ActiveZone.dockBar.rawValue,
            Keys.scrollOnMenuBar: true,
            Keys.showPercentageInMenuBar: true,
            Keys.sensitivity: ScrollSensitivity.normal.rawValue,
            Keys.invertScroll: false,
            Keys.showHUD: true,
        ])
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Keys.isEnabled) }
        set { defaults.set(newValue, forKey: Keys.isEnabled) }
    }

    var activeZone: ActiveZone {
        get { ActiveZone(rawValue: defaults.string(forKey: Keys.activeZone) ?? "") ?? .dockBar }
        set { defaults.set(newValue.rawValue, forKey: Keys.activeZone) }
    }

    var scrollOnMenuBar: Bool {
        get { defaults.bool(forKey: Keys.scrollOnMenuBar) }
        set { defaults.set(newValue, forKey: Keys.scrollOnMenuBar) }
    }

    var showPercentageInMenuBar: Bool {
        get { defaults.bool(forKey: Keys.showPercentageInMenuBar) }
        set { defaults.set(newValue, forKey: Keys.showPercentageInMenuBar) }
    }

    var sensitivity: ScrollSensitivity {
        get { ScrollSensitivity(rawValue: defaults.string(forKey: Keys.sensitivity) ?? "") ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: Keys.sensitivity) }
    }

    var invertScroll: Bool {
        get { defaults.bool(forKey: Keys.invertScroll) }
        set { defaults.set(newValue, forKey: Keys.invertScroll) }
    }

    var showHUD: Bool {
        get { defaults.bool(forKey: Keys.showHUD) }
        set { defaults.set(newValue, forKey: Keys.showHUD) }
    }
}
