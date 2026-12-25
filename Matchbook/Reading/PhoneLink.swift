//  Reads an iPhone's limits, by cable or Wi-Fi. Only a phone that already trusts this Mac. Nothing on it is
//  changed or saved.

import Foundation

nonisolated struct Phone: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
}

/// How a phone is reached right now.
nonisolated struct Link: Equatable, Sendable {
    var phone: Phone
    var isCable: Bool
    var isWiFiOn: Bool
}

/// Getting an iPhone onto Wi-Fi: cable, the box in Finder, unplug. Each one is checked off when it's really done.
nonisolated struct WiFiSetup: Equatable, Sendable {
    private(set) var phone: Phone?
    private(set) var isOn = false
    private(set) var isDone = false

    mutating func take(_ links: [Link]) {
        if let cable = links.first(where: \.isCable) {
            if phone?.id != cable.phone.id { self = WiFiSetup() }
            phone = cable.phone
            isOn = cable.isWiFiOn
        } else if let phone, let link = links.first(where: { $0.phone.id == phone.id }) {
            isOn = true
            isDone = !link.isCable
        }
    }
}

nonisolated enum PhoneLink {
    enum Problem: Error { case away, locked, noAnswer }

    /// Each conversation has its own connection, so a slow phone doesn't hold up another.
    private static let line = DispatchQueue(label: "Matchbook.phone", qos: .userInitiated, attributes: .concurrent)

    private static func onLine<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in line.async { continuation.resume(with: Result { try work() }) } }
    }

    /// The part of the phone that answers for all its other services.
    private static func inSession<T>(_ device: Mux.Device, _ pairing: Pairing, _ body: (Wire) throws -> T) throws -> T {
        let wire = try Mux.open(device, port: 62078)
        defer { wire.close() }
        let answer = try wire.tell(["Label": "Matchbook", "Request": "StartSession", "HostID": pairing.host, "SystemBUID": pairing.bus])
        guard answer["Error"] == nil, answer["SessionID"] != nil else { throw Problem.locked }
        if answer["EnableSessionSSL"] as? Bool == true { try wire.encrypt(pairing) }
        return try body(wire)
    }

    private static func start(_ service: String, _ device: Mux.Device, _ pairing: Pairing, _ session: Wire) throws -> Wire {
        let answer = try session.tell(["Label": "Matchbook", "Request": "StartService", "Service": service])
        guard let port = answer["Port"] as? Int, let port = UInt16(exactly: port) else { throw Problem.noAnswer }
        let wire = try Mux.open(device, port: port)
        if answer["EnableServiceSSL"] as? Bool == true { try wire.encrypt(pairing) }
        return wire
    }

    /// Phones that trust this Mac and can be reached now.
    static func links() async -> [Link] {
        (try? await onLine {
            let ways = try Mux.devices()
            var found: [Link] = []
            for way in ways where !found.contains(where: { $0.phone.id == way.id }) { // once for the cable, once for Wi-Fi
                let link = try? inSession(way, Mux.pairing(way.id)) { session -> Link? in
                    func value(_ key: String, _ domain: String? = nil) throws -> Any? {
                        var question = ["Label": "Matchbook", "Request": "GetValue", "Key": key]
                        question["Domain"] = domain
                        return try session.tell(question)["Value"]
                    }
                    guard try value("DeviceClass") as? String == "iPhone", let name = try value("DeviceName") as? String else { return nil }
                    // Finder's "Show this iPhone when on Wi-Fi"
                    let isOn = try value("EnableWifiConnections", "com.apple.mobile.wireless_lockdown") as? Bool
                    return Link(phone: Phone(id: way.id, name: name), isCable: way.address == nil, isWiFiOn: isOn ?? false)
                }
                if let link = link ?? nil { found.append(link) }
            }
            return found
        }) ?? []
    }

    /// Asks the phone to fetch its limits, and returns what it writes about them in the next few seconds.
    static func limits(of phone: Phone, seconds: Double = 12) async throws -> [String] {
        try await onLine {
            var last: Error = Problem.away
            for way in try Mux.devices() where way.id == phone.id { do { return try read(way, seconds) } catch { last = error } }
            throw last
        }
    }

    private static func read(_ device: Mux.Device, _ seconds: Double) throws -> [String] {
        let pairing = try Mux.pairing(device.id)
        let (log, bell) = try inSession(device, pairing) { session in
            (try start("com.apple.os_trace_relay", device, pairing, session), try? start("com.apple.mobile.notification_proxy", device, pairing, session))
        }
        // Reading waits for the phone, so the clock ends it from outside.
        let end = DispatchWorkItem { log.cut() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: end)
        defer { end.cancel(); log.close(); bell?.close() }

        guard log.say(["Request": "StartActivity", "MessageFilter": 65535, "Pid": -1, "StreamFlags": 60]),
              let size = log.read(4), let digits = log.read(Int(TraceRecord.number(size, 0, 4))), let answer = log.read(Int(TraceRecord.number(digits, 0, digits.count))),
              (try? PropertyListSerialization.propertyList(from: answer, format: nil) as? [String: Any])?["Status"] as? String == "RequestSuccessful"
        else { throw Problem.noAnswer }
        _ = bell?.say(["Command": "PostNotification", "Name": "com.apple.CloudSubscriptionFeature.Changed"])

        var found: [String] = [], enough: Date?
        while let kind = log.read(1), kind.first == 2, let size = log.read(4), let record = log.read(Int(TraceRecord.number(size, 0, 4))) {
            if let message = TraceRecord.message(record), PhoneBook.isAboutLimits(message) {
                found.append(message)
                if message.contains("metered quota") { enough = enough ?? Date().addingTimeInterval(2) } // the rest of it comes at once
            }
            if let enough, Date() > enough { break }
        }
        return found
    }
}

/// One line as the phone sends it: sizes at fixed places, then the texts one after another.
nonisolated enum TraceRecord {
    static let header = 129

    static func number(_ data: Data, _ at: Int, _ size: Int) -> UInt64 {
        guard at + size <= data.count, size <= 8 else { return 0 }
        return data.dropFirst(at).prefix(size).reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }

    static func message(_ data: Data) -> String? {
        let image = Int(number(data, 107, 2)), size = Int(number(data, 109, 2))
        guard size > 0, data.count > header, let end = data.dropFirst(header).firstIndex(of: 0) else { return nil }
        let start = end - data.startIndex + 1 + image
        guard start + size <= data.count else { return nil }
        return String(decoding: data.dropFirst(start).prefix(size).prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// What a phone's lines say. It hides the names, so Siri AI is told by having the biggest limit.
nonisolated struct PhoneBook: Codable, Equatable, Sendable {
    var date: Date
    /// False while Apple hasn't turned the new limits on for the phone.
    var isDaily: Bool
    var left: Int?
    var limit: Int?
    var ends: Date?

    static func isAboutLimits(_ message: String) -> Bool { message.contains("metered quota") || message.contains("meteredQuota.usages") || message.contains("usage cachedTokensCount=") }

    init?(_ messages: [String], at date: Date = Date()) {
        var groups: [(ends: Date?, limit: Int, left: Int, held: Int?)] = [], isOff = false
        for text in messages {
            if text.contains("metered quota is disabled") { isOff = true; groups = [] }
            else if text.contains("meteredQuota.usages") {
                isOff = false
                groups.append((Ledger.field("windowEnd", in: text).flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0 / 1000) }, 0, 0, nil))
            } else if text.contains("metered quota, scope="), let limit = Ledger.number("limit", in: text), let left = Ledger.number("remaining", in: text) {
                if groups.isEmpty { groups.append((nil, 0, 0, nil)) }
                groups[groups.count - 1].limit += limit
                groups[groups.count - 1].left += left
            } else if text.contains("usage cachedTokensCount="), let last = groups.last, last.held == nil, let held = Ledger.number("cachedTokensCount", in: text) {
                groups[groups.count - 1].held = held // already fetched from Apple, not used yet. Only the first line after a limit is about it.
            }
        }
        self.date = date
        if let siri = groups.filter({ $0.limit > 0 }).reversed().max(by: { $0.limit < $1.limit }) {
            isDaily = true; left = siri.left + (siri.held ?? 0); limit = siri.limit; ends = siri.ends
        } else if isOff { isDaily = false } else { return nil }
    }

    var siri: Feature? { left.flatMap { left in limit.map { Feature(kind: .siri, left: left, limit: $0, back: ends) } } }

    /// After midnight the old number is wrong.
    func isOver(at now: Date = Date()) -> Bool { ends.map { $0 <= now } ?? false }
}
