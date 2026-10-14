//
//  RadioSource+Presentation.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 14/10/2026.
//

import DeWaltSoundKit

extension RadioSource {
    var title: String {
        switch self {
        case .fm: "FM"
        case .dab: "DAB"
        case .am: "AM"
        case .auxiliary: "AUX"
        case .bluetooth: "Bluetooth"
        case .off: "Off"
        }
    }

    var systemImage: String {
        switch self {
        case .fm, .dab, .am: "radio"
        case .auxiliary: "cable.connector"
        case .bluetooth: "airplay.audio"
        case .off: "power"
        }
    }
}
