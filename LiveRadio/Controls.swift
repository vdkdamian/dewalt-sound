import AppIntents
import DeWaltSoundKit
import SwiftUI
import WidgetKit

// Added by the user in Control Center, to the corners of the Lock Screen or to the Action button.

struct PowerControl: ControlWidget {
    private struct Provider: ControlValueProvider {
        let previewValue = true

        func currentValue() async throws -> Bool {
            try await RadioReader.snapshot().isOn
        }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RadioPower", provider: Provider()) { isOn in
            ControlWidgetToggle("Radio", isOn: isOn, action: SetRadioPower()) { isOn in
                Label(isOn ? "On" : "Off", systemImage: isOn ? "radio.fill" : "radio")
            }
            .tint(.yellow)
        }
        .displayName("Radio On/Off")
        .description("Turns the radio on or off through the Raspberry Pi.")
    }
}

struct NextFavoriteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RadioNextFavorite") {
            ControlWidgetButton(action: NextFavorite()) {
                Label("Next Favorite", systemImage: "forward.end.fill")
            }
        }
        .displayName("Next Favorite")
        .description("Plays the next favorite station on the radio.")
    }
}

struct VolumeUpControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RadioVolumeUp") {
            ControlWidgetButton(action: ChangeVolume(steps: 2)) {
                Label("Radio Louder", systemImage: "speaker.plus.fill")
            }
        }
        .displayName("Radio Louder")
        .description("Turns up the volume of the radio.")
    }
}

struct VolumeDownControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RadioVolumeDown") {
            ControlWidgetButton(action: ChangeVolume(steps: -2)) {
                Label("Radio Quieter", systemImage: "speaker.minus.fill")
            }
        }
        .displayName("Radio Quieter")
        .description("Turns down the volume of the radio.")
    }
}

/// Separate from RadioWidgets because a bundle takes a limited number of widgets.
struct VolumePresetControls: WidgetBundle {
    var body: some Widget {
        VolumePreset1Control()
        VolumePreset2Control()
        VolumePreset3Control()
    }
}

struct VolumePreset1Control: ControlWidget {
    var body: some ControlWidgetConfiguration { volumePreset(1, "1.circle.fill", "Radio Volume 1") }
}

struct VolumePreset2Control: ControlWidget {
    var body: some ControlWidgetConfiguration { volumePreset(2, "2.circle.fill", "Radio Volume 2") }
}

struct VolumePreset3Control: ControlWidget {
    var body: some ControlWidgetConfiguration { volumePreset(3, "3.circle.fill", "Radio Volume 3") }
}

private func volumePreset(_ number: Int, _ symbol: String, _ name: LocalizedStringResource) -> some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "RadioVolumePreset\(number)") {
        ControlWidgetButton(action: ApplyVolumePreset(number: number)) {
            Label { Text(name) } icon: { Image(systemName: symbol) }
        }
    }
    .displayName(name)
    .description("Sets the volume that you chose in the settings of the app.")
}
