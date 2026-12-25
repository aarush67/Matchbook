//  Keeps the count up to date and remembers what you chose.

import Combine
import ServiceManagement
import SwiftUI
import UserNotifications

final class Model: ObservableObject {
    enum Page { case book, settings }

    @Published private(set) var page = Page.book
    @Published private(set) var reading = Reading()
    @Published private(set) var isReading = false
    @Published private(set) var problem: String?

    @Published var showsNumber: Bool { didSet { store.set(showsNumber, forKey: "showsNumber") } }
    @Published var warns: Bool { didSet { store.set(warns, forKey: "warns"); if warns, !oldValue { askToNotify() } } }
    @Published var savesForPhone: Bool { didSet { store.set(savesForPhone, forKey: "savesForPhone"); if savesForPhone { saveForPhone() } else { phoneProblem = nil } } }
    /// The Matchbook droplet in Droppy may ask for the numbers.
    @Published var showsInDroppy: Bool { didSet { store.set(showsInDroppy, forKey: "showsInDroppy") } }
    @Published var opensAtLogin: Bool {
        didSet {
            guard opensAtLogin != oldValue, opensAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do { if opensAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { opensAtLogin = oldValue }
        }
    }
    @Published private var phoneProblem: String?

    /// The iPhone whose number is shown too. None until someone picks one.
    @Published var phone: Phone? {
        didSet {
            guard phone != oldValue else { return }
            store.set(phone.flatMap { try? JSONEncoder().encode($0) }, forKey: "phone")
            turn += 1; phoneTrouble = nil
            phoneBook = nil; phoneState = .idle; phoneReadAt = .distantPast
            store.removeObject(forKey: "phoneBook")
            readPhone()
        }
    }
    enum PhoneState { case idle, reading, away, locked, silent }
    @Published private(set) var phoneState = PhoneState.idle
    /// Why the last try didn't work. Stays while it's tried again, so the words don't jump.
    @Published private(set) var phoneTrouble: PhoneState?
    @Published private(set) var phoneBook: PhoneBook?
    /// The ones to pick from.
    @Published private(set) var phones: [Phone] = []
    /// The ones that answer right now.
    @Published private(set) var links: [Link] = []
    private var phoneReadAt = Date.distantPast

    private let store: UserDefaults
    private var ledger = Ledger()
    private var work: Task<Void, Never>?
    private var clock: Timer?
    private var askedAt = Date.distantPast

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["showsNumber": true])
        showsNumber = store.bool(forKey: "showsNumber")
        warns = store.bool(forKey: "warns")
        savesForPhone = store.bool(forKey: "savesForPhone")
        showsInDroppy = store.bool(forKey: "showsInDroppy")
        opensAtLogin = SMAppService.mainApp.status == .enabled
        phone = store.data(forKey: "phone").flatMap { try? JSONDecoder().decode(Phone.self, from: $0) }
        phoneBook = store.data(forKey: "phoneBook").flatMap { try? JSONDecoder().decode(PhoneBook.self, from: $0) }
        store.removeObject(forKey: "rules") // from before the daily limits
    }

    /// Siri AI on this Mac.
    var shown: Feature? { reading[.siri] }

    func go(_ page: Page) { self.page = page }
    let updates = Updates()
    /// Shows the welcome window again.
    var welcome: () -> Void = {}

    // MARK: Reading the log

    func start() {
        clock = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        listen()
        readPhone()
    }

    func stop() { work?.cancel(); soon?.cancel() }

    private var ticks = 0
    private func tick() {
        ticks += 1
        if ticks % 15 == 0 {
            count()
            // A new day: Apple's number is asked for until it's there.
            if let siri = shown, siri.back == nil, Date().timeIntervalSince(askedAt) > 300 { ask() }
            if phoneBook?.isOver() == true, Date().timeIntervalSince(phoneReadAt) > 300 { readPhone() }
        }
        if ticks % 450 == 0 { readPhone() } // every 15 minutes, when it can be reached
    }

    private func listen() {
        work?.cancel()
        isReading = true
        work = Task { [weak self] in
            while !Task.isCancelled {
                let live = LogReader.live() // first, so nothing falls between the two
                do {
                    let day = try await LogReader.lastDay()
                    guard let self, !Task.isCancelled else { return }
                    var fresh = Ledger()
                    day.forEach { fresh.take($0) }
                    self.ledger = fresh
                    self.problem = nil
                    self.isReading = false
                    self.count()
                    self.ask() // the last number can be hours old
                    let last = day.last?.date ?? .distantPast
                    for await line in live where line.date > last {
                        self.ledger.take(line)
                        self.count()
                        if LogReader.isRequest(line.message) { self.askSoon() }
                    }
                } catch {
                    self?.isReading = false
                    self?.problem = "Matchbook needs an admin account to read the log"
                }
                try? await Task.sleep(for: .seconds(20)) // the log tool stopped: start over
            }
        }
    }

    private func count() {
        ledger.forget(before: Date().addingTimeInterval(-2 * 86400))
        let old = reading, new = ledger.reading()
        guard new != old else { return }
        reading = new
        if warns { warn(old, new) }
        if savesForPhone { saveForPhone() }
    }

    private func ask() {
        guard Date().timeIntervalSince(askedAt) > 60 else { return }
        askedAt = Date()
        LogReader.askForLimits()
    }

    private var soon: Task<Void, Never>?
    /// After a request. Apple's number can take a few minutes to follow, so it's asked for more than once.
    private func askSoon() {
        soon?.cancel()
        soon = Task { [weak self] in
            for wait in [6.0, 60, 240] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                self?.askedAt = Date()
                LogReader.askForLimits()
            }
        }
    }

    func refresh() { askedAt = .distantPast; ask(); readPhone() }

    /// Apple's number can be five minutes old, so it's asked for again when someone looks.
    func opened() {
        if Date().timeIntervalSince(phoneReadAt) > 120 { readPhone() }
        if page == .book, Date().timeIntervalSince(askedAt) > 300 { ask() }
    }

    func answerDroppy(_ url: URL) {
        guard let answer = Droppy.answer(url, isOn: showsInDroppy, mac: shown, isDaily: reading.isDaily, hasPhone: phone != nil, phone: phoneBook) else { return }
        Droppy.send(answer)
        guard showsInDroppy else { return }
        if url.query()?.contains("fresh=1") == true { refresh() } else { opened() }
    }

    // MARK: Warnings

    private func askToNotify() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { allowed, _ in
            Task { @MainActor [weak self] in if !allowed { self?.warns = false } }
        }
    }

    /// Once on the way down, and once when they're gone.
    nonisolated static func warning(_ old: Feature?, _ new: Feature) -> Bool {
        guard let old, new.left < old.left else { return false }
        return (new.isLow && !old.isLow) || (new.left == 0 && old.left > 0)
    }

    private func warn(_ old: Reading, _ new: Reading) {
        for feature in new.features where Self.warning(old[feature.kind], feature) {
            tell(feature, on: "your Mac")
        }
    }

    private func tell(_ feature: Feature, on device: String) {
        let content = UNMutableNotificationContent()
        content.title = Words.low(feature, on: device)
        content.body = Words.back(feature)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: device + feature.kind.rawValue, content: content, trigger: nil))
    }

    // MARK: iPhone

    /// Goes up when another phone is picked, so an answer that comes late is ignored.
    private var turn = 0
    var readLimits: (Phone) async throws -> [String] = { try await PhoneLink.limits(of: $0) }

    func readPhone() {
        guard let phone, phoneState != .reading else { return }
        phoneState = .reading
        phoneReadAt = Date()
        let mine = turn
        Task {
            let state: PhoneState, book: PhoneBook?
            do { book = PhoneBook(try await readLimits(phone)); state = book == nil ? .silent : .idle }
            catch PhoneLink.Problem.locked { book = nil; state = .locked }
            catch PhoneLink.Problem.noAnswer { book = nil; state = .silent }
            catch { book = nil; state = .away }
            guard mine == turn else { return }
            phoneTrouble = state == .idle ? nil : state
            phoneState = state
            guard let book else { return }
            if warns, let new = book.siri, Self.warning(phoneBook?.siri, new) { tell(new, on: "your iPhone") }
            phoneBook = book
            store.set(try? JSONEncoder().encode(book), forKey: "phoneBook")
            if savesForPhone { saveForPhone() }
        }
    }

    func findPhones() { Task { await lookForPhones() } }
    func lookForPhones() async {
        let found = await PhoneLink.links()
        if found != links { links = found }
        let all = Self.merge(phones, found: found.map(\.phone))
        if all != phones { phones = all }
    }

    /// An iPhone on Wi-Fi stops answering when it sleeps, so one that was here keeps its place in the list.
    nonisolated static func merge(_ old: [Phone], found: [Phone]) -> [Phone] {
        old.map { one in found.first { $0.id == one.id } ?? one } + found.filter { new in !old.contains { $0.id == new.id } }
    }

    /// A small text file in iCloud Drive, which a shortcut on the iPhone can show.
    private func saveForPhone() {
        guard !reading.features.isEmpty else { return }
        let drive = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Mobile Documents/com~apple~CloudDocs")
        phoneProblem = Self.save(Words.forPhone(reading, phone: phone, book: phoneBook), in: drive) ? nil : "Matchbook couldn’t save to iCloud Drive. Check that it’s on in System Settings."
    }

    static func save(_ text: String, in drive: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: drive.path) else { return false }
        let folder = drive.appending(path: "Matchbook")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: folder.appending(path: "Matchbook.txt"), options: .atomic)
            return true
        } catch { return false }
    }

    var phoneNote: String {
        phoneProblem ?? "Puts these numbers in iCloud Drive, in Matchbook/Matchbook.txt. A shortcut on your iPhone can show them."
    }

    #if DEBUG
    /// For pictures and previews.
    func pose(_ reading: Reading, _ page: Page, phone: Phone? = nil, book: PhoneBook? = nil, phones: [Phone] = [], links: [Link] = []) { self.phones = phones; self.links = links; phoneState = .reading; self.phone = phone; phoneState = .idle; phoneBook = book; self.reading = reading; self.page = page }
    #endif
}
