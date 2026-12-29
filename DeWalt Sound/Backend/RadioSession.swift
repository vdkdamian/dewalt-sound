import DeWaltSoundKit
import SwiftUI

@MainActor @Observable
final class RadioSession {
    private var bluetooth: RadioBluetoothController?
    private(set) var server: RadioServer?
    private var snapshot: ServerSnapshot?
    private var nearby: [DiscoveredRadio] = []
    private var revision = 0
    private(set) var networkError: String?
    private(set) var switching = false
    /// The server answered through the relay instead of on the home network.
    private(set) var away = false
    var lastError: String?
    var wifi: Bool { server != nil }
    var configured: Bool { wifi || bluetooth != nil }
    var hasConfiguredRadio: Bool { bluetooth?.hasConfiguredRadio ?? (snapshot?.configuredRadioID != nil) }
    var bluetoothAvailability: BluetoothAvailability { bluetooth?.bluetoothAvailability ?? snapshot?.availability ?? .unknown }
    var connectedRadio: DiscoveredRadio? { bluetooth?.connectedRadio ?? snapshot?.connectedRadio?.radio }
    var lastKnownRadio: DiscoveredRadio? { bluetooth?.lastKnownRadio }
    var discoveredRadios: [DiscoveredRadio] { bluetooth?.discoveredRadios ?? nearby }
    var radioStateIsLive: Bool { bluetooth?.radioStateIsLive ?? (networkError == nil && snapshot?.stateIsLive == true) }
    /// Nil when unknown. The last known state can be wrong as soon as the radio is out of reach.
    var isPoweredOn: Bool? {
        guard radioStateIsLive, connectionState == .authorized else { return nil }
        return radioState.isPoweredOn ?? radioState.status?.source.map { $0 != .off }
    }
    var radioStateDate: Date? { bluetooth?.radioStateDate ?? snapshot?.stateDate }
    var radioState: RadioState { bluetooth?.radioState ?? snapshot?.radioState ?? RadioState() }
    var model: String? { snapshot?.model ?? radioState.modelIdentifier }
    var firmware: String? { snapshot?.firmware ?? radioState.firmwareVersionIdentifier }
    var connectionState: RadioConnectionState {
        guard networkError == nil else { return .disconnected }
        return bluetooth?.connectionState ?? snapshot?.connectionState ?? .disconnected
    }
    var shouldResume: Bool { snapshot?.shouldResume == true }
    func resume() async throws { try await post("radio/reconnect", [String:Int]()) }
    var error: String? { lastError ?? bluetooth?.lastError }
    func clearLastError() { lastError = nil; bluetooth?.clearLastError() }

    func restore() async {
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: "mode") {
        case "wifi":
            do {
                let address = defaults.string(forKey: "address") ?? ""
                TokenStore.allowWhileLocked(address)
                RadioShare.use(address)
                server = try RadioServer(saved: address)
                try await refresh(validate: true)
            } catch { networkError = error.localizedDescription }
        case "bluetooth":
            RadioShare.use(nil)
            bluetooth = RadioBluetoothController()
        default: break
        }
    }

    func useBluetooth(force: Bool = false) async throws {
        guard !switching, bluetooth == nil else { return }
        switching = true
        defer { switching = false }
        if let server, !force, hasConfiguredRadio || connectedRadio != nil {
            _ = try await server.command("radio/release", [String:Int]())
        }
        revision += 1
        server = nil
        snapshot = nil
        nearby = []
        networkError = nil
        clearLastError()
        bluetooth = RadioBluetoothController()
        UserDefaults.standard.set("bluetooth", forKey: "mode")
        RadioShare.use(nil)
    }

    func useServer(address: String, token: String) async throws {
        guard !switching else { return }
        switching = true
        defer { switching = false }
        let origin = try RadioServer.endpoint(address).absoluteString
        let client = try RadioServer(address: origin, token: token, remote: PairingStore.read(origin))
        var value = try await client.snapshot(validate: true)
        try TokenStore.save(token, for: origin)
        if let bluetooth { await bluetooth.disconnect() }
        self.bluetooth = nil
        revision += 1
        server = client
        nearby = []
        snapshot = value
        networkError = nil
        clearLastError()
        UserDefaults.standard.set(origin, forKey: "address")
        UserDefaults.standard.set("wifi", forKey: "mode")
        RadioShare.use(origin)
        if value.shouldResume {
            value = try await client.command("radio/reconnect", [String:Int]())
            if server === client { snapshot = value }
        }
    }

    /// Pairing replaces the key of this device, so remove its previous one from the server as well.
    func enableRemoteAccess(relay: URL, name: String) async throws {
        guard let server else { return }
        let pairing = try await server.pair(relay: relay, name: name)
        let address = server.origin.absoluteString
        do { try PairingStore.save(pairing, for: address) }
        catch {
            _ = try? await server.unpair(pairing.device)
            throw error
        }
        if let previous = server.remote { _ = try? await server.unpair(previous.device) }
        try replace(server)
    }

    func removeRemoteAccess(for device: UUID) async throws -> RemoteStatus? {
        guard let server else { return nil }
        let status = try await server.unpair(device)
        if server.remote?.device == device {
            try PairingStore.save(nil, for: server.origin.absoluteString)
            try replace(server)
        }
        return status
    }

    /// Continues with the same server and the pairing that is saved now.
    private func replace(_ current: RadioServer) throws {
        guard server === current else { return }
        revision += 1
        server = try RadioServer(saved: current.origin.absoluteString)
        away = false
    }

    func refresh(validate: Bool = false) async throws {
        guard let server else { return }
        let ticket = revision
        let value = try await server.snapshot(validate: validate)
        let devices = value.connectionState == .scanning ? try await server.radios() : nearby
        let route = await server.route
        guard server === self.server, revision == ticket, !Task.isCancelled else { return }
        snapshot = value
        away = route == .remote
        nearby = devices
        networkError = nil
    }

    func monitor() async {
        while let server, !Task.isCancelled {
            do { try await refresh(validate: networkError != nil) }
            catch {
                guard !Task.isCancelled else { return }
                // Pairing replaces the server object while this loop runs.
                guard self.server === server else { continue }
                networkError = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(networkError != nil ? 5 : connectionState == .authorized ? 2 : 1))
        }
    }

    private func post(_ path: String, _ body: some Encodable & Sendable) async throws {
        guard let server else { throw CancellationError() }
        revision += 1
        let value = try await server.command(path, body)
        guard self.server === server else { throw CancellationError() }
        revision += 1
        snapshot = value
        networkError = nil
    }

    private func action(_ operation: String, preset: UInt8? = nil) async throws {
        nonisolated struct Control: Encodable, Sendable {
            let operation: String
            let preset: UInt8?
        }
        try await post("radio/control", Control(operation: operation, preset: preset))
    }

    func disconnect() async {
        if let bluetooth { await bluetooth.disconnect(); return }
        do { try await post("radio/disconnect", [String:Int]()) }
        catch { lastError = error.localizedDescription }
    }

    func stopScanning() {
        if let bluetooth { bluetooth.stopScanning(); return }
        Task {
            do { try await post("radios/discovery/stop", [String:Int]()) }
            catch { lastError = error.localizedDescription }
        }
    }

    func startScanning() async throws {
        if let bluetooth { try bluetooth.startScanning(); return }
        nearby = []
        try await post("radios/discover", [String:Int]())
    }

    func selectFavorite(_ favorite: RadioFavorite) async throws {
        if let bluetooth { try await bluetooth.selectFavorite(favorite); return }
        switch favorite {
        case .fm(let station): try await action("selectFM", preset: station.preset)
        case .dab(let station): try await action("selectDAB", preset: station.preset)
        }
    }

    func connect(to radioID: UUID) async throws {
        if let bluetooth { try await bluetooth.connect(to: radioID); return }
        try await post("radio/connect", ["radioID": radioID])
    }

    func submitAuthorizationCode(_ code: String) async throws {
        if let bluetooth { try await bluetooth.submitAuthorizationCode(code); return }
        try await post("radio/authorization", ["code": code])
    }

    func setVolume(_ volume: Int) async throws {
        if let bluetooth { try await bluetooth.setVolume(volume); return }
        try await post("radio/volume", ["volume": volume])
    }

    func setSource(_ source: RadioSource) async throws {
        if let bluetooth { try await bluetooth.setSource(source); return }
        try await post("radio/source", ["source": String(describing: source)])
    }

    func setPower(_ isOn: Bool) async throws {
        if let bluetooth { try await bluetooth.setPower(isOn); return }
        try await post("radio/power", ["isOn": isOn])
    }

    func setEqualizer(bass: Int, middle: Int, treble: Int) async throws {
        if let bluetooth { try await bluetooth.setEqualizer(bass: bass, middle: middle, treble: treble); return }
        try await post("radio/equalizer", ["bass": bass, "middle": middle, "treble": treble])
    }

    func tuneFM(to frequencyHundredthsMHz: Int) async throws {
        if let bluetooth { try await bluetooth.tuneFM(to: frequencyHundredthsMHz); return }
        try await post("radio/fm/tune", ["frequencyHundredthsMHz": frequencyHundredthsMHz])
    }

    func scanFM(upward: Bool) async throws {
        if let bluetooth { try await bluetooth.scanFM(upward: upward); return }
        try await post("radio/fm/scan", ["upward": upward])
    }

    func scanDAB() async throws {
        if let bluetooth { try await bluetooth.scanDAB(); return }
        try await post("radio/dab/scan", [String:Int]())
    }

    func requestDABStationList() async throws {
        if let bluetooth { try await bluetooth.requestDABStationList(); return }
        try await post("radio/dab/stations/refresh", [String:Int]())
    }

    func selectDABStation(index: UInt8) async throws {
        if let bluetooth { try await bluetooth.selectDABStation(index: index); return }
        try await post("radio/dab/station", ["index": index])
    }

    func retryAuthorization() async throws {
        if let bluetooth { try await bluetooth.retryAuthorization(); return }
        try await action("retry")
    }

    func pairWithNewCode() async throws {
        if let bluetooth { try await bluetooth.pairWithNewCode(); return }
        try await action("pair")
    }

    func applyEqualizerPreset(_ preset: EqualizerPreset) async throws {
        if let bluetooth { try await bluetooth.applyEqualizerPreset(preset); return }
        try await action(preset == .indoor ? "indoor" : "outdoor")
    }

    func storeCurrentFMFavorite() async throws {
        if let bluetooth { try await bluetooth.storeCurrentFMFavorite(); return }
        try await action("saveFM")
    }

    func toggleCurrentDABFavorite() async throws {
        if let bluetooth { try await bluetooth.toggleCurrentDABFavorite(); return }
        try await action("toggleDAB")
    }

    func removeDABFavorite(_ station: DABStation) async throws {
        if let bluetooth { try await bluetooth.removeDABFavorite(station); return }
        try await action("removeDAB", preset: station.preset)
    }

}
