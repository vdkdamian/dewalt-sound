import DeWaltSoundKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Pairs this device for use away from home and lists the devices that have access.
struct RemoteAccessView: View {
    let controller: RadioSession
    @AppStorage("relay") private var relay = ""
    @State private var status: RemoteStatus?
    @State private var error: String?
    @State private var working = false
    @State private var removing: RemoteStatus.Device?

    private var paired: UUID? { controller.server?.remote?.device }
    /// Removed on another device or by a new server installation.
    private var lostAccess: Bool {
        guard let paired, let status else { return false }
        return !status.devices.contains { $0.id == paired }
    }

    var body: some View {
        Form {
            Section {
                if paired != nil, !lostAccess {
                    Label("This device can control the radio away from home.", systemImage: "checkmark.shield")
                } else {
                    if lostAccess {
                        Label("The Raspberry Pi no longer accepts this device.", systemImage: "exclamationmark.shield")
                    }
                    TextField("Relay address", text: $relay, prompt: Text("dewalt-sound-relay.example.workers.dev"))
                        #if os(iOS)
                        .textInputAutocapitalization(.never).keyboardType(.URL)
                        #endif
                        .autocorrectionDisabled()
                    Button("Pair This Device") { pair() }
                        .disabled(relay.isEmpty)
                }
                if working { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
            } footer: {
                Text("Pair once while you are at home. Away from home, the app and your Raspberry Pi meet at the relay. Commands are encrypted between the two, so the relay cannot read or change them.")
            }
            if let status, !status.devices.isEmpty {
                Section {
                    LabeledContent("Raspberry Pi", value: status.connected ? "Connected to the relay" : "Not connected to the relay")
                    ForEach(status.devices) { device in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(device.id == paired ? "\(device.name) (this device)" : device.name)
                                Text("Paired \(device.created, format: .dateTime.day().month().year())")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remove", role: .destructive) { removing = device }
                                .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("Devices with access")
                } footer: {
                    Text("A removed device loses remote access immediately. It can still use the radio on your home network.")
                }
            }
        }
        .formStyle(.grouped)
        .disabled(working)
        .navigationTitle("Remote Access")
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("Remove remote access?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { device in
            Button("Remove \(device.name)", role: .destructive) {
                run { status = try await controller.removeRemoteAccess(for: device.id) }
            }
        }
    }

    private func pair() {
        run {
            guard let address = RemoteAccess.relay(relay) else {
                error = "Enter the HTTPS address of the relay."
                return
            }
            #if os(iOS)
            let name = UIDevice.current.name
            #else
            let name = ProcessInfo.processInfo.hostName
            #endif
            try await controller.enableRemoteAccess(relay: address, name: name)
            // The server connects to the relay right after the first pairing.
            for _ in 0..<5 {
                status = try await controller.server?.remoteStatus()
                if status?.connected == true { return }
                try await Task.sleep(for: .seconds(1))
            }
            error = "Paired, but the Raspberry Pi has not reached the relay yet. Check the address and its internet connection."
        }
    }

    private func load() async {
        do {
            status = try await controller.server?.remoteStatus()
            error = nil
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        working = true
        error = nil
        Task {
            defer { working = false }
            do { try await work() }
            catch { self.error = error.localizedDescription }
        }
    }
}
