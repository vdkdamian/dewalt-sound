import Foundation
import Crypto
import NIOCore
import NIOPosix
import NIOSSH

enum Packet: Sendable {
    case key(String)
    case line(String, Channel)
    case exit(Int)
}

typealias Stream = AsyncThrowingStream<Packet, Error>

private final class Credentials: NIOSSHClientUserAuthenticationDelegate, NIOSSHClientServerAuthenticationDelegate {
    let username: String
    let expected: String?
    let events: Stream.Continuation
    var password: String?

    init(username: String, password: String?, expected: String?, events: Stream.Continuation) {
        self.username = username
        self.password = password
        self.expected = expected
        self.events = events
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise promise: EventLoopPromise<Void>) {
        let fields = String(openSSHPublicKey: hostKey).split(separator: " ")
        guard fields.count >= 2, let key = Data(base64Encoded: String(fields[1])) else {
            promise.fail(PiFailure("Invalid SSH host key."))
            return
        }
        let fingerprint = "SHA256:" + Data(SHA256.hash(data: key)).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        guard let expected else {
            // A probe never attempts authentication or opens a remote session.
            events.yield(.key(fingerprint))
            events.finish()
            promise.fail(CancellationError())
            return
        }
        guard expected == fingerprint else {
            let error = PiFailure("The SSH key changed. Verify the Pi before continuing.")
            events.finish(throwing: error)
            promise.fail(error)
            return
        }
        promise.succeed(())
    }

    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods,
                                nextChallengePromise promise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        guard expected != nil, let password, availableMethods.contains(.password) else {
            let error = PiFailure("SSH login failed. Check the Imager username, password and SSH password authentication.")
            events.finish(throwing: error)
            promise.fail(error)
            return
        }
        self.password = nil
        promise.succeed(.init(username: username, serviceName: "", offer: .password(.init(password: password))))
    }
}

private final class ConnectionErrors: ChannelInboundHandler {
    typealias InboundIn = Any
    let events: Stream.Continuation
    init(_ events: Stream.Continuation) { self.events = events }
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        events.finish(throwing: PiFailure("SSH handshake failed. Verify the Pi address and SSH settings."))
        context.close(promise: nil)
    }
}

final class InstallerOutput: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    private let events: Stream.Continuation
    private let command: String
    private var line: [UInt8] = []
    private var exitStatus: Int?

    init(events: Stream.Continuation, command: String) {
        self.events = events
        self.command = command
    }

    func channelActive(context: ChannelHandlerContext) {
        let request = SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true)
        context.triggerUserOutboundEvent(request, promise: nil)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let packet = unwrapInboundIn(data)
        guard packet.type == .channel, case .byteBuffer(let bytes) = packet.data else { return }
        for byte in bytes.readableBytesView {
            if byte == 10 {
                events.yield(.line(String(decoding: line, as: UTF8.self), context.channel))
                line.removeAll(keepingCapacity: true)
            } else if line.count < 1024 {
                line.append(byte)
            } else {
                events.finish(throwing: PiFailure("Unexpected response from the installer."))
                context.close(promise: nil)
                return
            }
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let status = event as? SSHChannelRequestEvent.ExitStatus {
            // This can overtake the last output, which says what went wrong or that all is well. Wait for the close.
            exitStatus = status.exitStatus
        } else if event is ChannelFailureEvent {
            events.finish(throwing: PiFailure("The Pi refused the installation command."))
        } else {
            context.fireUserInboundEventTriggered(event)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        if let exitStatus { events.yield(.exit(exitStatus)) }
        events.finish()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        events.finish(throwing: PiFailure("The installation connection was interrupted. Retry when the Pi is online."))
        context.close(promise: nil)
    }
}

extension PiInstaller {
    public func fingerprint() async throws -> String {
        try await run(password: nil, expected: nil, payload: nil, progress: { _ in })
    }

    public func install(password: String, fingerprint: String, release: ServerRelease? = nil,
                        progress: @escaping @Sendable (InstallationEvent) -> Void) async throws -> String {
        guard !password.isEmpty, !password.contains(where: { $0.isNewline }) else {
            throw PiFailure("Enter the password set in Raspberry Pi Imager.")
        }
        if let release { progress(.stage("Downloading and verifying " + release.version)) }
        let download = try await release?.download()
        defer { if let download { try? FileManager.default.removeItem(at: download) } }
        try Task.checkCancellation()
        let payload = try Payload(download: download, checksum: release?.checksum)
        return try await run(password: password, expected: fingerprint, payload: payload, progress: progress)
    }

    func run(password: String?, expected: String?, payload: Payload?,
                     progress: @escaping @Sendable (InstallationEvent) -> Void) async throws -> String {
        let (stream, events) = Stream.makeStream(bufferingPolicy: .bufferingOldest(64))
        let bootstrap = ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .connectTimeout(.seconds(12))
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let credentials = Credentials(username: username, password: password, expected: expected, events: events)
                    let ssh = NIOSSHHandler(role: .client(.init(userAuthDelegate: credentials, serverAuthDelegate: credentials)),
                                            allocator: channel.allocator, inboundChildChannelInitializer: nil)
                    try channel.pipeline.syncOperations.addHandler(ssh)
                    try channel.pipeline.syncOperations.addHandler(ConnectionErrors(events))
                    if let payload {
                        let child = channel.eventLoop.makePromise(of: Channel.self)
                        child.futureResult.whenFailure { _ in events.finish() }
                        ssh.createChannel(child) { channel, _ in
                            channel.eventLoop.makeCompletedFuture {
                                try channel.pipeline.syncOperations.addHandler(InstallerOutput(events: events, command: payload.command))
                            }
                        }
                    }
                }
            }
        let connection: Channel
        do { connection = try await bootstrap.connect(host: host, port: port).get() }
        catch { throw PiFailure("Cannot reach \(host) on SSH. Check Wi-Fi, local network access and SSH, or try the Pi’s IP address.") }
        connection.closeFuture.whenComplete { _ in events.finish() }
        let timeout = connection.eventLoop.scheduleTask(in: .seconds(payload == nil ? 20 : 900)) {
            events.finish(throwing: PiFailure("Installation timed out. Check the network and retry."))
            connection.close(promise: nil)
        }
        defer {
            timeout.cancel()
            events.finish()
            connection.close(promise: nil)
        }
        return try await withTaskCancellationHandler {
            var sentPassword = false
            var sentPackage = false
            var token: String?
            for try await packet in stream {
                try Task.checkCancellation()
                switch packet {
                case let .key(value) where payload == nil: return value
                case let .line(line, channel):
                    if line == "SUDO", let password, !sentPassword, !sentPackage {
                        sentPassword = true
                        try await Self.send(ByteBuffer(string: password + "\n"), on: channel)
                    } else if line == "READY", let payload, !sentPackage {
                        sentPackage = true
                        try await payload.upload(to: channel, progress: progress)
                    } else if line.hasPrefix("STAGE ") {
                        progress(.stage(String(line.dropFirst(6))))
                    } else if line.hasPrefix("FAIL ") {
                        throw PiFailure(String(line.dropFirst(5)))
                    } else if line.hasPrefix("TOKEN "), sentPackage {
                        token = String(line.dropFirst(6))
                    }
                case let .exit(status):
                    guard status == 0, let token, !token.isEmpty else {
                        throw PiFailure("Installation failed. Check sudo access and the Raspberry Pi OS version.")
                    }
                    return token
                default: break
                }
            }
            try Task.checkCancellation()
            throw PiFailure("SSH disconnected unexpectedly. Check the Pi and retry the installation.")
        } onCancel: { connection.close(promise: nil) }
    }

    static func send(_ bytes: ByteBuffer, on channel: Channel) async throws {
        try await channel.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(bytes))).get()
    }
}
