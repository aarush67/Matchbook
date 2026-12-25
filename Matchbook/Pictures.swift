//  Debug only: pictures of every page over a wallpaper, and the app icon.
//  Matchbook -pictures <folder> [-wallpaper <file>] [-AppleInterfaceStyle Dark]

#if DEBUG
import ScreenCaptureKit
import SwiftUI

enum Pictures {
    static let daily = Reading(isDaily: true, features: [
        Feature(kind: .siri, left: 14, limit: 20, back: Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))),
        Feature(kind: .images, left: 10, limit: 10), Feature(kind: .shortcuts, left: 1, limit: 5), Feature(kind: .apps, left: 4, limit: 5)])
    static let old = Reading(isDaily: false)
    static var empty: Reading { var one = daily; one.features = [one.features[0]]; one.features[0].left = 0; return one }

    static func take(into folder: URL) {
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let phone = Phone(id: "x", name: "Ada’s iPhone"), ends = Int(Date().timeIntervalSince1970 + 9000) * 1000
            func book(_ left: Int) -> PhoneBook? { PhoneBook(["meteredQuota.usages.count=1, windowEnd=\(ends)", "metered quota, scope=100, limit=20.000000, remaining=\(left).000000"]) }
            var named = daily; named.features = Array(daily.features.prefix(1)); let siri = named
            if !UserDefaults.standard.bool(forKey: "welcome") { for (name, reading, page, phone, book) in [("both", siri, Model.Page.book, phone, book(13)), ("low", siri, .book, phone, book(3)), ("over", daily, .book, phone, book(21)), ("alone", siri, .book, nil, nil), ("empty", empty, .book, phone, book(0)),
                                                       ("names", daily, .book, phone, book(13)), ("old", old, .book, phone, PhoneBook(["metered quota is disabled"])), ("waiting", Reading(), .book, phone, nil), ("settings", siri, .settings, phone, nil)] as [(String, Reading, Model.Page, Phone?, PhoneBook?)] {
                await shoot(reading, page, to: folder.appending(path: "\(dark ? "dark" : "light")-\(name).png"), phone, book)
            } }
            await welcome(siri, phone, book(13), to: folder)
            await updates(to: folder)
            if UserDefaults.standard.bool(forKey: "welcome") { NSApp.terminate(nil); return }
            await film(siri, book(13), then: book(12), phone, to: folder, dark ? "dark" : "light")
            barIcons(folder)
            NSApp.terminate(nil)
        }
    }

    /// A request is used while you're looking: a picture every tenth of a second.
    private static func film(_ reading: Reading, _ before: PhoneBook?, then after: PhoneBook?, _ phone: Phone, to folder: URL, _ look: String) async {
        let model = Model(store: UserDefaults(suiteName: "pictures")!), stage = PanelStage()
        model.pose(reading, .book, phone: phone, book: before)
        guard let screen = NSScreen.main else { return }
        let panel = Panel(PanelView(model: model, stage: stage))
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.midY - 380))
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2); panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(0.5))
        guard let content = try? await SCShareableContent.currentProcess, let window = content.windows.first(where: { $0.windowID == CGWindowID(panel.windowNumber) }) else { return }
        let config = SCStreamConfiguration(); config.width = Int(panel.frame.width); config.height = Int(panel.frame.height)
        func frames(_ name: String, _ count: Int) async {
            let start = Date()
            for i in 0..<count {
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: String(format: "film-%@-%@-%02d-%04d.png", look, name, i, ms)))
                }
                try? await Task.sleep(for: .seconds(0.05))
            }
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { stage.isOpen = true }
        stage.isRisen = true
        await frames("open", 8)
        try? await Task.sleep(for: .seconds(0.4))
        model.pose(reading, .book, phone: phone, book: after)
        await frames("use", 14)
        panel.close()
    }

    /// Every step of the welcome window, and the first step turning into the second.
    private static func welcome(_ reading: Reading, _ phone: Phone, _ book: PhoneBook?, to folder: URL) async {
        for (name, step, reading, one, book) in [("1", .hello, reading, nil, nil), ("2", .mac, reading, nil, nil), ("2-old", .mac, old, nil, nil), ("3", .phone, reading, nil, nil), ("3-read", .phone, reading, phone, book), ("3-reading", .phone, reading, phone, nil), ("3-help", .phone, reading, nil, nil), ("3-cable", .phone, reading, nil, nil), ("4", .bar, reading, phone, book)] as [(String, WelcomeStep, Reading, Phone?, PhoneBook?)] {
            let model = Model(store: UserDefaults(suiteName: "pictures")!)
            model.pose(reading, .book, phone: one, book: book, phones: [phone])
            var setup = WiFiSetup()
            if name == "3-cable" { setup.take([Link(phone: phone, isCable: true, isWiFiOn: false)]) }
            let window = WelcomeWindow.make(WelcomeView(model: model, step: step, done: {}, helps: name == "3-help" || name == "3-cable", setup: setup))
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2); window.ignoresMouseEvents = true
            window.center(); window.orderFrontRegardless()
            for wait in step == .mac && name == "2" ? [0.35, 0.3, 0.5, 0.5, 1.2] : [2.4] {
                try? await Task.sleep(for: .seconds(wait))
                guard let content = try? await SCShareableContent.currentProcess, let shown = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { continue }
                let config = SCStreamConfiguration(); config.width = Int(window.frame.width * 2); config.height = Int(window.frame.height * 2); config.showsCursor = false
                if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: shown), configuration: config) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "welcome-\(name)\(wait == 1.2 || wait == 2.4 ? "" : "-at-\(wait)").png"))
                }
            }
            window.close()
        }
    }

    /// The update window: found, halfway and nearly done.
    private static func updates(to folder: URL) async {
        for (name, state) in [("found", .found), ("half", .downloading(0.55)), ("end", .preparing)] as [(String, Updates.State)] {
            let updates = Updates()
            updates.pose(state, "1.1", notes: "- Works with the limits in macOS 27.4\n- The iPhone’s number comes in faster over Wi‑Fi\n- **Shortcuts** and apps have their own rows again", size: 4_800_000)
            let window = WelcomeWindow.make(UpdateView(updates: updates), size: UpdateView.size)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2); window.ignoresMouseEvents = true
            window.center(); window.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(2))
            if let content = try? await SCShareableContent.currentProcess, let shown = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) {
                let config = SCStreamConfiguration(); config.width = Int(window.frame.width * 2); config.height = Int(window.frame.height * 2); config.showsCursor = false
                if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: shown), configuration: config) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "update-\(name).png"))
                }
            }
            window.close()
        }
    }

    private static func shoot(_ reading: Reading, _ page: Model.Page, to file: URL, _ phone: Phone? = nil, _ book: PhoneBook? = nil) async {
        let model = Model(store: UserDefaults(suiteName: "pictures")!), stage = PanelStage()
        model.pose(reading, page, phone: phone, book: book)
        stage.isOpen = true; stage.isRisen = true
        guard let screen = NSScreen.main else { return }
        let panel = Panel(PanelView(model: model, stage: stage))
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.midY - 380))
        let back = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
        back.isReleasedWhenClosed = false
        if let path = UserDefaults.standard.string(forKey: "wallpaper"), let picture = NSImage(contentsOfFile: path) {
            let view = NSImageView(image: picture); view.imageScaling = .scaleAxesIndependently; back.contentView = view
        }
        // Behind every other window: nobody's work is covered.
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        for one in [back, panel] { one.level = level; one.ignoresMouseEvents = true; one.orderFrontRegardless() }
        back.order(.below, relativeTo: panel.windowNumber)
        try? await Task.sleep(for: .seconds(0.9))
        let ids = [CGWindowID(back.windowNumber), CGWindowID(panel.windowNumber)]
        guard let content = try? await SCShareableContent.currentProcess, let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else { return }
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: panel.frame.minX, y: screen.frame.maxY - panel.frame.maxY, width: panel.frame.width, height: panel.frame.height)
        config.width = Int(panel.frame.width * 2); config.height = Int(panel.frame.height * 2); config.showsCursor = false
        if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: content.windows.filter { ids.contains($0.windowID) }), configuration: config) {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file)
        }
        panel.close(); back.close()
    }

    private static func barIcons(_ folder: URL) {
        let view = HStack(spacing: 16) { ForEach([1, 0.7, 0.4, 0.15, 0], id: \.self) { left in Image(nsImage: BarIcon.image(left: left)).renderingMode(.template) } }.foregroundStyle(.black).padding(10).background(.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 8
        if let image = renderer.cgImage { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "bar.png")) }
    }

    /// Matchbook -phone <part of its name>: reads the iPhone's limits once and prints the lines.
    static func phone(_ name: String) {
        Task {
            let all = await PhoneLink.links().map(\.phone)
            print("phones:", all.count)
            for link in await PhoneLink.links() where link.phone.name.contains(name) { print("cable:", link.isCable, "wifi on:", link.isWiFiOn) }
            if let one = all.first(where: { $0.name.contains(name) }) {
                let start = Date()
                do { let lines = try await PhoneLink.limits(of: one); print(lines.joined(separator: "\n")); print(PhoneBook(lines).map { "\($0)" } ?? "nothing") } catch { print("problem:", error) }
                print("seconds:", Int(Date().timeIntervalSince(start)))
            }
            NSApp.terminate(nil)
        }
    }

    /// Matchbook -wire <folder>: talks to a stand-in phone on this Mac (port 62999), and checks that the real pairing can be read.
    static func wire(_ folder: String) {
        let load = { (name: String) in (try? Data(contentsOf: URL(fileURLWithPath: folder).appending(path: name))) ?? Data() }
        for phone in ["phone.pem", "stranger.pem"] {
            let record: [String: Any] = ["HostID": "H", "SystemBUID": "B", "HostCertificate": load("host.pem"), "HostPrivateKey": load("host.key"), "DeviceCertificate": load(phone)]
            do {
                guard let data = try? PropertyListSerialization.data(fromPropertyList: record, format: .xml, options: 0), let pairing = Pairing(data) else { print("no pairing"); continue }
                var address = Data(count: 16); address[0] = 16; address[1] = UInt8(AF_INET); address[4] = 127; address[7] = 1
                let wire = try Wire(address: address, port: 62999)
                print(phone, "plain:", try wire.tell(["Request": "StartSession"])["SessionID"] ?? "none")
                try wire.encrypt(pairing)
                print(phone, "encrypted:", try wire.tell(["Request": "GetValue", "Big": String(repeating: "x", count: 100_000)])["Value"] ?? "none")
            } catch { print(phone, "refused:", error) }
        }
        if let id = UserDefaults.standard.string(forKey: "id") { print("real pairing readable:", (try? Mux.pairing(id)) != nil) }
        NSApp.terminate(nil)
    }

    /// Matchbook -check YES: reads this Mac's real log, listens for a few seconds and prints what it counted.
    static func check() {
        let model = Model(store: UserDefaults(suiteName: "pictures")!)
        model.start()
        Task {
            for second in 0..<30 {
                try? await Task.sleep(for: .seconds(1))
                if !model.isReading, second > 12 { break }
            }
            print("problem:", model.problem ?? "none", "daily:", model.reading.isDaily.map { "\($0)" } ?? "unknown")
            for one in model.reading.features { print(one.kind.name, one.left, "of", one.limit, Words.back(one)) }
            // The same day with and without names has to give the same Siri number each time Apple reports one.
            var named = Ledger(), hidden = Ledger(), compared = 0, different = 0
            for line in (try? await LogReader.lastDay()) ?? [] {
                named.take(line); hidden.take(line.hidden)
                guard line.message.contains("cachedTokensCount") else { continue }
                let one = named.reading(at: line.date), two = hidden.reading(at: line.date)
                for kind in Kind.allCases where one[kind] != nil && one[kind]!.used > 0 {
                    compared += 1
                    if one[kind]?.left != two[kind]?.left { different += 1; print("  differs at", line.date.formatted(date: .omitted, time: .standard), kind.name, "with names", one[kind]!.left, "without", two[kind].map { "\($0.left)" } ?? "none") }
                }
            }
            print("replay: compared", compared, "different", different)
            model.stop()
            NSApp.terminate(nil)
        }
    }
}
#endif
