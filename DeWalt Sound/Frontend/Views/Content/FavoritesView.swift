//
//  FavoritesView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct FavoritesView: View {
    let controller: RadioBluetoothController
    let perform: CommandPerformer

    private var canControl: Bool { controller.connectionState == .authorized }

    var body: some View {
        List {
            if !controller.radioStateIsLive {
                Section {
                    Label(
                        "Favorites are available from the last radio update. Reconnect to select or edit them.",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }

            if !controller.radioState.dabPresets.isEmpty {
                Section("DAB") {
                    ForEach(controller.radioState.dabPresets) { station in
                        favoriteRow(.dab(station))
                    }
                }
            }

            if !controller.radioState.fmPresets.isEmpty {
                Section("FM") {
                    ForEach(controller.radioState.fmPresets) { station in
                        favoriteRow(.fm(station))
                    }
                }
            }
        }
        .navigationTitle("Favorites")
    }

    private func favoriteRow(_ favorite: RadioFavorite) -> some View {
        Button {
            perform { try await controller.selectFavorite(favorite) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: favorite.source == .dab ? "dot.radiowaves.left.and.right" : "radio")
                    .foregroundStyle(.tint)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(for: favorite))
                        .foregroundStyle(.primary)
                    Text(subtitle(for: favorite))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isSelected(favorite) {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Currently selected")
                }
            }
        }
        .disabled(!canControl)
        .swipeActions {
            if case let .dab(station) = favorite {
                Button("Remove", role: .destructive) {
                    perform { try await controller.removeDABFavorite(station) }
                }
                .disabled(!canControl)
            }
        }
    }

    private func title(for favorite: RadioFavorite) -> String {
        switch favorite {
        case let .fm(station):
            station.name ?? station.formattedFrequency
        case let .dab(station):
            station.name.isEmpty ? "DAB Station \(station.stationIndex)" : station.name
        }
    }

    private func subtitle(for favorite: RadioFavorite) -> String {
        switch favorite {
        case let .fm(station):
            station.name == nil ? "FM · Preset \(station.preset)" :
                "FM · \(station.formattedFrequency) · Preset \(station.preset)"
        case let .dab(station):
            "DAB · Preset \(station.preset)"
        }
    }

    private func isSelected(_ favorite: RadioFavorite) -> Bool {
        switch favorite {
        case let .fm(station):
            return controller.radioState.status?.source == .fm &&
                controller.radioState.currentFMStation?.frequencyHundredthsMHz == station.frequencyHundredthsMHz
        case let .dab(station):
            return controller.radioState.status?.source == .dab &&
                controller.radioState.currentDABStation?.stationIndex == station.stationIndex
        }
    }
}
