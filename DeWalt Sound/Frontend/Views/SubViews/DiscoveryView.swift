//
//  DiscoveryView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct DiscoveryView: View {
    let controller: RadioBluetoothController
    @Binding var authorizationCode: String
    @Binding var errorMessage: String?
    let dismiss: () -> Void
    let perform: CommandPerformer

    var body: some View {
        if controller.connectionState == .authorizationCodeRequired {
            AuthorizationView(
                code: $authorizationCode,
                submit: submitAuthorization,
                disconnect: {
                    perform { await controller.disconnect() }
                    dismiss()
                }
            )
        } else {
            NavigationStack {
                List {
                    if let displayedError {
                        errorSection(displayedError)
                    }
                    bluetoothStatus
                    discoveredRadios
                }
                .navigationTitle("Choose a Radio")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            if controller.connectionState == .scanning {
                                controller.stopScanning()
                            }
                            dismiss()
                        }
                    }
                }
                .task {
                    startScanningIfPossible()
                }
            }
        }
    }

    private func errorSection(_ message: String) -> some View {
        Section("Connection Problem") {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)

            if case .failed = controller.connectionState, controller.connectedRadio != nil {
                Button("Retry Authorization") {
                    clearError()
                    perform { try await controller.retryAuthorization() }
                }
                Button("Enter a New PIN") {
                    clearError()
                    perform { try await controller.pairWithNewCode() }
                }
            } else if controller.bluetoothAvailability == .poweredOn {
                Button("Scan Again") {
                    clearError()
                    if controller.connectionState == .scanning {
                        controller.stopScanning()
                    }
                    perform { try controller.startScanning() }
                }
            }

            Button("Dismiss", role: .cancel) {
                clearError()
            }
        }
    }

    @ViewBuilder
    private var bluetoothStatus: some View {
        Section {
            switch controller.bluetoothAvailability {
            case .poweredOn:
                HStack {
                    Label(
                        controller.connectionState == .scanning ? "Looking for compatible radios…" : "Ready to scan",
                        systemImage: "antenna.radiowaves.left.and.right"
                    )
                    Spacer()
                    if controller.connectionState == .scanning {
                        ProgressView()
                    }
                }
            case .poweredOff:
                Label("Turn on Bluetooth to discover radios.", systemImage: "bluetooth.slash")
            case .unauthorized:
                Label("Allow Bluetooth access in Settings to discover radios.", systemImage: "exclamationmark.triangle")
            case .unsupported:
                Label("Bluetooth Low Energy is not available on this device.", systemImage: "exclamationmark.triangle")
            default:
                HStack {
                    Text(controller.bluetoothAvailability.description)
                    Spacer()
                    ProgressView()
                }
            }

            if controller.bluetoothAvailability == .poweredOn {
                Button(controller.connectionState == .scanning ? "Stop Scanning" : "Scan Again") {
                    if controller.connectionState == .scanning {
                        controller.stopScanning()
                    } else {
                        perform { try controller.startScanning() }
                    }
                }
                .disabled(controller.connectedRadio != nil)
            }
        }
    }

    @ViewBuilder
    private var discoveredRadios: some View {
        Section("Nearby Radios") {
            if controller.discoveredRadios.isEmpty {
                ContentUnavailableView(
                    "No Radios Found",
                    systemImage: "radio",
                    description: Text("Make sure the radio is powered on and nearby, then try again.")
                )
            } else {
                ForEach(controller.discoveredRadios) { radio in
                    Button {
                        perform { try await controller.connect(to: radio.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: signalImage(for: radio.rssi))
                                .foregroundStyle(.tint)
                                .frame(width: 24)
                            Text(radio.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            if controller.connectedRadio?.id == radio.id {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(controller.connectedRadio != nil)
                }
            }
        }
    }

    private func startScanningIfPossible() {
        guard controller.bluetoothAvailability == .poweredOn,
              controller.connectedRadio == nil,
              controller.connectionState != .scanning
        else { return }
        perform { try controller.startScanning() }
    }

    private func submitAuthorization() {
        let code = authorizationCode
        authorizationCode = ""
        perform { try await controller.submitAuthorizationCode(code) }
    }

    private var displayedError: String? {
        if let errorMessage { return errorMessage }
        if let lastError = controller.lastError { return lastError }
        if case let .failed(message) = controller.connectionState { return message }
        return nil
    }

    private func clearError() {
        errorMessage = nil
        controller.clearLastError()
    }

    private func signalImage(for rssi: Int) -> String {
        if rssi >= -60 { return "wifi" }
        if rssi >= -75 { return "wifi.exclamationmark" }
        return "dot.radiowaves.left.and.right"
    }
}
