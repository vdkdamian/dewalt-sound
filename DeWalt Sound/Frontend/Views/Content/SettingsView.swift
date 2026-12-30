//
//  SettingsView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct SettingsView: View {
    let controller: RadioSession
    let setup: () -> Void
    let playback: Playback
    @AppStorage("liveActivities") private var liveActivities = true
    let showDiscovery: () -> Void
    let perform: CommandPerformer

    var body: some View {
        Form {
            Section("Connection") {
                Button(action: setup) {
                    LabeledContent("Connect via", value: controller.wifi ? "Wi-Fi" : "Bluetooth")
                }
                if let server = controller.server {
                    if controller.shouldResume {
                        Button("Reconnect Server to Radio") { perform { try await controller.resume() } }
                    }
                    Text(server.origin.absoluteString).foregroundStyle(.secondary)
                    if let error = controller.networkError { Text(error).foregroundStyle(.red) }
                    if server.remote != nil, controller.networkError == nil {
                        LabeledContent("Reached", value: controller.away ? "Away from home" : "At home")
                    }
                    NavigationLink("Remote Access") { RemoteAccessView(controller: controller) }
                    #if os(iOS)
                    Toggle("Live Activities", isOn: $liveActivities)
                    Text(playback.activityStatus ?? "Show FM and DAB on the Lock Screen and Dynamic Island.")
                        .font(.caption).foregroundStyle(.secondary)
                    NavigationLink("Volume Buttons") { VolumePresetsView() }
                    #endif
                }
            }
            Section("Device") {
                if let radio = controller.connectedRadio ?? controller.lastKnownRadio {
                    LabeledContent("Radio", value: radio.name)
                }
                if let model = controller.model {
                    LabeledContent("Model identifier", value: model)
                }
                if let firmware = controller.firmware {
                    LabeledContent("Firmware identifier", value: firmware)
                }
                LabeledContent("Connection", value: controller.connectionState.description)
                if let power = controller.isPoweredOn {
                    LabeledContent("Power", value: power ? "On" : "Off")
                }
                if let status = controller.radioState.status {
                    LabeledContent("Battery level", value: "\(status.batteryLevel)%")
                }
                if !controller.radioStateIsLive,
                   controller.radioState.status != nil {
                    Label("Device values are from the last connection.", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(controller.wifi ? "Server Bluetooth" : "Bluetooth") {
                LabeledContent("Availability", value: controller.bluetoothAvailability.description)

                Button {
                    showDiscovery()
                } label: {
                    Label("Discover Nearby Radios", systemImage: "antenna.radiowaves.left.and.right")
                }

                if controller.connectedRadio != nil {
                    Button {
                        Task {
                            await controller.disconnect()
                            showDiscovery()
                        }
                    } label: {
                        Label("Connect to Another Radio", systemImage: "arrow.triangle.2.circlepath")
                    }

                    Button("Disconnect", role: .destructive) {
                        perform { await controller.disconnect() }
                    }
                    .disabled(controller.connectionState == .disconnecting)
                }
            }

            Section("Application") {
                LabeledContent("Name", value: "DEWALT Sound")
                LabeledContent("Version", value: applicationVersion)
                Text("Control supported DEWALT TSTAK radio sources, stations, presets, volume, and equalizer settings via Bluetooth or Wi-Fi.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
    }

    private var applicationVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return switch (version, build) {
        case let (version?, build?): "\(version) (\(build))"
        case let (version?, nil): version
        default: "Unavailable"
        }
    }
}
