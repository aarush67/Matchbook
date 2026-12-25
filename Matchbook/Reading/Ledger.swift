//  Turns log lines into what's left. Apple's server says how many, and it starts over once a day.
//  macOS hides which feature a limit belongs to, see Unnamed.swift.

import Foundation

nonisolated enum Kind: String, CaseIterable, Identifiable, Codable, Sendable {
    case siri, images, shortcuts, shortcutsPro, apps
    var id: String { rawValue }

    /// The rest, used or not. The bigger Shortcuts model only when it has a limit of its own.
    static func others(in reading: Reading) -> [Kind] { [.images, .shortcuts, .shortcutsPro, .apps].filter { ($0 != .shortcutsPro || reading[$0] != nil) && !(reading.isMixed && $0 == .apps) } }

    /// How its token issuer's name starts under the daily limits.
    var issuer: String {
        switch self {
        case .siri: "siri."
        case .images: "create."
        case .shortcuts: "automate."
        case .shortcutsPro: "premium-inference"
        case .apps: "extend."
        }
    }
}

nonisolated struct Feature: Identifiable, Equatable, Sendable {
    var kind: Kind
    /// Can be more than the limit: requests a device already has are still good after it starts over.
    var left: Int
    var limit: Int
    /// When everything starts over.
    var back: Date?
    var id: Kind { kind }
    var used: Int { max(0, limit - left) }
    /// Three matches of twenty.
    var isLow: Bool { limit > 0 && Double(left) <= max(1, Double(limit) * 0.15) }
}

nonisolated struct Reading: Equatable, Sendable {
    /// False while Apple hasn't turned the daily limits on for this Mac. Nil until it says.
    var isDaily: Bool?
    var features: [Feature] = []
    /// Shortcuts and apps have the same limit, and once in a while it isn't clear which one was used.
    var isMixed = false
    /// Together they're always right, even when it isn't clear which one was used.
    var both: Feature? {
        guard let one = self[.shortcuts], let two = self[.apps] else { return self[.shortcuts] ?? self[.apps] }
        return Feature(kind: .shortcuts, left: one.left + two.left, limit: one.limit + two.limit, back: one.back)
    }
    subscript(_ kind: Kind) -> Feature? { features.first { $0.kind == kind } }
}

nonisolated struct Ledger: Sendable {
    private struct Meter { var date: Date; var ends: Date?; var limit: [String: Int] = [:]; var remaining: [String: Int] = [:] }
    private struct Tokens { var date: Date; var issuer: String; var count: Int }

    private var isDaily: Bool?
    private var meters: [String: Meter] = [:]
    private var unnamed = Unnamed() // the log hides whose they are
    private var open: [String: String] = [:] // thread: the issuer its next lines are about
    private var cached: [String: Tokens] = [:]
    private var received: [Tokens] = []
    private var spent: [Tokens] = []

    static func field(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: name + "=") else { return nil }
        let value = text[start.upperBound...].prefix { !" ,\n>".contains($0) }
        return value.isEmpty || value.hasPrefix("<private") ? nil : String(value)
    }

    /// Apple writes these as 20.000000.
    static func number(_ name: String, in text: String) -> Int? {
        field(name, in: text).flatMap { Double($0) }.flatMap { $0.isFinite && abs($0) < 1_000_000_000 ? Int($0) : nil }
    }

    mutating func take(_ line: LogLine) {
        let text = line.message
        if text.contains("metered quota is disabled") {
            isDaily = false
        } else if text.contains("vault config decoded, meteredQuota.usages") {
            isDaily = true
            let meter = Meter(date: line.date, ends: Self.field("windowEnd", in: text).flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0 / 1000) })
            if let issuer = Self.field("issuer", in: text) {
                open[line.thread] = issuer; unnamed.close(line.thread)
                meters[issuer] = meter
            } else {
                open[line.thread] = nil
                unnamed.start(line.thread, line.date, ends: meter.ends)
            }
        } else if text.contains("metered quota, scope=") {
            guard let scope = Self.field("scope", in: text) else { return }
            let limit = Self.number("limit", in: text), remaining = Self.number("remaining", in: text)
            if let issuer = open[line.thread] {
                meters[issuer]?.limit[scope] = limit
                meters[issuer]?.remaining[scope] = remaining
            } else { unnamed.quota(line.thread, scope: scope, limit: limit, left: remaining) }
        } else if text.contains("usage cachedTokensCount=") {
            guard let count = Self.number("cachedTokensCount", in: text) else { return }
            if let issuer = Self.field("issuer", in: text) { cached[issuer] = Tokens(date: line.date, issuer: issuer, count: count) }
            else { unnamed.holds(count, line.date) }
        } else if text.contains("one time token issuer determined") {
            if let issuer = Self.field("issuerFromConfig", in: text) { spent.append(Tokens(date: line.date, issuer: issuer, count: 1)) }
        } else if text.hasPrefix("Received "), let from = text.range(of: " tokens from ") {
            let count = Int(text.dropFirst(9).prefix { $0.isNumber }) ?? 0
            let issuer = String(text[from.upperBound...].prefix { $0 != " " })
            received.append(Tokens(date: line.date, issuer: issuer, count: count))
            if issuer.hasSuffix(".issuer.apple.com"), let kind = Kind.allCases.first(where: { issuer.hasPrefix($0.issuer) }) { unnamed.received(count, for: kind, line.date) }
        }
    }

    /// Lines older than any limit counts aren't needed again.
    mutating func forget(before date: Date) {
        unnamed.forget(before: date)
        received.removeAll { $0.date < date }
        spent.removeAll { $0.date < date }
    }

    func reading(at now: Date = Date()) -> Reading {
        guard isDaily == true else { return Reading(isDaily: isDaily) }
        var features = Kind.allCases.compactMap { kind -> Feature? in
            guard let (issuer, meter) = meters.filter({ $0.key.hasPrefix(kind.issuer) }).max(by: { $0.value.date < $1.value.date }) else { return nil }
            let limit = meter.limit.values.reduce(0, +)
            if let ends = meter.ends, ends <= now { return Feature(kind: kind, left: limit, limit: limit, back: nil) } // a new day, not reported yet
            func sum(_ list: [Tokens], after date: Date) -> Int { list.filter { $0.issuer == issuer && $0.date > date }.reduce(0) { $0 + $1.count } }
            // The Mac gets tokens in batches. Ones it got but hasn't used can still be used.
            let since = cached[issuer]?.date ?? .distantPast
            let inHand = max(0, (cached[issuer]?.count ?? 0) + sum(received, after: since) - sum(spent, after: since))
            let left = meter.remaining.values.reduce(0, +) - sum(received, after: meter.date) + inHand
            return Feature(kind: kind, left: max(0, left), limit: max(limit, 0), back: meter.ends)
        }.filter { $0.limit > 0 }
        // The newer lines count, for the day someone turns names on or off.
        if let latest = unnamed.latest, latest > meters.values.map(\.date).max() ?? .distantPast {
            let new = unnamed.features(at: now), kinds = Set(new.map(\.kind))
            features = new + features.filter { !kinds.contains($0.kind) }
        }
        return Reading(isDaily: true, features: features, isMixed: meters.isEmpty && unnamed.isMixed)
    }
}
