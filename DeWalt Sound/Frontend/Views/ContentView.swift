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
    @State private var controller = RadioSession()
    @State private var selectedTab: AppTab = .radio
    @State private var isDiscoveryPresented = false
    @State private var expanded = false
    @State private var setup = false
    @State private var restored = false
    @State private var playback = Playback()
    @AppStorage("liveActivities") private var liveActivities = true
    @Environment(\.scenePhase) private var phase

    private struct PlaybackKey: Equatable {
        let broadcast: NowPlaying?
        let server: URL?
        let device: UUID?
        let enabled: Bool
        let active: Bool
    }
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
                        setup: { setup = true },
                        playback: playback,
                        showDiscovery: { isDiscoveryPresented = true },
                        perform: perform
                    )
                }
            }
        }
        #if os(iOS)
        .tabViewBottomAccessory(isEnabled: controller.broadcast != nil || controller.networkError != nil) { miniPlayer }
        #else
        .safeAreaInset(edge: .bottom) { miniPlayer.padding(.horizontal) }
        #endif
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ConnectionStatusAccessory(state: controller.connectionState)
        }
        .task {
            guard !restored else { return }
            await controller.restore()
            restored = true
            setup = !controller.configured
            if !setup { offerDiscovery() }
        }
        .task(id: phase == .active && restored ? controller.server?.origin : nil) {
            if phase == .active && restored { await controller.monitor() }
        }
        .task(id: PlaybackKey(broadcast: controller.broadcast, server: controller.server?.origin,
                              device: controller.server?.remote?.device, enabled: liveActivities, active: phase == .active && restored)) {
            guard phase == .active, restored else { return }
            await playback.follow(controller.broadcast, server: controller.server, enabled: liveActivities)
        }
        .onChange(of: phase) { previous, _ in
            // Widgets and controls become visible when the app is left or Control Center opens over it.
            if previous == .active { RadioShare.reloadWidgets() }
        }
        .onOpenURL { url in
            if url.scheme == "dewalt-sound", url.host == "player" { expanded = true }
        }
        .onChange(of: controller.broadcast) { _, value in
            if value == nil { expanded = false }
        }
        .sheet(isPresented: $setup, onDismiss: offerDiscovery) {
            ConnectionSetup(controller: controller) { setup = false }
        }
        .sheet(isPresented: $isDiscoveryPresented, onDismiss: {
            if controller.connectionState == .scanning { controller.stopScanning() }
        }) {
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
        .onChange(of: controller.connectionState) { _, state in
            if state == .authorized {
                isDiscoveryPresented = false
                authorizationCode = ""
                // The radio is connected after all, so an earlier connection error no longer applies.
                commandError = nil
            }
        }
    }

    @ViewBuilder private var miniPlayer: some View {
        if let error = controller.networkError {
            Button { setup = true } label: {
                Label(error, systemImage: "wifi.exclamationmark")
                    .font(.subheadline).lineLimit(2).padding(.horizontal)
            }.buttonStyle(.plain)
        } else if let broadcast = controller.broadcast {
            let track = playback.track.flatMap { $0.isSameStation(as: broadcast) ? $0 : nil }
            Player(track: track ?? broadcast, controller: controller, perform: perform, expanded: $expanded)
        }
    }

    private func offerDiscovery() {
        if controller.configured && !controller.hasConfiguredRadio && controller.connectedRadio == nil && controller.networkError == nil {
            isDiscoveryPresented = true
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
                !isDiscoveryPresented && !setup
            },
            set: { _ in }
        )
    }

    private var displayedError: String? {
        if let commandError { return commandError }
        if let lastError = controller.error { return lastError }
        if case let .failed(message) = controller.connectionState { return message }
        return nil
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { displayedError != nil && !isDiscoveryPresented && !setup },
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
