import DeWaltSoundKit
import Foundation
#if os(iOS)
import WidgetKit
#endif

/// What the widgets and controls need from the app. They run in the LiveRadio extension, which
/// reads the state from the server itself. Every command runs in the app.
nonisolated enum RadioShare {
    /// Also the Keychain group of the remote access key. The API token stays in the app.
    static var group: String? {
        #if os(iOS)
        Bundle.main.object(forInfoDictionaryKey: "RadioGroup") as? String
        #else
        nil
        #endif
    }

    private static var defaults: UserDefaults? { group.flatMap { UserDefaults(suiteName: $0) } }

    /// The server the app uses, or nil when it uses Bluetooth.
    static var address: String? { defaults?.string(forKey: "address") }

    static func use(_ address: String?) {
        guard let defaults else { return }
        defaults.set(address, forKey: "address")
        if let address { PairingStore.share(address) }
    }

    static func reloadWidgets() {
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
        #endif
    }
}

extension ServerSnapshot {
    nonisolated var isConnected: Bool { stateIsLive && connectionState == .authorized }

    nonisolated var isOn: Bool {
        guard isConnected else { return false }
        let state = radioState
        return state.isPoweredOn ?? (state.status?.source != nil && state.status?.source != .off)
    }
}
