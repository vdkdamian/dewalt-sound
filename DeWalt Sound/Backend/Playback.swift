import DeWaltSoundKit
import SwiftUI
#if os(iOS)
import ActivityKit
#endif

extension RadioSession {
    var broadcast: NowPlaying? {
        let state = radioState
        guard radioStateIsLive, connectionState == .authorized, state.isPoweredOn != false,
              let source = state.status?.source, source != .off else { return nil }
        switch source {
        case .fm, .dab: return state.nowPlaying
        default: return NowPlaying(station: source.title, source: connectedRadio?.name ?? "DEWALT")
        }
    }
}

@Observable @MainActor
final class Playback {
    private let playlist = Playlist()
    private(set) var track: NowPlaying?
    private(set) var activityStatus: String?
    #if os(iOS)
    private var activity: Activity<RadioAttributes>?
    private var registration: Task<Void, Never>?
    private var subscription: (RadioServer, String)?
    #endif

    func follow(_ broadcast: NowPlaying?, server: RadioServer?, enabled: Bool) async {
        // A new volume or battery level restarts this for the same station. Keep the song visible.
        if let broadcast, let track, track.isSameStation(as: broadcast) {
            self.track = track.with(radio: broadcast)
        } else {
            track = broadcast
        }
        #if os(iOS)
        if let activity, activity.id == RadioRemote.endedActivity { await end() }
        let live = enabled && server != nil && ["FM", "DAB"].contains(broadcast?.source ?? "")
        for existing in Activity<RadioAttributes>.activities {
            if live, existing.attributes.server == server?.origin.absoluteString, activity == nil {
                activity = existing
            } else if existing.id != activity?.id {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
        }
        if !live || activity?.attributes.server != server?.origin.absoluteString {
            await end()
        }
        #endif
        guard let broadcast else { return }
        while !Task.isCancelled {
            let value = await playlist.current(broadcast)
            guard !Task.isCancelled else { return }
            track = value
            #if os(iOS)
            if live, let server { await update(server, value) }
            #endif
            try? await Task.sleep(for: .seconds(15))
        }
    }

    #if os(iOS)
    private func end() async {
        registration?.cancel()
        registration = nil
        if let (server, token) = subscription {
            Task { try? await server.activity(token: token, remove: true) }
        }
        subscription = nil
        activityStatus = nil
        let previous = activity
        activity = nil
        await previous?.end(nil, dismissalPolicy: .immediate)
    }

    private func update(_ server: RadioServer, _ value: NowPlaying) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            activityStatus = "Allow Live Activities in iOS Settings."
            return
        }
        // The last read can be older than a tap on the volume bar.
        var value = value
        if let tapped = RadioRemote.tappedVolume { value.volume = tapped }
        let content = ActivityContent(state: value, staleDate: Date().addingTimeInterval(300))
        do {
            if activity == nil {
                let attributes = RadioAttributes(server: server.origin.absoluteString)
                do {
                    activity = try Activity.request(attributes: attributes, content: content, pushType: .token)
                } catch {
                    activity = try Activity.request(attributes: attributes, content: content)
                }
            }
            guard let activity, activity.activityState == .active || activity.activityState == .stale else { return }
            if registration == nil {
                if activityStatus == nil { activityStatus = "Updating while the app is open." }
                registration = Task {
                    if let token = activity.pushToken { await register(token, server) }
                    for await token in activity.pushTokenUpdates {
                        guard !Task.isCancelled else { break }
                        await register(token, server)
                    }
                }
            }
            if activity.content.state != value || (activity.content.staleDate?.timeIntervalSinceNow ?? 0) < 120 {
                await activity.update(content)
            }
        } catch { activityStatus = error.localizedDescription }
    }

    private func register(_ data: Data, _ server: RadioServer) async {
        let token = data.map { String(format: "%02x", $0) }.joined()
        if subscription?.1 == token { return }
        do {
            try await server.activity(token: token, remove: false)
            guard !Task.isCancelled else {
                try? await server.activity(token: token, remove: true)
                return
            }
            subscription = (server, token)
            activityStatus = "Registered for background updates."
        } catch {
            guard !Task.isCancelled else { return }
            activityStatus = "Foreground updates only. " + error.localizedDescription
            // The next round tries again, for example after the server was restarted.
            registration?.cancel()
            registration = nil
        }
    }
    #endif
}
