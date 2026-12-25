//  Talks to an iPhone through the socket macOS keeps for that, by cable or Wi-Fi. No private framework:
//  sockets, property lists and Apple's own TLS. The phone has to trust this Mac already. The keys for
//  that stay in memory, and nothing on the phone changes.

import Foundation
import Security

nonisolated enum Mux {
    static let path = "/var/run/usbmuxd"
    struct Device: Sendable { var number: Int; var id: String; var address: Data? }

    static func devices() throws -> [Device] {
        let wire = try Wire(unix: path)
        defer { wire.close() }
        guard let list = try wire.ask(["MessageType": "ListDevices"])["DeviceList"] as? [[String: Any]] else { return [] }
        let all = list.compactMap { one -> Device? in
            guard let more = one["Properties"] as? [String: Any], let number = one["DeviceID"] as? Int, let id = more["SerialNumber"] as? String else { return nil }
            return Device(number: number, id: id, address: more["ConnectionType"] as? String == "Network" ? more["NetworkAddress"] as? Data : nil)
        }
        return all.filter { $0.address == nil } + all.filter { $0.address != nil } // a cable is quicker
    }

    static func open(_ device: Device, port: UInt16) throws -> Wire {
        if let address = device.address { return try Wire(address: address, port: port) }
        let wire = try Wire(unix: path)
        guard try wire.ask(["MessageType": "Connect", "DeviceID": device.number, "PortNumber": Int(port.bigEndian)])["Number"] as? Int == 0 else { wire.close(); throw PhoneLink.Problem.away }
        return wire
    }

    static func pairing(_ id: String) throws -> Pairing {
        let wire = try Wire(unix: path)
        defer { wire.close() }
        guard let data = try wire.ask(["MessageType": "ReadPairRecord", "PairRecordID": id])["PairRecordData"] as? Data, let pairing = Pairing(data) else { throw PhoneLink.Problem.locked }
        return pairing
    }
}

/// What this Mac got when someone tapped Trust on the phone.
nonisolated struct Pairing {
    let host: String, bus: String, identity: SecIdentity, phone: Data

    init?(_ data: Data) {
        guard let record = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let host = record["HostID"] as? String, let bus = record["SystemBUID"] as? String,
              let mine = (record["HostCertificate"] as? Data).flatMap(Self.der), let key = (record["HostPrivateKey"] as? Data).flatMap(Self.der),
              let phone = (record["DeviceCertificate"] as? Data).flatMap(Self.der),
              let certificate = SecCertificateCreateWithData(nil, mine as CFData), let secret = Self.key(key),
              let identity = SecIdentityCreate(nil, certificate, secret) else { return nil }
        self.host = host; self.bus = bus; self.identity = identity; self.phone = phone
    }

    static func der(_ pem: Data) -> Data? {
        let lines = String(decoding: pem, as: UTF8.self).split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }
        return Data(base64Encoded: lines.joined()).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func key(_ der: Data) -> SecKey? {
        let kind = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary
        // Newer Macs wrap the key once more, with 26 bytes in front.
        return SecKeyCreateWithData(der as CFData, kind, nil) ?? SecKeyCreateWithData(Data(der.dropFirst(26)) as CFData, kind, nil)
    }
}

/// One connection. Used from one queue; only `cut` may come from another.
nonisolated final class Wire: @unchecked Sendable {
    private let socket: Int32
    private var tls: SSLContext?
    private let lock = NSLock()
    private var isClosed = false

    init(unix path: String) throws {
        socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        var name = sockaddr_un()
        name.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &name.sun_path) { $0.copyBytes(from: path.utf8.prefix(103)) }
        try connect(withUnsafeBytes(of: name) { Data($0) })
    }

    init(address: Data, port: UInt16) throws {
        guard address.count >= 16, Int(address[address.startIndex]) <= address.count else { socket = -1; throw PhoneLink.Problem.away }
        var name = Data(address.prefix(max(16, Int(address[address.startIndex]))))
        guard [AF_INET, AF_INET6].contains(Int32(name[1])) else { socket = -1; throw PhoneLink.Problem.away }
        name[2] = UInt8(port >> 8); name[3] = UInt8(port & 255)
        socket = Darwin.socket(Int32(name[1]), SOCK_STREAM, 0)
        try connect(name)
    }

    private func connect(_ name: Data) throws {
        guard socket >= 0 else { throw PhoneLink.Problem.away }
        var wait = timeval(tv_sec: 6, tv_usec: 0), on: Int32 = 1, seconds: Int32 = 4
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(socket, IPPROTO_TCP, TCP_CONNECTIONTIMEOUT, &seconds, socklen_t(MemoryLayout<Int32>.size))
        let result = name.withUnsafeBytes { Darwin.connect(socket, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t(name.count)) }
        guard result == 0 else { close(); throw PhoneLink.Problem.away }
    }

    /// Ends a read that's waiting.
    func cut() { lock.withLock { if !isClosed { _ = shutdown(socket, SHUT_RDWR) } } }
    func close() { lock.withLock { if !isClosed { isClosed = true; if socket >= 0 { _ = Darwin.close(socket) } } } }
    deinit { close() }

    // MARK: Bytes

    fileprivate func pull(_ into: UnsafeMutableRawPointer, _ count: Int) -> Int {
        var have = 0
        while have < count {
            let got = Darwin.recv(socket, into + have, count - have, 0)
            if got < 0, errno == EINTR { continue }
            guard got > 0 else { break }
            have += got
        }
        return have
    }

    fileprivate func push(_ from: UnsafeRawPointer, _ count: Int) -> Int {
        var sent = 0
        while sent < count {
            let gone = Darwin.send(socket, from + sent, count - sent, 0)
            if gone < 0, errno == EINTR { continue }
            guard gone > 0 else { break }
            sent += gone
        }
        return sent
    }

    func read(_ count: Int) -> Data? {
        guard count >= 0, count < 4_000_000 else { return nil }
        var data = Data(count: count), have = 0
        while have < count {
            let got = data.withUnsafeMutableBytes { room -> Int in
                guard let tls else { return pull(room.baseAddress! + have, count - have) }
                var done = 0
                let status = SSLRead(tls, room.baseAddress! + have, count - have, &done)
                return status == errSecSuccess || done > 0 ? done : 0
            }
            guard got > 0 else { return nil }
            have += got
        }
        return data
    }

    func write(_ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            guard let tls else { return push(bytes.baseAddress!, data.count) == data.count }
            var sent = 0
            while sent < data.count {
                var done = 0
                guard SSLWrite(tls, bytes.baseAddress! + sent, data.count - sent, &done) == errSecSuccess, done > 0 else { return false }
                sent += done
            }
            return true
        }
    }

    // MARK: Messages

    private static func bytes(_ message: [String: Any]) -> Data { (try? PropertyListSerialization.data(fromPropertyList: message, format: .xml, options: 0)) ?? Data() }
    private static func message(_ data: Data?) throws -> [String: Any] {
        guard let data, let message = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { throw PhoneLink.Problem.noAnswer }
        return message
    }

    /// To the Mac's own service.
    func ask(_ message: [String: Any]) throws -> [String: Any] {
        let body = Self.bytes(message.merging(["ClientVersionString": "Matchbook", "ProgName": "Matchbook", "kLibUSBMuxVersion": 3]) { one, _ in one })
        let head = [UInt32(body.count + 16), 1, 8, 1].reduce(into: Data()) { data, number in withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
        guard write(head + body), let size = read(16) else { throw PhoneLink.Problem.away }
        return try Self.message(read(Int(TraceRecord.number(size, 0, 4)) - 16))
    }

    func say(_ message: [String: Any]) -> Bool {
        let body = Self.bytes(message)
        return write(withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body)
    }

    /// To the phone.
    func tell(_ message: [String: Any]) throws -> [String: Any] {
        guard say(message), let size = read(4) else { throw PhoneLink.Problem.noAnswer }
        return try Self.message(read(size.reduce(0) { $0 << 8 | Int($1) }))
    }

    // MARK: Encryption

    /// Network.framework can't take over a connection that's already in use, so this is the older Secure Transport.
    func encrypt(_ pairing: Pairing) throws {
        guard let context = SSLCreateContext(nil, .clientSide, .streamType) else { throw PhoneLink.Problem.noAnswer }
        SSLSetIOFuncs(context, { connection, data, count in
            let wanted = count.pointee
            count.pointee = Unmanaged<Wire>.fromOpaque(connection).takeUnretainedValue().pull(data, wanted)
            return count.pointee == wanted ? errSecSuccess : errSSLClosedAbort
        }, { connection, data, count in
            let wanted = count.pointee
            count.pointee = Unmanaged<Wire>.fromOpaque(connection).takeUnretainedValue().push(data, wanted)
            return count.pointee == wanted ? errSecSuccess : errSSLClosedAbort
        })
        SSLSetConnection(context, Unmanaged.passUnretained(self).toOpaque())
        SSLSetProtocolVersionMin(context, .tlsProtocol12)
        SSLSetCertificate(context, [pairing.identity] as CFArray)
        SSLSetSessionOption(context, .breakOnServerAuth, true) // its certificate is its own, so it's checked here
        var status = SSLHandshake(context)
        if status == errSSLPeerAuthCompleted {
            var trust: SecTrust?
            SSLCopyPeerTrust(context, &trust)
            let shown = trust.flatMap { SecTrustCopyCertificateChain($0) as? [SecCertificate] }?.first
            guard let shown, Self.isSame(shown, pairing.phone) else { throw PhoneLink.Problem.locked } // not the phone that was trusted
            status = SSLHandshake(context)
        }
        guard status == errSecSuccess else { throw PhoneLink.Problem.locked }
        tls = context
    }

    private static func isSame(_ shown: SecCertificate, _ known: Data) -> Bool {
        func key(_ certificate: SecCertificate) -> Data? { SecCertificateCopyKey(certificate).flatMap { SecKeyCopyExternalRepresentation($0, nil) as Data? } }
        guard let certificate = SecCertificateCreateWithData(nil, known as CFData), let one = key(shown), let two = key(certificate) else { return false }
        return one == two
    }
}
