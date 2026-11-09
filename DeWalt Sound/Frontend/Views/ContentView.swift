//
//  ContentView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

enum AppTab: Hashable {
    case radio
    case favorites
    case equalizer
    case settings
}

typealias CommandPerformer = (@escaping () async throws -> Void) -> Void

struct ContentView: View {
    @State private var controller = RadioBluetoothController()
    @State private var selectedTab: AppTab = .radio
    @State private var isDiscoveryPresented = false
    @State private var didOfferFirstDiscovery = false
    @State private var authorizationCode = ""
    @State private var commandError: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(radioTabTitle, systemImage: radioTabIcon, value: AppTab.radio) {
                NavigationStack {
                    RadioView(controller: controller, perform: perform)
                }
            }

            if !controller.radioState.favorites.isEmpty {
                Tab("Favorites", systemImage: "star", value: AppTab.favorites) {
                    NavigationStack {
                        FavoritesView(controller: controller, perform: perform)
                    }
                }
            }

            Tab("Equalizer", systemImage: "slider.horizontal.3", value: AppTab.equalizer) {
                NavigationStack {
                    EqualizerView(controller: controller, perform: perform)
                }
            }

            Tab("Settings", systemImage: "gear", value: AppTab.settings) {
                NavigationStack {
                    SettingsView(
                        controller: controller,
                        showDiscovery: { isDiscoveryPresented = true },
                        perform: perform
                    )
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ConnectionStatusAccessory(state: controller.connectionState)
        }
        .sheet(isPresented: $isDiscoveryPresented) {
            DiscoveryView(
                controller: controller,
                authorizationCode: $authorizationCode,
                errorMessage: $commandError,
                dismiss: { isDiscoveryPresented = false },
                perform: perform
            )
            .presentationSizing(.page)
        }
        .sheet(isPresented: standaloneAuthorizationPresented) {
            AuthorizationView(
                code: $authorizationCode,
                submit: submitAuthorization,
                disconnect: { perform { await controller.disconnect() } }
            )
        }
        .alert("Radio unavailable", isPresented: errorPresented) {
            if case .failed = controller.connectionState, controller.connectedRadio != nil {
                Button("Retry") {
                    perform { try await controller.retryAuthorization() }
                }
            }
            Button("Discover Radios") {
                isDiscoveryPresented = true
            }
            Button("Dismiss", role: .cancel) {
                clearErrors()
            }
        } message: {
            Text(displayedError ?? "The radio could not complete the request.")
        }
        .onChange(of: controller.radioState.favorites.isEmpty) { _, isEmpty in
            if isEmpty, selectedTab == .favorites {
                selectedTab = .radio
            }
        }
        .onChange(of: controller.bluetoothAvailability, initial: true) { _, availability in
            guard !didOfferFirstDiscovery,
                  availability != .unknown,
                  !controller.hasConfiguredRadio
            else { return }
            didOfferFirstDiscovery = true
            isDiscoveryPresented = true
        }
        .onChange(of: controller.connectionState) { _, state in
            if state == .authorized {
                isDiscoveryPresented = false
                authorizationCode = ""
            }
        }
    }

    private var radioTabTitle: String {
        switch controller.radioState.status?.source {
        case .bluetooth: "Bluetooth"
        case .auxiliary: "AUX"
        default: "Radio"
        }
    }

    private var radioTabIcon: String {
        switch controller.radioState.status?.source {
        case .bluetooth: "airplay.audio"
        case .auxiliary: "cable.connector"
        default: "radio"
        }
    }

    private var standaloneAuthorizationPresented: Binding<Bool> {
        Binding(
            get: {
                controller.connectionState == .authorizationCodeRequired &&
                !isDiscoveryPresented
            },
            set: { _ in }
        )
    }

    private var displayedError: String? {
        if let commandError { return commandError }
        if let lastError = controller.lastError { return lastError }
        if case let .failed(message) = controller.connectionState { return message }
        return nil
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { displayedError != nil && !isDiscoveryPresented },
            set: { presented in
                if !presented { clearErrors() }
            }
        )
    }

    private func submitAuthorization() {
        let code = authorizationCode
        authorizationCode = ""
        perform { try await controller.submitAuthorizationCode(code) }
    }

    private func clearErrors() {
        commandError = nil
        controller.clearLastError()
    }

    private func perform(_ command: @escaping () async throws -> Void) {
        commandError = nil
        Task {
            do {
                try await command()
            } catch is CancellationError {
                // A deliberate disconnect or a replacement connection superseded this command.
            } catch {
                commandError = error.localizedDescription
            }
        }
    }
}

#Preview {
    ContentView()
}
