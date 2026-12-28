import ActivityKit
import AppIntents
import DeWaltSoundKit
import SwiftUI
import WidgetKit

@main
struct RadioWidgets: WidgetBundle {
    var body: some Widget {
        LiveRadio()
        PowerControl()
    }
}

/// Added by the user in Control Center, on the Lock Screen or to the Action button.
struct PowerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RadioPower") {
            ControlWidgetButton(action: ToggleRadioPower()) {
                Label("Radio On/Off", systemImage: "power")
            }
        }
        .displayName("Radio On/Off")
        .description("Turns the radio on or off over Wi-Fi.")
    }
}

struct LiveRadio: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RadioAttributes.self) { context in
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.title2)
                        .frame(width: 46, height: 46)
                        .background(.yellow.gradient, in: .rect(cornerRadius: 11))
                        .foregroundStyle(.black)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.isStale ? "Last updated · DEWALT" : "DEWALT · \(context.state.source)")
                            .font(.caption2.bold()).foregroundStyle(.yellow)
                        Text(context.state.headline).font(.headline)
                        Text(context.state.detail).font(.subheadline).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                    Status(state: context.state, isStale: context.isStale)
                }
                SongProgress(state: context.state)
                VolumeBar(volume: context.state.volume)
            }
            .padding(14).foregroundStyle(.white)
            .widgetURL(URL(string: "dewalt-sound://player"))
            .activityBackgroundTint(.black.opacity(0.9))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.source, systemImage: "waveform").foregroundStyle(.yellow)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Status(state: context.state, isStale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        VStack(spacing: 0) {
                            Text(context.state.headline).font(.headline)
                            Text(context.state.detail).font(.subheadline).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        SongProgress(state: context.state)
                        VolumeBar(volume: context.state.volume)
                    }
                }
            } compactLeading: {
                Image(systemName: context.isStale ? "clock" : "waveform").foregroundStyle(.yellow)
            } compactTrailing: {
                Text(context.state.station).font(.caption.bold()).lineLimit(1).frame(maxWidth: 68)
            } minimal: {
                Image(systemName: context.isStale ? "clock" : "radio").foregroundStyle(.yellow)
            }
            .widgetURL(URL(string: "dewalt-sound://player"))
        }
    }
}

private struct Status: View {
    let state: NowPlaying
    let isStale: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            connection
            if let volume = state.volume {
                Text("Volume \(volume)")
                    .font(.caption.bold()).monospacedDigit()
                    .contentTransition(.numericText(value: Double(volume)))
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    @ViewBuilder private var connection: some View {
        if isStale {
            Image(systemName: "clock").accessibilityLabel("Not up to date")
        } else if let battery = state.battery {
            HStack(spacing: 3) {
                Text("\(battery)%").monospacedDigit()
                Image(systemName: symbol(battery))
            }
            .font(.caption)
            .foregroundStyle(battery <= 20 ? .red : .secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Radio battery \(battery)%")
        } else {
            Image(systemName: "wifi").accessibilityHidden(true)
        }
    }

    private func symbol(_ battery: Int) -> String {
        switch battery {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

/// Moves by itself between updates. Hidden when the length of the song is unknown.
private struct SongProgress: View {
    let state: NowPlaying

    var body: some View {
        if let start = state.startedAt, let end = state.endsAt, start < end {
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
                .tint(.yellow)
                .accessibilityHidden(true)
        }
    }
}

/// Live Activities do not support a slider. Each tenth of this bar is a button that sets its volume at once.
private struct VolumeBar: View {
    let volume: Int?
    private static let maximum = 31
    private static let parts = 10

    var body: some View {
        HStack(spacing: 6) {
            step(-1, "speaker.minus.fill", "Volume down")
            HStack(spacing: 0) {
                ForEach(1...Self.parts, id: \.self) { part in
                    let target = Int((Double(part * Self.maximum) / Double(Self.parts)).rounded())
                    Button(intent: SetVolume(volume: target)) {
                        Color.clear
                            .overlay(alignment: .trailing) {
                                if part < Self.parts { Color.gray.opacity(0.5).frame(width: 1) }
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set volume to \(target)")
                }
            }
            .background {
                Color.white.opacity(0.18)
                Color.white.scaleEffect(x: Double(volume ?? 0) / Double(Self.maximum), anchor: .leading)
            }
            .clipShape(.rect(cornerRadius: 13))
            step(1, "speaker.plus.fill", "Volume up")
        }
        .frame(height: 40)
    }

    private func step(_ steps: Int, _ symbol: String, _ label: LocalizedStringKey) -> some View {
        Button(intent: ChangeVolume(steps: steps)) {
            Image(systemName: symbol)
                .font(.subheadline.bold())
                .frame(width: 32, height: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
