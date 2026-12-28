import DeWaltSoundKit
import SwiftUI
import WidgetKit

/// Reads the radio's state from the server that the app uses.
enum RadioReader {
    struct NoServer: Error {}

    static func snapshot() async throws -> ServerSnapshot {
        guard let address = RadioShare.address else { throw NoServer() }
        return try await RadioServer(saved: address).snapshot()
    }
}

struct RadioEntry: TimelineEntry {
    enum State {
        case playing(NowPlaying), off, notConnected
    }

    let date: Date
    let state: State

    static let sample = RadioEntry(date: .now, state: .playing(
        NowPlaying(station: "Radio", source: "DAB", title: "Song", artist: "Artist", volume: 12, battery: 75)))
}

struct RadioTimeline: TimelineProvider {
    /// Only the widget that shows the song has to look it up.
    var showsSong = false

    func placeholder(in context: Context) -> RadioEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (RadioEntry) -> Void) {
        guard !context.isPreview else { return completion(.sample) }
        Task { completion(await entries()[0]) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<RadioEntry>) -> Void) {
        // iOS allows a widget a few dozen updates a day. Opening the app or using a control also updates it.
        Task { completion(Timeline(entries: await entries(), policy: .after(.now.addingTimeInterval(15 * 60)))) }
    }

    private func entries() async -> [RadioEntry] {
        guard let snapshot = try? await RadioReader.snapshot(), snapshot.isConnected else {
            return [RadioEntry(date: .now, state: .notConnected)]
        }
        guard snapshot.isOn else { return [RadioEntry(date: .now, state: .off)] }
        let radio = snapshot.radioState
        let station = radio.nowPlaying ?? NowPlaying(
            station: radio.status?.source?.description ?? "Radio", source: "DEWALT",
            volume: radio.audioParameters.map { Int($0.volume) }, battery: radio.status.map { Int($0.batteryLevel) })
        guard showsSong else { return [RadioEntry(date: .now, state: .playing(station))] }
        let song = await Playlist().current(station)
        let now = Date()
        guard song.title != nil else { return [RadioEntry(date: now, state: .playing(station))] }
        // Go back to the station when the song ends, because the next update can be much later.
        let end = max(song.endsAt ?? now.addingTimeInterval(240), now.addingTimeInterval(1))
        return [RadioEntry(date: now, state: .playing(song)), RadioEntry(date: end, state: .playing(station))]
    }
}

/// The line of text next to the date, or the wide widget below the clock.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RadioNowPlaying", provider: RadioTimeline(showsSong: true)) { entry in
            NowPlayingView(state: entry.state).lockScreen()
        }
        .configurationDisplayName("Now Playing")
        .description("The station and song on the radio.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular])
    }
}

struct VolumeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RadioVolume", provider: RadioTimeline()) { entry in
            RadioGauge(state: entry.state, name: "Radio volume", symbol: "speaker.wave.2.fill",
                       maximum: 31, value: \.volume).lockScreen()
        }
        .configurationDisplayName("Radio Volume")
        .description("The volume of the radio.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RadioBattery", provider: RadioTimeline()) { entry in
            RadioGauge(state: entry.state, name: "Radio battery", symbol: "battery.100percent",
                       maximum: 100, value: \.battery).lockScreen()
        }
        .configurationDisplayName("Radio Battery")
        .description("The battery level of the radio.")
        .supportedFamilies([.accessoryCircular])
    }
}

private extension View {
    func lockScreen() -> some View {
        containerBackground(.clear, for: .widget).widgetURL(URL(string: "dewalt-sound://player"))
    }
}

private struct NowPlayingView: View {
    @Environment(\.widgetFamily) private var family
    let state: RadioEntry.State

    var body: some View {
        switch state {
        case .playing(let radio) where family == .accessoryInline:
            // The width differs per iPhone, so this shows as much as fits.
            ViewThatFits {
                if let title = radio.title {
                    Label("\(radio.station) · \(title)", systemImage: "radio")
                    Label(title, systemImage: "radio")
                }
                Label(radio.station, systemImage: "radio")
            }
        case .playing(let radio):
            VStack(alignment: .leading, spacing: 1) {
                Label(radio.station, systemImage: "radio").font(.headline).widgetAccentable()
                Text(radio.title ?? radio.source)
                if let artist = radio.artist { Text(artist).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .off:
            Label("Radio off", systemImage: "radio")
        case .notConnected:
            Label("Radio not connected", systemImage: "wifi.slash")
        }
    }
}

private struct RadioGauge: View {
    let state: RadioEntry.State
    let name: LocalizedStringKey
    let symbol: String
    let maximum: Int
    let value: KeyPath<NowPlaying, Int?>

    var body: some View {
        if case .playing(let radio) = state, let value = radio[keyPath: value] {
            Gauge(value: Double(min(value, maximum)), in: 0...Double(maximum)) {
                Image(systemName: symbol)
            } currentValueLabel: {
                Text("\(value)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel(name)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: isOff ? "power" : "wifi.slash").font(.title3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isOff ? "Radio off" : "Radio not connected")
        }
    }

    private var isOff: Bool {
        if case .off = state { true } else { false }
    }
}
