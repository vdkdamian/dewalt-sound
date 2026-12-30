import SwiftUI

/// Settings of the three numbered volume buttons in Control Center.
struct VolumePresetsView: View {
    @AppStorage(VolumePresets.restoreKey) private var restores = false
    @AppStorage(VolumePresets.secondsKey) private var seconds = VolumePresets.defaultSeconds

    var body: some View {
        Form {
            Section {
                ForEach(VolumePresets.numbers, id: \.self) { VolumePresetRow(number: $0) }
            } header: {
                Text("Volume")
            } footer: {
                Text("From 0 to 31. Add the buttons Radio Volume 1, 2 and 3 in Control Center.")
            }
            Section {
                Toggle("Restore Volume Automatically", isOn: $restores)
                if restores {
                    Stepper(value: $seconds, in: 30...900, step: 30) {
                        LabeledContent("Without Song Info") {
                            Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond))
                        }
                    }
                }
            } footer: {
                Text("The previous volume returns when the song ends. If the song or its length is unknown, it returns after the time you set here. The Raspberry Pi does this, so it needs a server newer than 1.4.0. If you change the volume yourself, it stays.")
            }
        }
        .navigationTitle("Volume Buttons")
    }
}

private struct VolumePresetRow: View {
    let number: Int
    @AppStorage private var volume: Int

    init(number: Int) {
        self.number = number
        _volume = AppStorage(wrappedValue: VolumePresets.defaultVolume(number), VolumePresets.key(number))
    }

    var body: some View {
        Stepper(value: $volume, in: 0...31) {
            LabeledContent {
                Text(volume, format: .number).monospacedDigit()
            } label: {
                Label("Button \(number)", systemImage: "\(number).circle.fill")
            }
        }
    }
}
