import SwiftUI

/// Settings of the three numbered volume buttons in Control Center.
struct VolumePresetsView: View {
    @AppStorage(VolumePresets.secondsKey) private var seconds = VolumePresets.defaultSeconds

    var body: some View {
        Form {
            ForEach(VolumePresets.numbers, id: \.self) { VolumePresetSection(number: $0) }
            Section {
                Stepper(value: $seconds, in: 30...900, step: 30) {
                    LabeledContent("Without Song Info") {
                        Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond))
                    }
                }
            } header: {
                Text("Automatic Restore")
            } footer: {
                Text("The previous volume returns when the song ends. If the song or its length is unknown, it returns after the time you set here. The Raspberry Pi does this, so it needs server 1.5.0 or later. If you change the volume yourself, it stays.")
            }
        }
        .navigationTitle("Volume Buttons")
    }
}

private struct VolumePresetSection: View {
    let number: Int
    @AppStorage private var volume: Int
    @AppStorage private var restores: Bool

    init(number: Int) {
        self.number = number
        _volume = AppStorage(wrappedValue: VolumePresets.defaultVolume(number), VolumePresets.key(number))
        _restores = AppStorage(wrappedValue: VolumePresets.defaultRestores, VolumePresets.restoreKey(number))
    }

    var body: some View {
        Section {
            Stepper(value: $volume, in: 0...31) {
                LabeledContent {
                    Text(volume, format: .number).monospacedDigit()
                } label: {
                    Label("Button \(number)", systemImage: "\(number).circle.fill")
                }
            }
            Toggle("Restore Automatically", isOn: $restores)
        }
    }
}
