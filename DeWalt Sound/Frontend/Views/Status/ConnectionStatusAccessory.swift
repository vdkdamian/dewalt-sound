//
//  ConnectionStatusAccessory.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit
import SwiftUI

struct ConnectionStatusAccessory: View {
    let state: RadioConnectionState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let message {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(message)
                    .font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .fixedSize(horizontal: true, vertical: true)
            .glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(message)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var message: String? {
        switch state {
        case .connecting, .discoveringServices, .discoveringCharacteristics, .enablingIndications:
            "Connecting…"
        case .awaitingPairingAcknowledgement, .authorizing:
            "Authorizing…"
        default:
            nil
        }
    }
}
