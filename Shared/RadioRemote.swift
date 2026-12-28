#if os(iOS)
import ActivityKit
import AppIntents
import DeWaltSoundKit
import Foundation

// The buttons of the Live Activity and Control Center. The widget only needs these types to build its buttons.
// iOS runs LiveActivityIntent in the app's process, launching it in the background if needed.

nonisolated struct SetVolume: LiveActivityIntent {
    static let title: LocalizedStringResource = "Set Radio Volume"
    static let isDiscoverable: Bool = false
    @Parameter(title: "Volume") var volume: Int

    init() {}
    init(volume: Int) { self.volume = volume }

    func perform() async throws -> some IntentResult {
        await RadioRemote.setVolume(volume)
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
        await RadioRemote.changeVolume(by: steps)
        return .result()
    }
}

nonisolated struct ToggleRadioPower: LiveActivityIntent {
    static let title: LocalizedStringResource = "Turn Radio On or Off"
    static let isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        try await RadioRemote.togglePower()
        return .result()
    }
}

nonisolated private struct PowerFailure: LocalizedError {
    var errorDescription: String? { "Connect the app to the radio over Wi-Fi first." }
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

        func target(from volume: Int?) -> Int? {
            exact ?? volume.map { RadioRemote.clamped($0 + steps) }
        }
    }

    nonisolated private static func clamped(_ volume: Int) -> Int { min(max(volume, 0), 31) }

    private static var waiting: VolumeChange?
    private static var sending: Task<Void, Never>?
    private static var taps = 0
    private static var connection: (server: RadioServer, address: String, used: ContinuousClock.Instant)?
    private static let playlist = Playlist()

    private static var activity: Activity<RadioAttributes>? {
        Activity<RadioAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    static func setVolume(_ volume: Int) async {
        await change { _ in VolumeChange(exact: volume) }
    }

    static func changeVolume(by steps: Int) async {
        await change { waiting in
            var change = waiting ?? VolumeChange()
            if let exact = change.exact {
                change.exact = clamped(exact + steps)
            } else {
                change.steps += steps
            }
            return change
        }
    }

    /// The control does not know whether the radio is on, so this asks the radio first.
    static func togglePower() async throws {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: "mode") == "wifi", let address = defaults.string(forKey: "address") else {
            throw PowerFailure()
        }
        do {
            let server = try connect(to: address)
            let state = try await server.snapshot().radioState
            let isOn = state.isPoweredOn ?? (state.status?.source != nil && state.status?.source != .off)
            _ = try await server.command("radio/power", ["isOn": !isOn])
            guard isOn, let activity else { return }
            waiting = nil
            endedActivity = activity.id
            await activity.end(nil, dismissalPolicy: .immediate)
        } catch {
            connection = nil
            throw error
        }
    }

    /// Shows the tapped volume at once. While a command is on its way, only the latest choice waits.
    private static func change(_ next: (VolumeChange?) -> VolumeChange) async {
        guard let activity else { return }
        let shown = tappedVolume ?? activity.content.state.volume
        // Steps add up in `waiting`, but the shown volume already includes the earlier ones.
        let tap = next(nil)
        waiting = next(waiting)
        tappedVolume = tap.target(from: shown)
        taps += 1
        let before = activity.content.state
        let task = sending ?? Task { await send(to: activity, before: before) }
        sending = task
        if let tappedVolume {
            var state = activity.content.state
            state.volume = tappedVolume
            await activity.update(ActivityContent(state: state, staleDate: activity.content.staleDate))
        }
        // iOS can suspend the app as soon as the intent returns.
        await task.value
    }

    private static func send(to activity: Activity<RadioAttributes>, before: NowPlaying) async {
        var volume: Int?
        do {
            let server = try connect(to: activity.attributes.server)
            var snapshot: ServerSnapshot?
            while let change = waiting {
                waiting = nil
                if change.exact == nil, volume == nil {
                    volume = try await server.snapshot().radioState.audioParameters.map { Int($0.volume) }
                }
                guard let target = change.target(from: volume) else { throw CancellationError() }
                var reply = try await server.command("radio/volume", ["volume": target])
                volume = target
                // The radio reports a change shortly after accepting the command.
                for _ in 0..<8 where waiting == nil && reply.radioState.audioParameters.map({ Int($0.volume) }) != target {
                    try await Task.sleep(for: .milliseconds(300))
                    if waiting == nil { reply = try await server.snapshot() }
                }
                snapshot = reply
            }
            finish()
            if let snapshot { await show(snapshot, in: activity) }
        } catch {
            finish()
            connection = nil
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
