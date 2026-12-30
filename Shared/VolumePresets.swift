import Foundation

/// The volumes of the numbered buttons. The buttons run in the app, so its own settings are enough.
nonisolated enum VolumePresets {
    static let numbers = 1...3
    static let secondsKey = "restoreVolumeSeconds"
    static let defaultSeconds = 120

    static func key(_ number: Int) -> String { "volumePreset\(number)" }
    static func restoreKey(_ number: Int) -> String { "restoreVolume\(number)" }
    static func defaultVolume(_ number: Int) -> Int { [18, 22, 26][min(max(number, 1), 3) - 1] }

    static func volume(_ number: Int) -> Int {
        UserDefaults.standard.object(forKey: key(number)) as? Int ?? defaultVolume(number)
    }

    /// Earlier builds had one switch for all buttons. Its choice counts until a button has its own.
    static var defaultRestores: Bool { UserDefaults.standard.bool(forKey: "restoreVolume") }

    /// Seconds until the previous volume returns when the end of the song is unknown. Nil when it does not return.
    static func restoreAfter(_ number: Int) -> Int? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: restoreKey(number)) as? Bool ?? defaultRestores else { return nil }
        return defaults.object(forKey: secondsKey) as? Int ?? defaultSeconds
    }
}
