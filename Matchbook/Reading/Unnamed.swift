//  Works out which limit is which when the log hides the names. The biggest is Siri AI. The others are told
//  by the line macOS writes when it fetches a few requests at once: it names the feature, and the limit
//  that was looked up just before is the one it's from.

import Foundation

nonisolated struct Unnamed: Sendable {
    private struct Meter { var date: Date; var ends: Date?; var limits: [String: Int] = [:]; var lefts: [String: Int] = [:]; var held: Int?
        var limit: Int { limits.values.reduce(0, +) }
        var left: Int { lefts.values.reduce(0, +) } }
    private struct Count { var limit: Int; var left: Int; var held: Int; var ends: Date?; var date: Date }

    private var meters: [Meter] = []
    private var open: [String: Int] = [:]
    private var known: [Kind: Count] = [:]
    private var current: Kind?
    /// Two features with the same limit and the same numbers can't be told apart any more.
    private(set) var isMixed = false
    private static let near = 180.0

    var latest: Date? { meters.last?.date }
    /// Siri AI's is asked for again and again, so it's always among the last few. An older one can be from before Apple changed it.
    private var recent: ArraySlice<Meter> { meters.suffix(6) }
    private var biggest: Int { recent.map(\.limit).max() ?? 0 }

    mutating func start(_ thread: String, _ date: Date, ends: Date?) {
        open[thread] = meters.count
        meters.append(Meter(date: date, ends: ends))
    }

    mutating func quota(_ thread: String, scope: String, limit: Int?, left: Int?) {
        guard let i = open[thread], meters.indices.contains(i) else { return }
        meters[i].limits[scope] = limit
        meters[i].lefts[scope] = left
    }

    mutating func close(_ thread: String) { open[thread] = nil }

    /// Requests this Mac already has. Only lines right after a limit are about it. Two limits can report at once, and then the other one's is mostly 0.
    mutating func holds(_ count: Int, _ date: Date) {
        if let last = meters.last, date.timeIntervalSince(last.date) < 0.5 {
            meters[meters.count - 1].held = max(last.held ?? 0, count)
            settle(meters[meters.count - 1])
        } else if let current, var one = known[current], date.timeIntervalSince(one.date) < Self.near, count == one.held - 1 {
            one.held = count; one.date = date // one was used
            known[current] = one
        }
    }

    private mutating func settle(_ meter: Meter) {
        guard meter.limit > 0, meter.limit < biggest else { return }
        let fits = known.filter { $0.value.limit == meter.limit && $0.value.left == meter.left && $0.value.ends == meter.ends }
        guard let one = fits.keys.contains(where: { $0 == current }) ? current : fits.max(by: { $0.value.date < $1.value.date })?.key else { return }
        if fits.count > 1 { isMixed = true }
        known[one]?.held = meter.held ?? 0
        known[one]?.date = meter.date
        current = one
    }

    /// macOS fetched `count` requests for `kind`, because one was needed.
    mutating func received(_ count: Int, for kind: Kind, _ date: Date) {
        guard kind != .siri, count > 0 else { return }
        if var one = known[kind], one.ends.map({ $0 > date }) ?? true {
            one.left = max(0, one.left - count); one.held += count - 1; one.date = date
            known[kind] = one
        } else {
            let taken = known.filter { $0.key != kind }.values
            guard let meter = meters.last(where: { meter in
                meter.limit > 0 && meter.limit < biggest && meter.date <= date && date.timeIntervalSince(meter.date) < Self.near
                    && !taken.contains { $0.limit == meter.limit && $0.left == meter.left && $0.ends == meter.ends }
            }) else { return }
            known[kind] = Count(limit: meter.limit, left: max(0, meter.left - count), held: (meter.held ?? 0) + count - 1, ends: meter.ends, date: date)
        }
        current = kind
    }

    mutating func forget(before date: Date) {
        if meters.contains(where: { $0.date < date }) { meters.removeAll { $0.date < date }; open = [:] }
        known = known.filter { $0.value.date >= date }
        if known.count < 2 { isMixed = false }
    }

    func features(at now: Date) -> [Feature] {
        guard let siri = recent.max(by: { ($0.limit, $0.date) < ($1.limit, $1.date) }), siri.limit > 0 else { return [] }
        func feature(_ kind: Kind, _ limit: Int, _ left: Int, _ ends: Date?) -> Feature {
            let isOver = ends.map { $0 <= now } ?? false
            return Feature(kind: kind, left: isOver ? limit : max(0, left), limit: limit, back: isOver ? nil : ends)
        }
        return [feature(.siri, siri.limit, siri.left + (siri.held ?? 0), siri.ends)]
            + Kind.allCases.compactMap { kind in known[kind].map { feature(kind, $0.limit, $0.left + $0.held, $0.ends) } }
    }
}
