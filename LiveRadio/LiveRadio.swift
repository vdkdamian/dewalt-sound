import ActivityKit
import AppIntents
import DeWaltSoundKit
import SwiftUI
import WidgetKit

@main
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
                Controls(state: context.state)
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
                        Controls(state: context.state)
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

private struct Controls: View {
    let state: NowPlaying

    var body: some View {
        HStack(spacing: 8) {
            if state.canSkip == true {
                button(StepFavorite(forward: false), "backward.fill", "Previous favorite")
                button(StepFavorite(forward: true), "forward.fill", "Next favorite")
            }
            Spacer(minLength: 0)
            button(ChangeVolume(steps: -2), "speaker.minus.fill", "Volume down")
            if let volume = state.volume {
                Text("\(volume)")
                    .font(.subheadline.bold()).monospacedDigit()
                    .frame(minWidth: 22)
                    .contentTransition(.numericText(value: Double(volume)))
                    .accessibilityLabel("Volume \(volume)")
            }
            button(ChangeVolume(steps: 2), "speaker.plus.fill", "Volume up")
            Spacer(minLength: 0)
            button(TurnOffRadio(), "power", "Turn off radio")
        }
    }

    private func button(_ intent: some LiveActivityIntent, _ symbol: String, _ label: LocalizedStringKey) -> some View {
        Button(intent: intent) {
            Image(systemName: symbol)
                .font(.subheadline.bold())
                .frame(width: 40, height: 32)
                .background(.white.opacity(0.15), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
