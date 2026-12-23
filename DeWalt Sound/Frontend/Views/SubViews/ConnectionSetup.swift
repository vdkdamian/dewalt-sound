import DeWaltSoundKit
import SwiftUI
import UniformTypeIdentifiers

private struct ServerFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    let data: Data
    init(token: String) {
        data = Data("""
        HOST=0.0.0.0
        PORT=8080
        RADIO_AUTO_CONNECT=true
        RADIO_RELEASE_TIMEOUT=300
        API_TOKEN=\(token)

        """.utf8)
    }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor @Observable
private final class Servers: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    var hosts: [String: String] = [:]

    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_dewalt-sound._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        services.forEach { $0.stop() }
        services.removeAll()
        hosts.removeAll()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 8)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        hosts[service.name] = nil
        services.removeAll { $0 == service }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard var host = sender.hostName, sender.port > 0 else { return }
        if host.hasSuffix(".") { host.removeLast() }
        hosts[sender.name] = "\(host):\(sender.port)"
    }
}

struct ConnectionSetup: View {
    let controller: RadioSession
    let finish: () -> Void
    @State private var generatedToken = ""
    @State private var exporting = false
    @State private var servers = Servers()
    @State private var wifi = false
    @State private var address = UserDefaults.standard.string(forKey: "address") ?? ""
    @State private var token = ""
    @State private var error: String?
    @State private var allowForce = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Connection", selection: $wifi) {
                        Text("Bluetooth").tag(false)
                        Text("Wi-Fi").tag(true)
                    }.pickerStyle(.segmented)
                    Label(wifi ? "Control the radio through your Raspberry Pi." :
                            "Connect directly to a nearby radio.", systemImage: wifi ? "wifi" : "antenna.radiowaves.left.and.right")
                        .foregroundStyle(.secondary)
                }
                if wifi { serverFields }
                Section {
                    if let error { Text(error).foregroundStyle(.red) }
                    Button {
                        connect()
                    } label: {
                        HStack {
                            Spacer()
                            if controller.switching { ProgressView() }
                            else { Text(wifi ? "Connect to Server" : "Use Bluetooth").bold() }
                            Spacer()
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(wifi && address.isEmpty)
                    if allowForce && !wifi {
                        Button("Continue without releasing the radio") { connect(force: true) }
                        Text("The Pi may still hold the Bluetooth connection.").font(.caption)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(controller.switching)
            .navigationTitle("Connection")
            .toolbar {
                if controller.configured {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(controller.switching) }
                }
            }
        }
        .fileExporter(isPresented: $exporting, document: ServerFile(token: generatedToken),
                      contentType: .plainText, defaultFilename: "dewalt-sound-server.txt") { result in
            switch result {
            case .success: token = generatedToken
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .onAppear {
            wifi = controller.wifi
            token = TokenStore.read(address)
        }
        .onChange(of: wifi) { _, enabled in
            error = nil
            if enabled { servers.start() } else { servers.stop() }
        }
        .onDisappear { servers.stop() }
        .interactiveDismissDisabled(!controller.configured || controller.switching)
        #if os(macOS)
        .frame(minWidth: 450, minHeight: 540)
        #endif
    }

    @ViewBuilder private var serverFields: some View {
        Section {
            NavigationLink {
                PiSetup(controller: controller, finish: finish)
            } label: {
                Label("Install or Update Raspberry Pi Server", systemImage: "desktopcomputer.and.arrow.down")
            }
        } footer: {
            Text("Install the bundled version or choose a published GitHub release over SSH.")
        }
        Section("Nearby Servers") {
            if servers.hosts.isEmpty {
                Label("Searching on the local network…", systemImage: "network")
                    .foregroundStyle(.secondary)
            }
            ForEach(servers.hosts.keys.sorted(), id: \.self) { name in
                Button { address = servers.hosts[name] ?? "" } label: {
                    VStack(alignment: .leading) {
                        Text(name)
                        Text(servers.hosts[name] ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        Section {
            TextField("raspberrypi.local:8080", text: $address)
                #if os(iOS)
                .textInputAutocapitalization(.never).keyboardType(.URL)
                #endif
                .autocorrectionDisabled()
                .onChange(of: address) { _, value in
                    let origin = try? RadioServer.endpoint(value).absoluteString
                    token = origin.map { TokenStore.read($0) } ?? ""
                }
            SecureField("API token (if configured)", text: $token)
        } header: {
            Text("Server address")
        } footer: {
            Text("Verify the address before connecting. HTTP sends your token in plain text. Use a trusted network.")
        }
        DisclosureGroup("Manual installation") {
            Text("1. Start Raspberry Pi OS Lite (64-bit) on this Wi-Fi network.")
            Text("2. Install the server, BlueZ and Avahi on the Pi. Set HOST=0.0.0.0 and API_TOKEN in /etc/dewalt-sound-server and start the service.")
            Button("Create configuration for a new server") {
                generatedToken = UUID().uuidString + UUID().uuidString
                exporting = true
            }
            .disabled(address.isEmpty)
            Text("Enter the server address first. Save the generated file privately. It contains a new token and fills it in here. Install the file as /etc/dewalt-sound-server (root, 0600) and restart the service.")
                .font(.caption).foregroundStyle(.secondary)
            Text("3. Connect to the server, select your radio and enter the PIN on its display.")
            Link("Installation guide", destination: URL(string: "https://github.com/vdkdamian/dewalt-sound-server#raspberry-pi-os-lite-64-bit-deployment")!)
        }
    }

    private func connect(force: Bool = false) {
        error = nil
        Task {
            do {
                if wifi { try await controller.useServer(address: address, token: token) }
                else { try await controller.useBluetooth(force: force) }
                finish()
            } catch {
                self.error = error.localizedDescription
                allowForce = !wifi
            }
        }
    }
}
