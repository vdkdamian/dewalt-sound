import ActivityKit
import DeWaltSoundKit
import SwiftUI
import WidgetKit

@main
struct LiveRadio: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RadioAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.title)
                    .frame(width: 56, height: 56)
                    .background(.yellow.gradient, in: .rect(cornerRadius: 13))
                    .foregroundStyle(.black)
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.isStale ? "Last updated · DEWALT" : "DEWALT · \(context.state.source)")
                        .font(.caption2.bold()).foregroundStyle(.yellow)
                    Text(context.state.headline).font(.headline)
                    Text(context.state.detail).font(.subheadline).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer()
                Image(systemName: context.isStale ? "clock" : "wifi")
            }
            .padding().foregroundStyle(.white)
            .widgetURL(URL(string: "dewalt-sound://player"))
            .activityBackgroundTint(.black.opacity(0.9))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.source, systemImage: "waveform").foregroundStyle(.yellow)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.isStale ? "clock" : "wifi")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack {
                        Text(context.state.headline).font(.headline)
                        Text(context.state.detail).foregroundStyle(.secondary)
                    }.lineLimit(1)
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
