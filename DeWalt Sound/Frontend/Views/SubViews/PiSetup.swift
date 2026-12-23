import DeWaltSoundKit
import PiInstaller
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct PiSetup: View {
    let controller: RadioSession
    let finish: () -> Void
    @State private var host: String

    init(controller: RadioSession, finish: @escaping () -> Void) {
        self.controller = controller
        self.finish = finish
        _host = State(initialValue: controller.server?.origin.host ?? "dewalt.local")
    }

    @State private var username = ""
    @State private var password = ""
    @State private var fingerprint: String?
    @State private var error: String?
    @State private var stage = ""
    @State private var progress: Double?
    @State private var work: Task<Void, Never>?
    @State private var release: ServerRelease?
    @State private var useRelease = false
    @State private var completed = false
    @State private var showingReplacement = false

    private var running: Bool { work != nil }
    private var keyName: String { "pi-key." + host.lowercased().trimmingCharacters(in: .whitespaces) }
    private var previous: String? { UserDefaults.standard.string(forKey: keyName) }
    private var changed: Bool { previous != nil && previous != fingerprint }

    var body: some View {
        Form {
            Section {
                Label("For a new Pi, flash Raspberry Pi OS Lite (64-bit) with Raspberry Pi Imager.", systemImage: "sdcard")
                Text("Enable SSH with password authentication and connect the Pi to your 2.4 GHz Wi-Fi. For updates, use the existing hostname and user.")
                Text("Start the Pi, allow a few minutes for first boot and stay on the same trusted network. The Pi needs internet for system packages.")
            } header: {
                Text("Before you begin")
            }

            if !completed {
                Section("Server version") {
                    if let release {
                        Picker("Install", selection: $useRelease) {
                            Text("Bundled with app").tag(false)
                            Text("GitHub " + release.version).tag(true)
                        }
                        Text("Choose the release to install. The Pi will restart its server and keep the radio pairing.")
                            .font(.footnote)
                    } else {
                        Button("Check for server updates") {
                            error = nil
                            stage = "Checking GitHub Releases"
                            work = Task {
                                defer { work = nil }
                                do {
                                    release = try await ServerRelease.latest()
                                    useRelease = false
                                } catch {
                                    self.error = Task.isCancelled ? nil : error.localizedDescription
                                }
                            }
                        }
                        Text("Uses the bundled version unless you select a GitHub release.")
                            .font(.footnote)
                    }
                }
                .disabled(running)
            }

            Section("Raspberry Pi") {
                TextField("Hostname or IP address", text: $host)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                TextField("Imager username", text: $username)
                    .textContentType(.username).autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            .disabled(running || completed)
            .onChange(of: host) { resetProbe() }
            .onChange(of: username) { resetProbe() }

            if let fingerprint, !completed {
                Section {
                    Text(fingerprint).font(.footnote.monospaced()).textSelection(.enabled)
                    if changed {
                        Text("The Pi’s SSH key has changed. Only replace it if you have verified the new key, for example after reflashing.")
                            .foregroundStyle(.red)
                    } else if previous != nil {
                        Label("Matches the saved key", systemImage: "checkmark.shield")
                    } else {
                        Text("Check that this is your Pi before trusting the key. It will be remembered for this address.")
                    }
                    SecureField("Imager password", text: $password)
                        .textContentType(.password)
                } header: {
                    Text("SSH fingerprint")
                } footer: {
                    Text("The password is used for SSH and sudo during setup only. Installation adds Bluetooth, Bonjour and an automatically starting server on port 8080. Existing server settings and pairing are preserved.")
                }
                .disabled(running)
            }

            Section {
                if running {
                    if let progress {
                        ProgressView(value: progress) { Text(stage) }
                    } else {
                        HStack { ProgressView(); Text(stage) }
                    }
                    Text("Keep the app open and the Pi powered on.").font(.caption)
                    Button("Cancel", role: .cancel) { work?.cancel() }
                } else {
                    if let error { Text(error).foregroundStyle(.red) }
                    if completed {
                        Label("Server installed", systemImage: "checkmark.circle.fill")
                        Button("Retry connection") { start() }
                    } else if fingerprint == nil {
                        Button("Find Raspberry Pi") { start() }
                            .disabled(host.isEmpty || username.isEmpty)
                    } else {
                        Button(previous == nil ? "Trust and Install" : "Install or Update Server") {
                            if changed { showingReplacement = true } else { start() }
                        }.disabled(password.isEmpty)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Set up Raspberry Pi")
        .navigationBarBackButtonHidden(running)
        .interactiveDismissDisabled(running || !controller.configured)
        .confirmationDialog("Trust the new SSH key for this Pi?", isPresented: $showingReplacement) {
            Button("Replace key and install", role: .destructive) { start() }
        }
        .onDisappear { password = ""; work?.cancel() }
    }

    private func resetProbe() {
        fingerprint = nil
        password = ""
        error = nil
    }

    private func start() {
        guard !running else { return }
        error = nil
        progress = nil
        stage = completed ? "Connecting to server" : fingerprint == nil ? "Checking SSH" : "Signing in to the Pi"
        work = Task {
            #if os(iOS)
            let original = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = original }
            #endif
            defer { work = nil; password = "" }
            do {
                let installer = try PiInstaller(host: host, username: username)
                guard let fingerprint else {
                    self.fingerprint = try await installer.fingerprint()
                    return
                }
                let origin = try RadioServer.endpoint(installer.host).absoluteString
                if !completed {
                    let token = try await installer.install(password: password, fingerprint: fingerprint, release: useRelease ? release : nil) { event in
                        Task { @MainActor in
                            switch event {
                            case .stage(let text): stage = text; progress = nil
                            case .upload(let fraction): stage = "Sending server to the Pi"; progress = fraction
                            }
                        }
                    }
                    try Task.checkCancellation()
                    UserDefaults.standard.set(fingerprint, forKey: keyName)
                    try TokenStore.save(token, for: origin)
                    completed = true
                }
                stage = "Connecting to server"
                progress = nil
                try await controller.useServer(address: origin, token: TokenStore.read(origin))
                finish()
            } catch {
                self.error = Task.isCancelled ? "Setup cancelled. You can safely retry." : error.localizedDescription
            }
        }
    }
}
