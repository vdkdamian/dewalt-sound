#if os(iOS)
import ActivityKit
import AppIntents
import DeWaltSoundKit

// The buttons of the Live Activity. The widget only needs these types to build its buttons.
// iOS runs LiveActivityIntent in the app's process, launching it in the background if needed.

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

nonisolated struct StepFavorite: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change Radio Favorite"
    static let isDiscoverable: Bool = false
    @Parameter(title: "Forward") var forward: Bool

    init() {}
    init(forward: Bool) { self.forward = forward }

    func perform() async throws -> some IntentResult {
        await RadioRemote.stepFavorite(forward: forward)
        return .result()
    }
}

nonisolated struct TurnOffRadio: LiveActivityIntent {
    static let title: LocalizedStringResource = "Turn Off Radio"
    static let isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        await RadioRemote.turnOff()
        return .result()
    }
}

@MainActor
enum RadioRemote {
    /// Set when the radio was turned off here, so the app can start a new activity later.
    static var endedActivity: String?

    private static var last: Task<Void, Never>?
    private static let playlist = Playlist()

    static func changeVolume(by steps: Int) async {
        await run { server in
            let before = try await server.snapshot()
            guard let volume = before.radioState.audioParameters?.volume else { return before }
            let target = min(max(Int(volume) + steps, 0), 31)
            guard target != Int(volume) else { return before }
            let after = try await server.command("radio/volume", ["volume": target])
            return try await confirmed(after, by: server) { $0.audioParameters.map { Int($0.volume) } == target }
        }
    }

    static func stepFavorite(forward: Bool) async {
        nonisolated struct Selection: Encodable, Sendable {
            let operation: String
            let preset: UInt8
        }
        await run { server in
            let before = try await server.snapshot()
            guard let favorite = before.radioState.adjacentFavorite(forward: forward) else { return before }
            let selection = switch favorite {
            case .fm(let station): Selection(operation: "selectFM", preset: station.preset)
            case .dab(let station): Selection(operation: "selectDAB", preset: station.preset)
            }
            let after = try await server.command("radio/control", selection)
            return try await confirmed(after, by: server) { $0.isCurrent(favorite) }
        }
    }

    static func turnOff() async {
        await run { server in
            _ = try await server.command("radio/power", ["isOn": false])
            return nil
        }
    }

    /// Runs one button press at a time, so quick taps add up instead of starting from the same state.
    private static func run(_ press: @escaping @MainActor (RadioServer) async throws -> ServerSnapshot?) async {
        let previous = last
        let task = Task {
            await previous?.value
            guard let activity = Activity<RadioAttributes>.activities.first(where: {
                $0.activityState == .active || $0.activityState == .stale
            }) else { return }
            do {
                let address = activity.attributes.server
                let server = try RadioServer(address: address, token: TokenStore.read(address))
                await show(try await press(server), in: activity)
            } catch {
                // The radio did not answer. Marking the activity as stale shows that on the Lock Screen.
                await activity.update(ActivityContent(state: activity.content.state, staleDate: Date()))
            }
        }
        last = task
        await task.value
    }

    /// The radio reports a change shortly after accepting the command.
    private static func confirmed(_ snapshot: ServerSnapshot, by server: RadioServer,
                                  _ done: (RadioState) -> Bool) async throws -> ServerSnapshot {
        var snapshot = snapshot
        for _ in 0..<8 where !done(snapshot.radioState) {
            try await Task.sleep(for: .milliseconds(300))
            snapshot = try await server.snapshot()
        }
        return snapshot
    }

    private static func show(_ snapshot: ServerSnapshot?, in activity: Activity<RadioAttributes>) async {
        guard let snapshot else {
            endedActivity = activity.id
            await activity.end(nil, dismissalPolicy: .immediate)
            return
        }
        guard snapshot.stateIsLive, snapshot.connectionState == .authorized,
              let radio = snapshot.radioState.nowPlaying else {
            await activity.update(ActivityContent(state: activity.content.state, staleDate: Date()))
            return
        }
        let shown = activity.content.state
        let staleDate = Date().addingTimeInterval(300)
        let known = shown.isSameStation(as: radio) ? shown.with(radio: radio) : radio
        await activity.update(ActivityContent(state: known, staleDate: staleDate))
        // Looking up the song can take a few seconds, so the result of the press is shown first.
        let song = await playlist.current(radio)
        if song != known { await activity.update(ActivityContent(state: song, staleDate: staleDate)) }
    }
}
#endif
