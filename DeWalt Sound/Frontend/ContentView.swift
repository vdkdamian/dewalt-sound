//
//  ContentView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 13/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct ContentView: View {
    @State private var controller = RadioBluetoothController()
    @State private var authorizationCode = ""
    @State private var draftVolume = 0.0
    @State private var isEditingVolume = false
    @State private var commandError: String?
    
    var body: some View {
        NavigationStack {
            List {
                bluetoothSection
                discoverySection
                connectionSection
                if controller.connectionState == .authorized {
                    radioStateSection
                    volumeSection
                }
                if let error = commandError ?? controller.lastError {
                    errorSection(error)
                }
            }
            .navigationTitle("DEWALT Sound")
            .sheet(isPresented: authorizationPresented) {
                AuthorizationView(
                    code: $authorizationCode,
                    submit: {
                        let code = authorizationCode
                        authorizationCode = ""
                        perform { try await controller.submitAuthorizationCode(code) }
                    },
                    disconnect: {
                        perform { await controller.disconnect() }
                    }
                )
                .interactiveDismissDisabled()
            }
            .onChange(of: controller.radioState.audioParameters?.volume) { _, newVolume in
                guard !isEditingVolume, let newVolume else { return }
                draftVolume = Double(newVolume)
            }
        }
    }
    
    private var bluetoothSection: some View {
        Section("Bluetooth") {
            LabeledContent("Availability", value: controller.bluetoothAvailability.description)
            HStack {
                Button(controller.connectionState == .scanning ? "Stop scanning" : "Scan for radios") {
                    if controller.connectionState == .scanning {
                        controller.stopScanning()
                    } else {
                        perform { try controller.startScanning() }
                    }
                }
                .disabled(
                    controller.bluetoothAvailability != .poweredOn ||
                    (controller.connectedRadio != nil && controller.connectionState != .disconnected)
                )
                Spacer()
                if controller.connectionState == .scanning {
                    ProgressView()
                }
            }
        }
    }
    
    private var discoverySection: some View {
        Section("Nearby compatible radios") {
            if controller.discoveredRadios.isEmpty {
                Text(controller.connectionState == .scanning ? "Looking for DEWALT radios…" : "No radios discovered yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(controller.discoveredRadios) { radio in
                    Button {
                        perform { try await controller.connect(to: radio.id) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(radio.name)
                                    .foregroundStyle(.primary)
                                Text(radio.id.uuidString)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("\(radio.rssi) dBm")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(controller.connectedRadio != nil)
                }
            }
        }
    }
    
    private var connectionSection: some View {
        Section("Connection") {
            LabeledContent("Status", value: controller.connectionState.description)
            if let radio = controller.connectedRadio {
                LabeledContent("Radio", value: radio.name)
                Button("Disconnect", role: .destructive) {
                    perform { await controller.disconnect() }
                }
                .disabled(controller.connectionState == .disconnecting)
            }
            if case .failed = controller.connectionState, controller.connectedRadio != nil {
                Button("Retry with saved PIN") {
                    perform { try await controller.retryAuthorization() }
                }
                Button("Enter a new PIN") {
                    perform { try await controller.pairWithNewCode() }
                }
            }
        }
    }
    
    private var radioStateSection: some View {
        Section("Radio state") {
            if let status = controller.radioState.status {
                LabeledContent(
                    "Audio source",
                    value: status.source?.description ?? "Unknown (\(status.rawSource))"
                )
                LabeledContent("Battery level (raw)", value: String(status.batteryLevel))
                LabeledContent("Status byte 4 (raw)", value: String(status.ambiguousStatus))
            }
            if let power = controller.radioState.isPoweredOn {
                LabeledContent("Power", value: power ? "On" : "Off")
            }
            if let information = controller.radioState.rawInformation {
                LabeledContent("Information packet", value: information.hexadecimalString)
            }
            if controller.radioState.status == nil,
               controller.radioState.isPoweredOn == nil,
               controller.radioState.rawInformation == nil {
                Text("Waiting for state records from the radio…")
                    .foregroundStyle(.secondary)
            }
            Button("Request current state") {
                perform { try await controller.requestCurrentState() }
            }
        }
    }
    
    private var volumeSection: some View {
        Section("Volume") {
            if let parameters = controller.radioState.audioParameters {
                HStack {
                    Slider(
                        value: $draftVolume,
                        in: 0...31,
                        step: 1,
                        onEditingChanged: { editing in
                            isEditingVolume = editing
                            if editing {
                                draftVolume = Double(parameters.volume)
                            } else {
                                let volume = Int(draftVolume)
                                perform { try await controller.setVolume(volume) }
                            }
                        }
                    )
                    Text("\(Int(draftVolume))")
                        .monospacedDigit()
                        .frame(width: 24, alignment: .trailing)
                }
                Text("EQ values are preserved from the last confirmed radio response.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Volume becomes available after audio parameters are received.")
                    .foregroundStyle(.secondary)
            }
        }
    }
    
    private func errorSection(_ error: String) -> some View {
        Section("Error") {
            Text(error)
                .foregroundStyle(.red)
            Button("Dismiss") {
                commandError = nil
                controller.clearLastError()
            }
        }
    }
    
    /// Runs a controller command and surfaces what it throws in the error section.
    private func perform(_ command: @escaping () async throws -> Void) {
        commandError = nil
        Task {
            do {
                try await command()
            } catch is CancellationError {
                // The connection was closed or replaced on purpose while the command was pending.
            } catch {
                commandError = error.localizedDescription
            }
        }
    }
    
    private var authorizationPresented: Binding<Bool> {
        Binding(
            get: { controller.connectionState == .authorizationCodeRequired },
            set: { _ in }
        )
    }
}

#Preview {
    ContentView()
}

