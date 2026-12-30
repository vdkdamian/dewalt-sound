#if os(iOS)
import ActivityKit
import AppIntents
import DeWaltSoundKit
import Foundation

// The buttons of the Live Activity and the controls. The extension only needs these types to build its buttons.
// iOS runs LiveActivityIntent in the app's process, launching it in the background if needed.

nonisolated struct SetVolume: LiveActivityIntent {
    static let title: LocalizedStringResource = "Set Radio Volume"
    static let isDiscoverable: Bool = false
    @Parameter(title: "Volume") var volume: Int

    init() {}
    init(volume: Int) { self.volume = volume }

    func perform() async throws -> some IntentResult {
        try await RadioRemote.setVolume(volume)
        return .result()
    }
}

nonisolated struct ChangeVolume: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change Radio Volume"
    static let isDiscoverable: Bool = false
    @Parameter(title: "Steps") var steps: Int

    init() {}
    init(steps: Int) { self.steps = steps }

    func perform() async throws -> some IntentResult {
        try await RadioRemote.changeVolume(by: steps)
        return .result()
    }
}

/// The app reads the volume and the automatic return from its settings when the button is tapped.
nonisolated struct ApplyVolumePreset: LiveActivityIntent {
    static let title: LocalizedStringResource = "Apply Radio Volume Preset"
    static let isDiscoverable: Bool = false
    @Parameter(title: "Preset") var number: Int

    init() {}
    init(number: Int) { self.number = number }

    func perform() async throws -> some IntentResult {
        try await RadioRemote.setVolume(VolumePresets.volume(number), restoreAfter: VolumePresets.restoreAfter(number))
        return .result()
    }
}

nonisolated struct SetRadioPower: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Turn Radio On or Off"
    static let isDiscoverable: Bool = false
    @Parameter(title: "On") var value: Bool

    func perform() async throws -> some IntentResult {
        try await RadioRemote.setPower(value)
        return .result()
    }
}

nonisolated struct NextFavorite: LiveActivityIntent {
    static let title: LocalizedStringResource = "Play Next Favorite"
    static let isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        try await RadioRemote.nextFavorite()
        return .result()
    }
}

nonisolated private enum RemoteFailure: LocalizedError {
    case noServer, radioOff, noFavorites

    var errorDescription: String? {
        switch self {
        case .noServer: "Connect the app to the radio over Wi-Fi first."
        case .radioOff: "Turn on the radio first."
        case .noFavorites: "Save at least two favorites in the app first."
        }
    }
}

@MainActor
enum RadioRemote {
    /// Set when the radio was turned off here, so the app can start a new activity later.
    static var endedActivity: String?
    /// The volume that was tapped but not confirmed yet. Show it instead of the last volume that was read.
    private(set) static var tappedVolume: Int?

    /// Either an exact volume, or steps from the volume the radio has when they are sent.
    private struct VolumeChange {
        var exact: Int?
        var steps = 0
        /// Seconds until the server restores the previous volume if it does not know when the song ends.
        var restoreAfter: Int?

        func target(from volume: Int?) -> Int? {
            exact ?? volume.map { RadioRemote.clamped($0 + steps) }
        }
    }

    nonisolated private static func clamped(_ volume: Int) -> Int { min(max(volume, 0), 31) }

    private static var waiting: VolumeChange?
    private static var sending: Task<Void, Error>?
    private static var selecting: Task<Void, Error>?
    private static var taps = 0
    private static var connection: (server: RadioServer, address: String, used: ContinuousClock.Instant)?
    private static let playlist = Playlist()

    private static var activity: Activity<RadioAttributes>? {
        Activity<RadioAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    static func setVolume(_ volume: Int, restoreAfter: Int? = nil) async throws {
        try await change { _ in VolumeChange(exact: volume, restoreAfter: restoreAfter) }
    }

    static func changeVolume(by steps: Int) async throws {
        try await change { waiting in
            var change = waiting ?? VolumeChange()
            if let exact = change.exact {
                change.exact = clamped(exact + steps)
                change.restoreAfter = nil
            } else {
                change.steps += steps
            }
            return change
        }
    }

    static func setPower(_ isOn: Bool) async throws {
        defer { RadioShare.reloadWidgets() }
        do {
            let server = try connect(to: savedAddress())
            let reply = try await server.command("radio/power", ["isOn": isOn])
            // The control reads its state again after this, so wait until the radio reports the change.
            // The command was accepted, so a radio that disconnects while turning off is no failure.
            _ = try? await confirmed(reply, by: server) { $0.isOn == isOn }
        } catch {
            connection = nil
            throw error
        }
        guard !isOn, let activity else { return }
        waiting = nil
        endedActivity = activity.id
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    /// Taps wait for each other, so two quick taps skip two stations.
    static func nextFavorite() async throws {
        let previous = selecting
        let task = Task {
            _ = await previous?.result
            try await selectNextFavorite()
        }
        selecting = task
        try await task.value
    }

    private static func selectNextFavorite() async throws {
        nonisolated struct Selection: Encodable, Sendable {
            let operation: String
            let preset: UInt8
        }
        defer { RadioShare.reloadWidgets() }
        do {
            let server = try connect(to: savedAddress())
            let current = try await server.snapshot()
            guard current.isOn else { throw RemoteFailure.radioOff }
            guard let favorite = current.radioState.adjacentFavorite(forward: true) else { throw RemoteFailure.noFavorites }
            let selection = switch favorite {
            case .fm(let station): Selection(operation: "selectFM", preset: station.preset)
            case .dab(let station): Selection(operation: "selectDAB", preset: station.preset)
            }
            let reply = try await server.command("radio/control", selection)
            let snapshot = try await confirmed(reply, by: server) { $0.radioState.isCurrent(favorite) }
            if let activity { await show(snapshot, in: activity) }
        } catch {
            connection = nil
            throw error
        }
    }

    /// The radio reports a change shortly after accepting the command. Returns the last state if it never does.
    private static func confirmed(_ reply: ServerSnapshot, by server: RadioServer,
                                  _ isDone: (ServerSnapshot) -> Bool) async throws -> ServerSnapshot {
        var snapshot = reply
        for _ in 0..<10 where !isDone(snapshot) {
            try await Task.sleep(for: .milliseconds(400))
            snapshot = try await server.snapshot()
        }
        return snapshot
    }

    private static func savedAddress() throws -> String {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: "mode") == "wifi", let address = defaults.string(forKey: "address") else {
            throw RemoteFailure.noServer
        }
        return address
    }

    /// Shows the tapped volume at once. While a command is on its way, only the latest choice waits.
    private static func change(_ next: (VolumeChange?) -> VolumeChange) async throws {
        // The controls also work without a Live Activity.
        let activity = Self.activity
        let address = try activity?.attributes.server ?? savedAddress()
        let shown = tappedVolume ?? activity?.content.state.volume
        // Steps add up in `waiting`, but the shown volume already includes the earlier ones.
        let tap = next(nil)
        waiting = next(waiting)
        tappedVolume = tap.target(from: shown)
        taps += 1
        let before = activity?.content.state
        let task = sending ?? Task { try await send(to: address, showing: activity, before: before) }
        sending = task
        if let activity, let tappedVolume {
            var state = activity.content.state
            state.volume = tappedVolume
            await activity.update(ActivityContent(state: state, staleDate: activity.content.staleDate))
        }
        // iOS can suspend the app as soon as the intent returns.
        try await task.value
    }

    private static func send(to address: String, showing activity: Activity<RadioAttributes>?,
                             before: NowPlaying?) async throws {
        defer { RadioShare.reloadWidgets() }
        var volume: Int?
        do {
            let server = try connect(to: address)
            var snapshot: ServerSnapshot?
            while let change = waiting {
                waiting = nil
                if change.exact == nil, volume == nil {
                    volume = try await server.snapshot().radioState.audioParameters.map { Int($0.volume) }
                }
                guard let target = change.target(from: volume) else { throw CancellationError() }
                var reply = if let seconds = change.restoreAfter {
                    try await server.command("radio/volume/boost", ["volume": target, "restoreAfterSeconds": seconds])
                } else {
                    try await server.command("radio/volume", ["volume": target])
                }
                volume = target
                // The radio reports a change shortly after accepting the command.
                for _ in 0..<8 where waiting == nil && reply.radioState.audioParameters.map({ Int($0.volume) }) != target {
                    try await Task.sleep(for: .milliseconds(300))
                    if waiting == nil { reply = try await server.snapshot() }
                }
                snapshot = reply
            }
            finish()
            if let snapshot, let activity { await show(snapshot, in: activity) }
        } catch {
            finish()
            connection = nil
            guard let activity, let before else { throw error }
            // The radio did not answer. Marking the activity as stale shows that on the Lock Screen.
            var state = activity.content.state
            state.volume = volume ?? before.volume
            await activity.update(ActivityContent(state: state, staleDate: Date()))
        }
    }

    private static func finish() {
        waiting = nil
        sending = nil
        tappedVolume = nil
    }

    /// Quick taps share a connection. An older one may have been closed while iOS had suspended the app.
    private static func connect(to address: String) throws -> RadioServer {
        let now = ContinuousClock.now
        if let connection, connection.address == address, connection.used.duration(to: now) < .seconds(10) {
            self.connection?.used = now
            return connection.server
        }
        let server = try RadioServer(saved: address)
        connection = (server, address, now)
        return server
    }

    private static func show(_ snapshot: ServerSnapshot, in activity: Activity<RadioAttributes>) async {
        guard snapshot.stateIsLive, snapshot.connectionState == .authorized,
              let radio = snapshot.radioState.nowPlaying else {
            await activity.update(ActivityContent(state: activity.content.state, staleDate: Date()))
            return
        }
        let shown = activity.content.state
        let staleDate = Date().addingTimeInterval(300)
        let known = shown.isSameStation(as: radio) ? shown.with(radio: radio) : radio
        await activity.update(ActivityContent(state: known, staleDate: staleDate))
        // Looking up the song can take a few seconds, so the volume is shown first and a new tap wins.
        let tap = taps
        let song = await playlist.current(radio)
        if song != known, tap == taps {
            await activity.update(ActivityContent(state: song, staleDate: staleDate))
        }
    }
}
#endif
