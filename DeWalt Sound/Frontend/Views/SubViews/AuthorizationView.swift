//
//  AuthorizationView.swift
//  DeWalt Sound
//
//  Created by Damian Van de Kauter on 13/10/2026.
//

import SwiftUI

struct AuthorizationView: View {
    
    @Binding var code: String
    let submit: () -> Void
    let disconnect: () -> Void
    
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Enter the four-digit code displayed on the radio.")
                    TextField("0000", text: $code)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .textContentType(.oneTimeCode)
                        .multilineTextAlignment(.center)
                        .font(.title.monospacedDigit())
                        .onChange(of: code) { _, newValue in
                            code = String(newValue.filter(\.isNumber).prefix(4))
                        }
                }
                Section {
                    Button("Authorize") {
                        submit()
                    }
                    .disabled(code.count != 4)
                    Button("Disconnect", role: .destructive) {
                        disconnect()
                    }
                }
            }
            .navigationTitle("Authorize Radio")
        }
    }
}
