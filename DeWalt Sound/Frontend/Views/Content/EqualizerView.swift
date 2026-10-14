//
//  EqualizerView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct EqualizerView: View {
    let controller: RadioBluetoothController
    let perform: CommandPerformer

    @State private var bass = 0.0
    @State private var middle = 0.0
    @State private var treble = 0.0
    @State private var isEditing = false

    private var canControl: Bool {
        controller.connectionState == .authorized && controller.radioState.audioParameters != nil
    }

    var body: some View {
        Form {
            if !controller.radioStateIsLive, controller.radioState.audioParameters != nil {
                Section {
                    Label(
                        "These are the last settings received from the radio.",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }

            Section("Tone") {
                equalizerSlider("Bass", value: $bass)
                equalizerSlider("Middle", value: $middle)
                equalizerSlider("Treble", value: $treble)
            }

            Section {
                presetButton(.indoor, title: "Indoor", icon: "house")
                presetButton(.outdoor, title: "Outdoor", icon: "tree")
            } header: {
                Text("Presets")
            } footer: {
                Text("Each change preserves the radio’s confirmed volume and the other tone values.")
            }

            if controller.radioState.audioParameters == nil {
                Section {
                    ContentUnavailableView(
                        "Equalizer Unavailable",
                        systemImage: "slider.horizontal.3",
                        description: Text("Connect to the radio and wait for its audio settings.")
                    )
                }
            }
        }
        .navigationTitle("Equalizer")
        .onChange(of: controller.radioState.audioParameters, initial: true) { _, parameters in
            guard !isEditing, let parameters else { return }
            bass = Double(parameters.bass)
            middle = Double(parameters.middle)
            treble = Double(parameters.treble)
        }
    }

    private func equalizerSlider(_ title: String, value: Binding<Double>) -> some View {
        LabeledContent {
            HStack {
                Slider(
                    value: value,
                    in: 0...8,
                    step: 1,
                    onEditingChanged: { editing in
                        isEditing = editing
                        if !editing {
                            perform {
                                try await controller.setEqualizer(
                                    bass: Int(bass),
                                    middle: Int(middle),
                                    treble: Int(treble)
                                )
                            }
                        }
                    }
                )
                .accessibilityLabel(title)
                Text("\(Int(value.wrappedValue))")
                    .monospacedDigit()
                    .frame(width: 18, alignment: .trailing)
            }
            .frame(maxWidth: 260)
        } label: {
            Text(title)
        }
        .disabled(!canControl)
    }

    private func presetButton(
        _ preset: EqualizerPreset,
        title: String,
        icon: String
    ) -> some View {
        Button {
            perform { try await controller.applyEqualizerPreset(preset) }
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                if controller.radioState.equalizerPreset == preset {
                    Image(systemName: "checkmark")
                }
            }
        }
        .disabled(!canControl)
    }
}
