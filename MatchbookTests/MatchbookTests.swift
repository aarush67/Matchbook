//
//  MatchbookTests.swift
//  MatchbookTests
//
//  Created by Aarush Prakash on 12/24/26.
//

import Foundation
import Testing
@testable import Matchbook

@MainActor
struct MatchbookTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The wording is the one built into macOS 27.3.1.
    private func daily() -> Ledger {
        var ledger = Ledger()
        let ends = Int(now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        func add(_ minutesAgo: Double, _ text: String, _ thread: String = "a") { ledger.take(LogLine(date: now.addingTimeInterval(-minutesAgo * 60), thread: thread, message: text)) }
        add(10, "A1: vault config decoded, meteredQuota.usages.count=2, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=siri.issuer.apple.com")
        add(10, "A2: vault config decoded, meteredQuota.usages.count=1, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=create.issuer.apple.com", "b") // another thread in between
        add(10, "A1: metered quota, scope=100, limit=20.000000, remaining=10.000000")
        add(10, "A2: metered quota, scope=100, limit=10.000000, remaining=10.000000", "b")
        add(10, "A1: metered quota, scope=300, limit=100.000000, remaining=85.000000")
        add(10, "A1: usage cachedTokensCount=2, issuer=siri.issuer.apple.com")
        return ledger
    }

    @Test func addsThePoolsAndWhatsInHand() {
        var ledger = daily()
        #expect(ledger.reading(at: now).isDaily == true)
        #expect(ledger.reading(at: now)[.siri] == Feature(kind: .siri, left: 97, limit: 120, back: now.addingTimeInterval(3600)))
        #expect(ledger.reading(at: now)[.images]?.left == 10)
        #expect(Kind.others(in: ledger.reading(at: now)) == [.images, .shortcuts, .apps])
        // A batch of five moves from Apple's number to this Mac, and one is used.
        ledger.take(LogLine(date: now.addingTimeInterval(-60), message: "Received 5/5/5 tokens from siri.issuer.apple.com (expirations: key = 1)"))
        #expect(ledger.reading(at: now)[.siri]?.left == 97)
        ledger.take(LogLine(date: now.addingTimeInterval(-30), message: "one time token issuer determined, issuerFromConfig=siri.issuer.apple.com, workloadType=pcc-agent"))
        #expect(ledger.reading(at: now)[.siri]?.left == 96)
    }

    @Test func aNewDayIsAFullBook() { #expect(daily().reading(at: now.addingTimeInterval(7200))[.siri]?.left == 120) }

    @Test func saysWhenTheDailyLimitsAreOff() {
        var ledger = daily()
        ledger.take(LogLine(date: now, message: "metered quota is disabled, usage=<private>"))
        #expect(ledger.reading(at: now) == Reading(isDaily: false))
        #expect(Ledger().reading(at: now) == Reading())
    }

    /// What a Mac writes when nobody changed its logging: numbers, no names.
    @Test func worksWithoutNames() {
        var ledger = Ledger()
        let ends = Int(now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        func add(_ minutesAgo: Double, _ text: String, _ thread: String = "a") { ledger.take(LogLine(date: now.addingTimeInterval(-minutesAgo * 60), thread: thread, message: text)) }
        func opens(_ minutesAgo: Double, _ thread: String) { add(minutesAgo, "vault config decoded, meteredQuota.usages.count=2, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=<private>", thread) }
        opens(10, "a"); opens(10, "b")
        add(10, "metered quota, scope=200, limit=0.000000, remaining=0.000000")
        add(10, "metered quota, scope=100, limit=10.000000, remaining=2.000000", "b")
        add(10, "metered quota, scope=100, limit=20.000000, remaining=20.000000")
        #expect(ledger.reading(at: now).features == [Feature(kind: .siri, left: 20, limit: 20, back: now.addingTimeInterval(3600))])
        opens(5, "c"); add(5, "metered quota, scope=100, limit=20.000000, remaining=13.000000", "c"); add(5, "usage cachedTokensCount=4, issuer=<private>", "d")
        #expect(ledger.reading(at: now)[.siri]?.left == 17)
        add(4, "usage cachedTokensCount=0, issuer=<private>", "e") // about some other limit
        #expect(ledger.reading(at: now)[.siri]?.left == 17)
        opens(1, "b"); add(1, "metered quota, scope=100, limit=10.000000, remaining=1.000000", "b") // only images were asked for
        #expect(ledger.reading(at: now)[.siri]?.left == 17)
        #expect(ledger.reading(at: now.addingTimeInterval(7200))[.siri]?.left == 20)
        ledger.forget(before: now)
        #expect(ledger.reading(at: now).features.isEmpty)
    }

    /// 3 from last night, 5 fetched today and 2 used: a real morning on an iPhone.
    @Test func showsMoreThanTheLimitWhenThereIs() {
        let lines = ["vault config decoded, meteredQuota.usages.count=2, windowEnd=\(Int(now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)), usedFromOverdraft=0.000000, issuer=<private>", "metered quota, scope=100, limit=20.000000, remaining=15.000000", "usage cachedTokensCount=6, issuer=<private>"]
        #expect(PhoneBook(lines, at: now)?.left == 21)
        var ledger = Ledger()
        for line in lines { ledger.take(LogLine(date: now, message: line)) }
        #expect(ledger.reading(at: now)[.siri]?.left == 21)
        #expect(Tiles.lit(21, of: 20, count: 20) == 20)
        #expect(Words.left(21, of: 20) == "21 left" && Words.left(14, of: 20) == "14 of 20 left")
    }

    @Test func followsWhenAppleChangesTheLimit() {
        for new in [15, 40] {
            var ledger = Ledger()
            for i in 0..<16 {
                let limit = i < 8 ? 20 : new
                for text in ["vault config decoded, meteredQuota.usages.count=2, windowEnd=\(Int(now.addingTimeInterval(9000).timeIntervalSince1970 * 1000)), usedFromOverdraft=0.000000, issuer=<private>", "metered quota, scope=100, limit=\(limit).000000, remaining=\(limit - 3).000000"] { ledger.take(LogLine(date: now.addingTimeInterval(Double(i) * 60), message: text)) }
            }
            #expect(ledger.reading(at: now.addingTimeInterval(1000))[.siri]?.limit == new)
            #expect(ledger.reading(at: now.addingTimeInterval(1000))[.siri]?.left == new - 3)
        }
    }

    /// The welcome window's twenty matches make any number of them.
    @Test func matchesStandForAnyLimit() {
        for groups in 1...20 {
            let stand = Stand(groups: groups, up: groups - 1), all = 0..<Stand.all
            #expect(Set(all.map(stand.group)) == Set(0..<groups))
            #expect(Set(all.filter { !stand.isUp($0) }.map(stand.group)) == [groups - 1])
            #expect(all.allSatisfy { stand.x($0) - stand.head / 2 > 20 && stand.x($0) + stand.head / 2 < Stand.size.width - 20 })
        }
    }

    @Test func releaseNotesAreReadLineByLine() {
        let lines = NoteLine.lines("## New\n\n- One **bold**\n* Two\nJust text")
        #expect(lines.map { String($0.text.characters) } == ["New", "One bold", "Two", "Just text"])
        #expect(lines.map(\.isPoint) == [false, true, true, false] && lines[0].isTitle && !lines[1].isTitle)
        #expect(NoteLine.lines(" \n").isEmpty)
    }

    @Test func phonesKeepTheirPlace() {
        let a = Phone(id: "a", name: "A"), b = Phone(id: "b", name: "B")
        #expect(Model.merge([], found: [a, b]) == [a, b])
        #expect(Model.merge([a, b], found: [b, a]) == [a, b])
        #expect(Model.merge([a, b], found: []) == [a, b])
        #expect(Model.merge([a], found: [b, Phone(id: "a", name: "New name")]) == [Phone(id: "a", name: "New name"), b])
    }

    @Test func wiFiStepsCheckThemselvesOff() {
        let mine = Phone(id: "a", name: "A"), other = Link(phone: Phone(id: "b", name: "B"), isCable: false, isWiFiOn: true)
        var setup = WiFiSetup()
        setup.take([other]) // someone else's on Wi-Fi changes nothing
        #expect(setup == WiFiSetup())
        setup.take([Link(phone: mine, isCable: true, isWiFiOn: false), other])
        #expect(setup.phone == mine && !setup.isOn && !setup.isDone)
        setup.take([Link(phone: mine, isCable: true, isWiFiOn: true), other])
        #expect(setup.isOn && !setup.isDone)
        setup.take([other]) // unplugged, and not back yet
        #expect(setup.isOn && !setup.isDone)
        setup.take([other, Link(phone: mine, isCable: false, isWiFiOn: true)])
        #expect(setup.isDone && setup.phone == mine)
    }

    /// The first phone answers after the second was picked.
    @MainActor @Test func aLateAnswerIsIgnored() async throws {
        let store = UserDefaults(suiteName: "MatchbookTests.phone")!
        store.removePersistentDomain(forName: "MatchbookTests.phone")
        let model = Model(store: store)
        let ends = Int(Date().addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        model.readLimits = { phone in
            try? await Task.sleep(for: .seconds(phone.id == "slow" ? 0.5 : 0.1))
            if phone.id == "away" { throw PhoneLink.Problem.locked }
            return ["meteredQuota.usages.count=1, windowEnd=\(ends)", "metered quota, scope=100, limit=20.000000, remaining=\(phone.id == "slow" ? 3 : 12).000000"]
        }
        model.phone = Phone(id: "slow", name: "Slow")
        model.phone = Phone(id: "quick", name: "Quick")
        try await Task.sleep(for: .seconds(0.9))
        #expect(model.phoneBook?.left == 12 && model.phoneState == .idle && model.phoneTrouble == nil)
        model.phone = Phone(id: "away", name: "Away")
        try await Task.sleep(for: .seconds(0.4))
        #expect(model.phoneBook == nil && model.phoneTrouble == .locked)
        model.readPhone()
        #expect(model.phoneState == .reading && model.phoneTrouble == .locked) // the words stay while it tries again
        store.removePersistentDomain(forName: "MatchbookTests.phone")
    }

    @Test func carriesOnWhenNamesGoAway() {
        var ledger = daily()
        let ends = Int(now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        for text in ["vault config decoded, meteredQuota.usages.count=2, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=<private>", "metered quota, scope=100, limit=120.000000, remaining=60.000000"] { ledger.take(LogLine(date: now, thread: "z", message: text)) }
        #expect(ledger.reading(at: now)[.siri]?.left == 60)
        #expect(ledger.reading(at: now)[.images]?.left == 10)
    }

    /// The order of a real day: open a feature, use it, and macOS fetches five requests by name.
    @Test func tellsTheOthersApartWithoutNames() {
        var ledger = Ledger()
        let ends = Int(now.addingTimeInterval(36000).timeIntervalSince1970 * 1000)
        func at(_ second: Double, _ text: String) { ledger.take(LogLine(date: now.addingTimeInterval(second), thread: "a", message: text)) }
        func limit(_ second: Double, _ limit: Int, _ left: Int, held: Int) {
            at(second, "vault config decoded, meteredQuota.usages.count=2, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=<private>")
            at(second, "metered quota, scope=100, limit=\(limit).000000, remaining=\(left).000000")
            at(second + 0.01, "usage cachedTokensCount=\(held), issuer=<private>")
        }
        func got(_ second: Double, _ name: String) { at(second, "Received 5/5/5 tokens from \(name).issuer.apple.com (expirations: key = 1, token = 2)") }
        func left(_ kind: Kind) -> Int? { ledger.reading(at: now.addingTimeInterval(1000))[kind]?.left }
        limit(0, 20, 20, held: 0); got(5, "siri"); limit(10, 20, 15, held: 4)
        #expect(left(.siri) == 19 && left(.images) == nil)
        limit(20, 10, 10, held: 0); limit(21, 20, 15, held: 4); got(30, "create")
        #expect(left(.images) == 9)
        limit(40, 5, 5, held: 0); got(50, "automate"); at(50.5, "Received 50/50/50 tokens from reputation.issuer.apple.com (expirations: key = 1)")
        #expect(left(.shortcuts) == 4 && left(.apps) == nil)
        limit(100, 5, 5, held: 0); got(110, "extend") // the same limit, but still full, so it isn't Shortcuts'
        #expect(left(.apps) == 4 && left(.shortcuts) == 4 && left(.images) == 9 && left(.siri) == 19)
        at(115, "usage cachedTokensCount=3, issuer=<private>")
        #expect(left(.apps) == 3 && left(.shortcuts) == 4 && !ledger.reading(at: now).isMixed)
        limit(400, 10, 5, held: 2)
        #expect(left(.images) == 7)
        limit(500, 5, 0, held: 2) // Shortcuts or apps? Only the sum is sure.
        #expect(ledger.reading(at: now).isMixed && Kind.others(in: ledger.reading(at: now)) == [.images, .shortcuts])
        #expect(ledger.reading(at: now).both?.limit == 10)
        #expect(ledger.reading(at: now.addingTimeInterval(40000)).features.allSatisfy { $0.left == $0.limit })
    }

    @Test func readsTheLogsOwnFormat() throws {
        let json = #"{"timestamp":"2026-12-24 23:10:56.486321-0500","eventMessage":"hi","processImagePath":"\/x\/privatecloudcomputed","userID":501,"processID":1,"threadID":2,"category":"A"}"#
        let line = try #require(LogLine(json: Data(json.utf8), user: 501))
        #expect(line.thread == "1:2")
        #expect(abs(line.date.timeIntervalSince1970 - 1_798_171_856.486) < 0.01)
        #expect(LogLine(json: Data(json.utf8), user: 504) == nil) // someone else on this Mac
        #expect(LogLine(json: Data(#"{"count":292,"finished":1}"#.utf8)) == nil)
    }

    @Test func joinsLinesThatArriveInPieces() {
        let buffer = LineBuffer()
        #expect(buffer.add(Data("one\ntw".utf8)) == [Data("one".utf8)])
        #expect(buffer.add(Data("o\n\nthree".utf8)) == [Data("two".utf8), Data()])
        #expect(buffer.add(Data("\n".utf8)) == [Data("three".utf8)])
    }

    @Test func lightsATileForEachRequest() {
        #expect(Tiles.count(20) == 20 && Tiles.count(5) == 5 && Tiles.count(120) == 20)
        #expect(Tiles.lit(13, of: 20, count: 20) == 13)
        #expect(Tiles.lit(1, of: 120, count: 20) == 1) // never looks empty before it is
        #expect(Tiles.lit(0, of: 20, count: 20) == 0 && Tiles.lit(25, of: 20, count: 20) == 20 && Tiles.lit(1, of: 0, count: 1) == 0)
    }

    @Test func saysItInWords() {
        #expect(Words.headline(mac: 18, phone: 13) == "13 Siri requests left on your iPhone and 18 on your Mac")
        #expect(Words.headline(mac: 0, phone: 1) == "1 Siri request left on your iPhone and none on your Mac")
        #expect(Words.headline(mac: 0, phone: nil) == "No Siri requests left on your Mac")
        #expect(Words.headline(mac: 0, phone: 0) == "No Siri requests left on your iPhone or Mac")
        #expect(Words.headline(mac: nil, phone: nil) == nil)
        #expect(Words.low(Feature(kind: .siri, left: 3, limit: 20), on: "your iPhone") == "3 Siri AI requests left on your iPhone")
        #expect(Words.low(Feature(kind: .siri, left: 0, limit: 20), on: "your Mac") == "No Siri AI requests left on your Mac")
    }

    @Test func warnsOnceOnTheWayDown() {
        func siri(_ left: Int) -> Feature { Feature(kind: .siri, left: left, limit: 20) }
        #expect(Model.warning(siri(4), siri(3)))
        #expect(!Model.warning(siri(3), siri(2)))
        #expect(Model.warning(siri(1), siri(0)))
        #expect(!Model.warning(siri(0), siri(3)))
        #expect(!Model.warning(nil, siri(1)))
    }

    @Test func saysMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = calendar.startOfDay(for: now), next = try #require(calendar.date(byAdding: .day, value: 1, to: start))
        #expect(Words.back(Feature(kind: .siri, left: 3, limit: 20, back: next), now: now, calendar: calendar) == "Starts over at midnight")
        #expect(Words.time(next.addingTimeInterval(3600), now: now, calendar: calendar).hasSuffix("tomorrow"))
    }

    // MARK: The iPhone hides names, so only numbers are left to go by.

    @Test func readsAPhonesNumbers() throws {
        let ends = Int(now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)
        let book = try #require(PhoneBook([
            "metered quota is disabled, usage=<private>",
            "<private> vault config decoded, meteredQuota.usages.count=1, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=<private>", "metered quota, scope=100, limit=10.000000, remaining=9.000000",
            "<private> vault config decoded, meteredQuota.usages.count=2, windowEnd=\(ends), usedFromOverdraft=0.000000, issuer=<private>", "metered quota, scope=100, limit=20.000000, remaining=14.000000", "metered quota, scope=300, limit=100.000000, remaining=80.000000", "usage cachedTokensCount=3, issuer=<private>", "usage cachedTokensCount=4, issuer=<private>"], at: now))
        #expect(book.left == 97 && book.limit == 120 && book.isDaily)
        #expect(!book.isOver(at: now) && book.isOver(at: now.addingTimeInterval(3600)))
        #expect(PhoneBook(["metered quota is disabled, usage=<private>"])?.isDaily == false)
        #expect(PhoneBook([]) == nil)
        #expect(PhoneBook(["metered quota, scope=100, limit=<private>, remaining=<private>"]) == nil) // hidden after all
        #expect(Words.phone(book, .away, now: now).hasPrefix("of 120 left"))
        #expect(!Words.phone(book, .away, now: now.addingTimeInterval(4000)).contains("120"))
    }

    @Test func readsThePhonesRecords() {
        func record(_ image: String, _ message: String) -> Data {
            var data = Data(count: TraceRecord.header)
            data[107] = UInt8(image.utf8.count + 1); data[109] = UInt8(message.utf8.count + 1)
            return data + Data("/usr/x\0\(image)\0\(message)\0sub\0cat\0".utf8)
        }
        let one = record("Daemon", "metered quota, scope=100")
        #expect(TraceRecord.message(one) == "metered quota, scope=100")
        for size in 0..<one.count { _ = TraceRecord.message(one.prefix(size)) } // cut short: never crashes
        #expect(TraceRecord.message(one.prefix(140)) == nil)
        #expect(TraceRecord.number(Data([1, 2]), 0, 2) == 513)
    }

    @Test func savesForTheiPhone() throws {
        let drive = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(!Model.save("x", in: drive)) // iCloud Drive is off
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: drive) }
        let reading = Reading(isDaily: true, features: [Feature(kind: .siri, left: 14, limit: 20), Feature(kind: .apps, left: 1, limit: 2)])
        #expect(Model.save(Words.forPhone(reading), in: drive))
        let text = try String(contentsOf: drive.appending(path: "Matchbook/Matchbook.txt"), encoding: .utf8)
        #expect(text.hasPrefix("Siri AI: 14 of 20 left\nApple’s cloud in apps: 1 of 2 left\n\nSaved "))
    }

    @Test func onlyAnswersItsOwnDroplet() {
        let mac = Feature(kind: .siri, left: 14, limit: 20, back: now.addingTimeInterval(3600))
        func ask(_ callback: String, id: String = "A-1", on: Bool = true) -> String? {
            var url = URLComponents(string: "matchbook://left")!
            url.queryItems = [URLQueryItem(name: "requestId", value: id), URLQueryItem(name: "callback", value: callback)]
            return Droppy.answer(url.url!, isOn: on, mac: mac, isDaily: true, hasPhone: false, phone: nil, now: now)?.absoluteString
        }
        let good = "droppy://droplet/matchbook/left"
        #expect(ask(good) == good + "?requestId=A-1&mac=14&macLimit=20&macEnds=1800003600&macDaily=1&hasPhone=0")
        #expect(ask(good, on: false) == good + "?requestId=A-1&off=1")
        #expect(ask("droppy-playground://droplet/matchbook/left") != nil)
        for bad in ["https://example.com/matchbook/left", "droppy://droplet/other/left", "droppy://droplet/matchbook/left?x=1", "droppy://a@droplet/matchbook/left", "file:///matchbook/left", ""] { #expect(ask(bad) == nil) }
        #expect(ask(good, id: "a&b") == nil)
        #expect(ask(good, id: "") == nil)
    }
}
