//  Everything Matchbook says about a number.

import Foundation

extension Kind {
    var name: String {
        switch self {
        case .siri: "Siri AI"
        case .images: "Images and Photos"
        case .shortcuts: "Cloud model in Shortcuts"
        case .shortcutsPro: "Cloud Pro in Shortcuts"
        case .apps: "Apple’s cloud in apps"
        }
    }
}

enum Words {
    static func time(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.startOfDay(for: date) == date, date.timeIntervalSince(now) <= 86400 { return "midnight" }
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let last = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: last) { return time + " yesterday" }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: next) { return time + " tomorrow" }
        return date.formatted(.dateTime.weekday(.wide).hour().minute())
    }

    static func back(_ feature: Feature, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let back = feature.back else { return feature.used == 0 ? "None used" : "" }
        return "Starts over at \(time(back, now: now, calendar: calendar))"
    }

    static func headline(mac: Int?, phone: Int?) -> String? {
        func requests(_ count: Int) -> String { count == 0 ? "No Siri requests" : count == 1 ? "1 Siri request" : "\(count.formatted()) Siri requests" }
        switch (phone, mac) {
        case (0?, 0?): return "No Siri requests left on your iPhone or Mac"
        case let (phone?, mac?): return "\(requests(phone)) left on your iPhone and \(mac == 0 ? "none" : mac.formatted()) on your Mac"
        case let (phone?, nil): return "\(requests(phone)) left on your iPhone"
        case let (nil, mac?): return "\(requests(mac)) left on your Mac"
        default: return nil
        }
    }

    static func left(_ left: Int, of limit: Int) -> String { left > limit ? "\(left) left" : "\(left) of \(limit) left" }

    static func low(_ feature: Feature, on device: String) -> String {
        feature.left == 0 ? "No \(feature.kind.name) requests left on \(device)" : "\(feature.left) \(feature.kind.name) \(feature.left == 1 ? "request" : "requests") left on \(device)"
    }

    /// Under the numbers: how old the iPhone's is when that matters, or when they start over.
    static func ends(_ mac: Feature?, _ phone: PhoneBook?, now: Date = Date()) -> String {
        if let phone, phone.left != nil, !phone.isOver(at: now), now.timeIntervalSince(phone.date) > 1800 { return "iPhone read at \(time(phone.date, now: now))" }
        guard let date = mac?.back ?? phone?.ends, date > now else { return "Siri AI" }
        return "Siri AI, starts over at \(time(date, now: now))"
    }

    /// What the iPhone shows.
    static func phone(_ book: PhoneBook?, _ state: Model.PhoneState, now: Date = Date()) -> String {
        if state == .reading, book == nil { return "Reading its number…" }
        guard let book else {
            switch state {
            case .locked: return "Unlock it, and tap Trust if it asks."
            case .silent: return "It didn’t answer. Try again in a minute."
            default: return "It isn’t answering. Unlock it, or connect it with a cable."
            }
        }
        if !book.isDaily { return "The new limits aren’t on yet" }
        if book.isOver(at: now) { return "Started over. Connect it to read the number." }
        return "of \(book.limit ?? 0) left for Siri AI, as of \(time(book.date, now: now))"
    }

    static func forPhone(_ reading: Reading, phone: Phone? = nil, book: PhoneBook? = nil, now: Date = Date()) -> String {
        var own = ""
        if let phone, let book, let left = book.left, !book.isOver(at: now) { own = "\(phone.name)\n\(Self.left(left, of: book.limit ?? 0)) for Siri AI, as of \(time(book.date, now: now))\n\nYour Mac\n" }
        return own + reading.features.map { "\($0.kind.name): \(left($0.left, of: $0.limit))" }.joined(separator: "\n")
            + "\n\nSaved \(now.formatted(date: .abbreviated, time: .shortened))\n"
    }
}
