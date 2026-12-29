//
//  RadioView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct RadioView: View {
    let controller: RadioSession
    let perform: CommandPerformer

    @State private var draftFrequency = 9_870.0
    @State private var isEditingFrequency = false

    private var source: RadioSource? {
        controller.isPoweredOn == false ? .off : controller.radioState.status?.source
    }
    private var canControl: Bool { controller.connectionState == .authorized }
    private var isPoweredOn: Bool { controller.isPoweredOn == true }
    private var nowPlayingTitle: String { controller.radioStateIsLive ? "Now Playing" : "Last Played" }

    private var staleMessage: String {
        if controller.networkError != nil { return "The server cannot be reached, so it is unknown whether the radio is on." }
        return switch controller.connectionState {
        case .disconnected, .scanning, .connecting: "Not connected to the radio. It may be off or out of range."
        case .authorized: "Waiting for the radio to report its state."
        default: "Not connected to the radio."
        }
    }

    var body: some View {
        List {
            if !controller.radioStateIsLive, hasLastKnownState {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(staleMessage)
                            if let date = controller.radioStateDate {
                                Text("Last information: \(date.formatted(.relative(presentation: .named)))")
                                    .font(.caption)
                            }
                        }
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }

            switch source {
            case .dab:
                dabContent
            case .fm:
                fmContent
            case .bluetooth:
                simpleSourceContent(
                    title: "Bluetooth",
                    icon: "airplay.audio",
                    detail: "Audio playback and track controls remain managed by the connected source."
                )
            case .auxiliary:
                simpleSourceContent(
                    title: "AUX",
                    icon: "cable.connector",
                    detail: "Use the connected device to control playback."
                )
            case .am:
                simpleSourceContent(
                    title: "AM",
                    icon: "radio",
                    detail: "AM controls are not exposed for this DEWALT EU radio."
                )
            case .off:
                simpleSourceContent(
                    title: "Radio Off",
                    icon: "power",
                    detail: "Choose a source to start listening."
                )
            case nil:
                Section {
                    ContentUnavailableView(
                        "No Radio State",
                        systemImage: "radio",
                        description: Text("Connect a radio to view and control its current source.")
                    )
                }
            }
        }
        .navigationTitle(navigationTitle)
        .toolbar {
            #if os(macOS)
            ToolbarItem {
                sourceMenu
            }
            #else
            ToolbarItem(placement: .topBarTrailing) {
                sourceMenu
            }
            #endif
            ToolbarItem(placement: .primaryAction) {
                Button {
                    perform { try await controller.setPower(!isPoweredOn) }
                } label: {
                    Label("Power", systemImage: "power")
                }
                .buttonStyle(.glassProminent)
                .tint(isPoweredOn ? Color.accentColor : Color.secondary)
                .disabled(!canControl)
            }
        }
        .onChange(of: controller.radioState.currentFMStation?.frequencyHundredthsMHz, initial: true) {
            _, frequency in
            guard !isEditingFrequency, let frequency, frequency > 0 else { return }
            draftFrequency = Double(frequency)
        }
        .task(id: source == .dab && canControl) {
            guard source == .dab, canControl else { return }
            perform { try await controller.requestDABStationList() }
        }
    }

    private var navigationTitle: String {
        switch source {
        case .bluetooth: "Bluetooth"
        case .auxiliary: "AUX"
        default: "Radio"
        }
    }

    private var hasLastKnownState: Bool {
        controller.radioState.status != nil ||
        controller.radioState.audioParameters != nil ||
        controller.radioState.currentFMStation != nil ||
        controller.radioState.currentDABStation != nil
    }

    private var sourceMenu: some View {
        Menu {
            ForEach([RadioSource.dab, .fm, .bluetooth, .auxiliary], id: \.self) { item in
                Button {
                    perform { try await controller.setSource(item) }
                } label: {
                    Label(item.title, systemImage: item.systemImage)
                }
            }
        } label: {
            Label(source?.title ?? "Source", systemImage: source?.systemImage ?? "waveform")
        }
        .disabled(!canControl)
        .accessibilityLabel("Choose audio source")
    }

    @ViewBuilder
    private var dabContent: some View {
        Section(nowPlayingTitle) {
            HStack(spacing: 14) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title2.bold())
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(Color.accentColor.gradient, in: .rect(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text("DAB · " + (controller.wifi ? "Wi-Fi" : "Bluetooth"))
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text(controller.radioState.currentDABStation?.name ?? "DAB")
                        .font(.title2.weight(.semibold))
                    if let station = controller.radioState.currentDABStation,
                       station.name.isEmpty {
                        Text("Station \(station.stationIndex)")
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    perform { try await controller.toggleCurrentDABFavorite() }
                } label: {
                    Image(systemName: isCurrentDABFavorite ? "star.fill" : "star")
                }
                .buttonStyle(.plain)
                .disabled(!canControl || controller.radioState.currentDABStation == nil)
                .accessibilityLabel(isCurrentDABFavorite ? "Remove favorite" : "Add favorite")
            }
        }

        Section("Stations") {
            if controller.radioState.dabStations.isEmpty {
                Text("No DAB stations have been received yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(controller.radioState.dabStations) { station in
                    Button {
                        perform { try await controller.selectDABStation(index: station.stationIndex) }
                    } label: {
                        HStack {
                            Text(station.name.isEmpty ? "Station \(station.stationIndex)" : station.name)
                                .foregroundStyle(station.isActive ? .primary : .secondary)
                            Spacer()
                            if controller.radioState.currentDABStation?.stationIndex == station.stationIndex {
                                Image(systemName: "waveform")
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityLabel("Selected station")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!canControl || !station.isActive)
                }
            }

        }
        Section {
            Button {
                perform { try await controller.scanDAB() }
            } label: {
                Label("Scan for DAB Stations", systemImage: "antenna.radiowaves.left.and.right")
            }
            .disabled(!canControl)

            Button {
                perform { try await controller.requestDABStationList() }
            } label: {
                Label("Refresh Station List", systemImage: "arrow.clockwise")
            }
            .disabled(!canControl)
        }
        .tint(.primary)
    }

    @ViewBuilder
    private var fmContent: some View {
        Section(nowPlayingTitle) {
            HStack(spacing: 14) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title2.bold())
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(Color.accentColor.gradient, in: .rect(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    if let name = controller.radioState.currentFMStation?.name {
                        Text(name)
                            .font(.title2.weight(.semibold))
                    }
                    Text(controller.radioState.currentFMStation?.formattedFrequency ?? "FM")
                        .font(controller.radioState.currentFMStation?.name == nil ? .title2.weight(.semibold) : .body)
                        .foregroundStyle(controller.radioState.currentFMStation?.name == nil ? .primary : .secondary)
                }
                Spacer()
                Button {
                    perform { try await controller.storeCurrentFMFavorite() }
                } label: {
                    Image(systemName: isCurrentFMFavorite ? "star.fill" : "star")
                }
                .buttonStyle(.plain)
                .disabled(
                    !canControl ||
                    controller.radioState.currentFMStation == nil ||
                    isCurrentFMFavorite
                )
                .accessibilityLabel(isCurrentFMFavorite ? "Saved as radio preset" : "Save as radio preset")
            }
        }

        Section("Tuning") {
            HStack {
                Button {
                    perform { try await controller.scanFM(upward: false) }
                } label: {
                    Label("Seek Down", systemImage: "backward.end")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel("Seek down")

                Slider(
                    value: $draftFrequency,
                    in: 8_750...10_800,
                    step: 5,
                    onEditingChanged: { editing in
                        isEditingFrequency = editing
                        if !editing {
                            perform { try await controller.tuneFM(to: Int(draftFrequency)) }
                        }
                    }
                )
                .accessibilityLabel("FM frequency")
                .accessibilityValue(formattedDraftFrequency)

                Button {
                    perform { try await controller.scanFM(upward: true) }
                } label: {
                    Label("Seek Up", systemImage: "forward.end")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel("Seek up")
            }
            .disabled(!canControl)

            Text(formattedDraftFrequency)
                .font(.headline.monospacedDigit())
                .frame(maxWidth: .infinity)
        }
    }

    private func simpleSourceContent(title: String, icon: String, detail: String) -> some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.title2.weight(.semibold))
                Text(detail)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    private var formattedDraftFrequency: String {
        String(format: "%.2f MHz", draftFrequency / 100)
    }

    private var isCurrentFMFavorite: Bool {
        guard let current = controller.radioState.currentFMStation else { return false }
        return controller.radioState.fmPresets.contains {
            $0.frequencyHundredthsMHz == current.frequencyHundredthsMHz
        }
    }

    private var isCurrentDABFavorite: Bool {
        guard let current = controller.radioState.currentDABStation else { return false }
        return controller.radioState.dabPresets.contains { $0.stationIndex == current.stationIndex }
    }
}

struct VolumeControl: View {
    let controller: RadioSession
    let perform: CommandPerformer

    @State private var draftVolume = 0.0
    @State private var isEditing = false

    var body: some View {
        if let parameters = controller.radioState.audioParameters {
            HStack {
                Image(systemName: "speaker.fill")
                    .foregroundStyle(.secondary)
                Slider(
                    value: $draftVolume,
                    in: 0...31,
                    step: 1,
                    onEditingChanged: { editing in
                        isEditing = editing
                        if !editing {
                            perform { try await controller.setVolume(Int(draftVolume)) }
                        }
                    }
                )
                .accessibilityLabel("Volume")
                Text("\(Int(draftVolume))")
                    .monospacedDigit()
                    .frame(width: 26, alignment: .trailing)
            }
            .disabled(controller.connectionState != .authorized)
            .onChange(of: parameters.volume, initial: true) { _, volume in
                guard !isEditing else { return }
                draftVolume = Double(volume)
            }
        } else {
            Text("Volume becomes available when the radio reports its audio settings.")
                .foregroundStyle(.secondary)
        }
    }
}
