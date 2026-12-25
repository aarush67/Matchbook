//  The first time: the icon, grown to a window. Its matches turn into your real numbers. Matchbook is in the Dock while it's open.

import SwiftUI

enum WelcomeStep: Int, CaseIterable { case hello, mac, phone, bar }

/// Where the twenty matches stand. Fewer are shown by putting some exactly behind each other.
nonisolated struct Stand: Equatable {
    var groups: Int
    /// How many are up. The others are down behind the cover.
    var up: Int
    /// Only the heads show, until there's a number.
    var waits = false
    /// Where the cover starts.
    var edge = Self.cover

    static let all = 20
    static let size = CGSize(width: 540, height: 684)
    static let cover: CGFloat = 344

    func group(_ i: Int) -> Int { min(groups - 1, i * groups / Self.all) }
    func x(_ i: Int) -> CGFloat { Self.size.width / 2 + (CGFloat(group(i)) - CGFloat(groups - 1) / 2) * pitch }
    var pitch: CGFloat { groups <= 4 ? (groups <= 3 ? 138 : 112) : min(56, 460 / CGFloat(groups)) }
    var head: CGFloat { groups <= 4 ? (groups <= 3 ? 104 : 82) : pitch * 0.74 }
    var top: CGFloat { groups <= 4 ? (groups <= 3 ? edge < 300 ? 48 : 84 : 104) : waits ? edge - head * 1.15 : edge < 300 ? 78 : 116 }
    func isUp(_ i: Int) -> Bool { group(i) < up }
}

private struct Egg: Shape {
    nonisolated func path(in r: CGRect) -> Path {
        let a = r.width / 2, x = r.midX, y = r.minY, h = r.height
        var path = Path()
        path.move(to: CGPoint(x: x, y: y))
        path.addCurve(to: CGPoint(x: x + a, y: y + h * 0.44), control1: CGPoint(x: x + a * 0.72, y: y), control2: CGPoint(x: x + a, y: y + h * 0.24))
        path.addCurve(to: CGPoint(x: x, y: y + h), control1: CGPoint(x: x + a, y: y + h * 0.74), control2: CGPoint(x: x + a * 0.62, y: y + h))
        path.addCurve(to: CGPoint(x: x - a, y: y + h * 0.44), control1: CGPoint(x: x - a * 0.62, y: y + h), control2: CGPoint(x: x - a, y: y + h * 0.74))
        path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x - a, y: y + h * 0.24), control2: CGPoint(x: x - a * 0.72, y: y))
        return path
    }
}

struct Matches: View {
    let stand: Stand
    var lifted: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<Stand.all, id: \.self) { i in
                let head = stand.head, isUp = stand.isUp(i)
                ZStack(alignment: .top) {
                    Rectangle().fill(Color(.sRGB, red: 0.96, green: 0.92, blue: 0.85)).frame(width: head * 0.5, height: 700).padding(.top, head * 1.28)
                        .overlay(alignment: .top) {
                            // The head's shadow
                            LinearGradient(colors: [.black.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom).frame(width: head * 0.5, height: head * 0.34).padding(.top, head * 1.3)
                        }
                    Egg().fill(Color(.sRGB, red: 0.90, green: 0.19, blue: 0.14))
                        .overlay { Egg().stroke(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: head > 40 ? 1.2 : 0.6) }
                        .frame(width: head, height: head * 1.38)
                }
                .frame(width: head)
                .offset(x: stand.x(i) - head / 2, y: isUp || reduceMotion ? stand.top - (lifted == stand.group(i) ? 14 : 0) : stand.edge + 40)
                .opacity(isUp || !reduceMotion ? 1 : 0)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.8).delay(Double(isUp ? i : Stand.all - i) * 0.016), value: stand)
                .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: lifted)
            }
        }
        .frame(width: Stand.size.width, height: Stand.size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// Like the icon's: red glass with the matches glowing through it. Calmer under the words, so they stay easy to read.
struct CoverGlass: View {
    let stand: Stand
    var lifted: Int?
    let height: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(.sRGB, red: 0.72, green: 0.13, blue: 0.10), Color(.sRGB, red: 0.42, green: 0.06, blue: 0.05)], startPoint: .top, endPoint: .bottom)
            if !solid {
                Matches(stand: stand, lifted: lifted)
                    .colorMultiply(Color(.sRGB, red: 1, green: 0.42, blue: 0.36))
                    .offset(y: -stand.edge).frame(height: height, alignment: .top)
                    .blur(radius: stand.groups <= 4 ? 15 : 6)
                    .mask { LinearGradient(stops: [.init(color: .white.opacity(0.62), location: 0), .init(color: .white.opacity(0.2), location: 0.3), .init(color: .white.opacity(0.14), location: 1)], startPoint: .top, endPoint: .bottom) }
            }
            LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
            Rectangle().fill(Color(.sRGB, red: 1, green: 0.62, blue: 0.55).opacity(0.8)).frame(height: 1)
        }
        .clipped()
        .shadow(color: .black.opacity(0.5), radius: 12, y: -3)
    }
}

struct WelcomeView: View {
    @ObservedObject var model: Model
    @State var step = WelcomeStep.hello
    let done: () -> Void

    @State private var stand = Stand(groups: 3, up: 0)
    @State private var lifted: Int?
    /// The steps for Wi-Fi are showing instead of the list.
    @State var helps = false
    @State var setup = WiFiSetup()
    @AccessibilityFocusState private var onTitle: Bool
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            Color(.sRGB, red: 0.10, green: 0.10, blue: 0.11)
            Matches(stand: stand, lifted: lifted)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    var new: Int?
                    if case .active(let spot) = phase, spot.y < Stand.cover { new = (0..<stand.groups).first { abs(center($0) - spot.x) < stand.pitch / 2 && $0 < stand.up } }
                    if new != lifted { lifted = new; if new != nil { Haptic.tick() } }
                }
            cover.padding(.top, Stand.cover)
        }
        .frame(width: Stand.size.width, height: Stand.size.height)
        .clipped()
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { settle() } }
        .onChange(of: step) { settle(); onTitle = true }
        .onChange(of: model.shown) { settle() }
        .onChange(of: model.phoneBook) { settle() }
        .onChange(of: model.phone) { settle() }
        .task(id: step) {
            // Phones come and go: a cable may be plugged in while this is open.
            var isFirst = true
            while step == .phone, !Task.isCancelled {
                if phoneLeft == nil || helps {
                    await model.lookForPhones()
                    guard step == .phone, !Task.isCancelled else { return }
                    if isFirst, model.phones.isEmpty, model.phone == nil { helps = true }
                    isFirst = false
                    if helps {
                        setup.take(model.links)
                        if setup.isDone, let phone = setup.phone { // it's on Wi-Fi now, so on to its number
                            Haptic.tick()
                            helps = false
                            if model.phone == phone { model.readPhone() } else { model.phone = phone }
                        }
                    } else if model.phone != nil, model.phoneTrouble != nil { model.readPhone() } // it may be unlocked by now
                }
                try? await Task.sleep(for: .seconds(helps ? 1.5 : 3))
            }
        }
    }

    private func center(_ group: Int) -> CGFloat { Stand.size.width / 2 + (CGFloat(group) - CGFloat(stand.groups - 1) / 2) * stand.pitch }

    /// All of them stand up first, then the used ones go down.
    private func settle() {
        lifted = nil
        switch step {
        case .hello: stand = Stand(groups: 3, up: 3)
        case .bar: stand = Stand(groups: 4, up: 4)
        case .mac: show(model.shown?.left, model.shown?.limit)
        case .phone: show(phoneLeft, model.phoneBook?.limit)
        }
    }

    private func show(_ left: Int?, _ limit: Int?) {
        guard let left, let limit, limit > 0 else { stand = Stand(groups: Stand.all, up: Stand.all, waits: true); return }
        let count = Tiles.count(limit), end = Stand(groups: count, up: Tiles.lit(left, of: limit, count: count)), now = step
        guard stand != end else { return }
        if stand.groups == count, stand.up == count, !stand.waits { stand = end; return }
        stand = Stand(groups: count, up: count)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { if step == now, stand.groups == count { stand = end } }
    }

    private var phoneLeft: Int? { model.phone == nil ? nil : model.phoneBook.flatMap { $0.isOver() ? nil : $0.left } }

    // MARK: The cover

    private var cover: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 28, weight: .semibold)).accessibilityAddTraits(.isHeader).accessibilityFocused($onTitle)
                if !isHelping { Text(detail).font(.system(size: 15)).foregroundStyle(.white.opacity(0.9)).lineSpacing(2).padding(.top, 8) }
                switch step {
                case .phone: if helps { steps.padding(.top, 14) } else { phones.padding(.top, 14); helpButton.padding(.top, 8) }
                case .bar: choices.padding(.top, 16)
                default: EmptyView()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .id(step).transition(.identity)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(WelcomeStep.allCases, id: \.self) { one in Capsule().fill(.white.opacity(one == step ? 1 : 0.35)).frame(width: 5, height: one == step ? 18 : 10) }
                }
                .animation(.easeOut(duration: 0.2), value: step)
                .accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of \(WelcomeStep.allCases.count)")
                Spacer()
                if step != .hello { Button("Back") { if isHelping, !model.phones.isEmpty { helps = false } else { go(-1) } }.buttonStyle(CoverButton()) }
                Button(next) { go(1) }.buttonStyle(CoverButton(main: true)).keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32).padding(.top, 32).padding(.bottom, 26)
        .frame(width: Stand.size.width, height: Stand.size.height - Stand.cover, alignment: .topLeading)
        .background { CoverGlass(stand: stand, lifted: lifted, height: Stand.size.height - Stand.cover) }
    }

    private var isHelping: Bool { step == .phone && helps }

    /// Read by cable, and Wi-Fi is off: it would be gone once it's unplugged.
    private var needsWiFi: Bool { model.links.contains { $0.phone.id == model.phone?.id && $0.isCable && !$0.isWiFiOn } }

    @ViewBuilder private var helpButton: some View {
        if phoneLeft == nil || needsWiFi {
            Button(phoneLeft == nil ? "Don’t see your iPhone?" : "Use it without the cable") { setup = WiFiSetup(); setup.take(model.links); helps = true }
                .buttonStyle(.plain).font(.system(size: 15, weight: .medium)).underline().frame(height: 28).contentShape(Rectangle())
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 14) {
            one(1, "Connect it with a cable, unlock it and tap Trust if it asks.", isDone: setup.phone != nil)
            HStack(spacing: 12) {
                one(2, "In Finder, click your iPhone. Turn on “Show this iPhone when on Wi‑Fi” and click Apply.", isDone: setup.isOn)
                if setup.phone != nil, !setup.isOn { Button("Open Finder") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser) }.buttonStyle(CoverButton()).fixedSize() }
            }
            one(3, "Unplug the cable. Your number shows up here.", isDone: setup.isDone)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.24)))
    }

    private func one(_ number: Int, _ text: String, isDone: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 19, weight: .medium)).foregroundStyle(.white.opacity(isDone ? 1 : 0.7))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace)).animation(.easeOut(duration: 0.25), value: isDone)
                .frame(width: 22)
            Text(text).font(.system(size: 15)).lineSpacing(1).opacity(isDone ? 0.75 : 1).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(number). \(text)").accessibilityValue(isDone ? "Done" : "Not done")
    }

    private func go(_ by: Int) {
        guard let new = WelcomeStep(rawValue: step.rawValue + by) else { if by > 0 { done() }; return }
        Haptic.tick()
        step = new
    }

    private var next: String {
        switch step {
        case .hello: "Continue"
        case .mac: "Continue"
        case .phone: model.phone == nil ? "Not Now" : "Continue"
        case .bar: "Open Matchbook"
        }
    }

    private var title: String {
        switch step {
        case .hello: return "Welcome to Matchbook"
        case .mac:
            if let siri = model.shown { return Words.left(siri.left, of: siri.limit) + " on this Mac" }
            return model.problem != nil ? "Matchbook can’t read the log" : model.isReading ? "Looking for your number" : "No number yet"
        case .phone:
            if helps { return "Connect your iPhone" }
            if let left = phoneLeft { return Words.left(left, of: model.phoneBook?.limit ?? 0) + " on your iPhone" }
            if model.phone == nil { return "Add your iPhone" }
            return model.phoneTrouble == nil && model.phoneBook == nil ? "Reading your iPhone" : "No number yet"
        case .bar: return "It’s in your menu bar"
        }
    }

    private var detail: String {
        switch step {
        case .hello: return "Apple gives you a number of Siri AI requests each day, but doesn’t show how many are left. Matchbook does. Each match is a request."
        case .mac:
            if let siri = model.shown {
                let back = siri.back.map { " They start over at \(Words.time($0))." } ?? ""
                return "This is your real number for Siri AI, from your Mac’s own log. The matches you’ve used are tucked away." + back
            }
            if let problem = model.problem { return problem + "." }
            if model.isReading { return "Reading your Mac’s own log. This takes a few seconds." }
            return model.reading.isDaily == false ? "Apple’s new daily limits aren’t on for this Mac yet. Matchbook will show them when they are." : "Ask Siri something, and your number shows up here."
        case .phone:
            if phoneLeft != nil { return "Your iPhone has its own number. Matchbook reads it by cable or Wi‑Fi, and changes nothing on it." }
            if model.phone != nil {
                if model.phoneBook != nil { return Words.phone(model.phoneBook, model.phoneState) + "." }
                switch model.phoneTrouble {
                case nil: return "Asking it for your number. This can take a few seconds."
                case .locked: return "Unlock your iPhone, and tap Trust if it asks. Matchbook keeps trying."
                default: return "It didn’t answer. Unlock it and keep it near, or connect it with a cable. Matchbook keeps trying."
                }
            }
            return model.phones.isEmpty ? "It has its own number, and Matchbook can read it by cable or Wi‑Fi." : "It has its own number. Pick your iPhone, and Matchbook reads it by cable or Wi‑Fi."
        case .bar: return "Click the little matchbook at the top of your screen. Its matches go down as you use requests."
        }
    }

    @ViewBuilder private var phones: some View {
        let all = model.phones + (model.phone.map { one in model.phones.contains { $0.id == one.id } ? [] : [one] } ?? [])
        if !all.isEmpty {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(all) { one in
                        let isMine = model.phone?.id == one.id
                        Button { if isMine { model.readPhone() } else { model.phone = one }; Haptic.tick() } label: {
                            HStack {
                                Text(one.name).font(.system(size: 15, weight: .medium)).multilineTextAlignment(.leading)
                                Spacer()
                                if isMine, phoneLeft == nil, model.phoneBook == nil { ProgressView().controlSize(.small) } else if isMine { Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)) }
                            }
                            .padding(.horizontal, 16).frame(minHeight: 42)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(isMine ? 0.34 : 0.18)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(isMine ? .isSelected : [])
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize).frame(height: 92)
        } else {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Looking for iPhones").font(.system(size: 15, weight: .medium)) }.frame(height: 92, alignment: .top)
        }
    }

    private var choices: some View {
        VStack(spacing: 0) {
            choice("Number in the menu bar", $model.showsNumber)
            choice("Tell me when I’m running low", $model.warns)
            choice("Open at login", $model.opensAtLogin)
        }
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.24)))
    }

    private func choice(_ name: String, _ isOn: Binding<Bool>) -> some View {
        HStack {
            Text(name).font(.system(size: 15, weight: .medium)).accessibilityHidden(true)
            Spacer()
            Toggle(name, isOn: isOn).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(.white.opacity(0.5))
        }
        .padding(.horizontal, 16).frame(height: 36)
    }
}

struct CoverButton: ButtonStyle {
    var main = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, main: main) }
    private struct Face: View {
        let configuration: Configuration, main: Bool
        @State private var hovering = false
        var body: some View {
            configuration.label.font(.system(size: 15, weight: .semibold))
                .foregroundStyle(main ? Color(.sRGB, red: 0.10, green: 0.10, blue: 0.11) : .white)
                .padding(.horizontal, 20).frame(height: 38)
                .background(Capsule().fill(main ? Color.white.opacity(hovering ? 0.9 : 1) : Color.black.opacity(hovering ? 0.32 : 0.2)))
                .contentShape(Capsule()).opacity(configuration.isPressed ? 0.8 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering).onHover { hovering = $0 }
        }
    }
}

final class WelcomeWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: Model
    /// True when it was gone through, false when it was just closed.
    var ended: (Bool) -> Void = { _ in }
    private var isFinished = false

    init(_ model: Model) { self.model = model }

    static func make(_ view: some View, size: CGSize = Stand.size, title: String = "Welcome to Matchbook") -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1)
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isHidden = true }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        window.contentView = host
        window.setContentSize(size)
        return window
    }

    func show() {
        if window == nil {
            isFinished = false
            let new = Self.make(WelcomeView(model: model) { [weak self] in self?.isFinished = true; self?.window?.close() })
            new.delegate = self
            new.center()
            window = new
        }
        Self.bringForward(window)
    }

    /// In the Dock while one of the windows is open.
    static func bringForward(_ window: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = menu
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static func leaveDock(_ closing: NSWindow?) {
        if !NSApp.windows.contains(where: { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) }) { NSApp.setActivationPolicy(.accessory) }
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        Self.leaveDock(notification.object as? NSWindow)
        ended(isFinished)
    }

    private static let menu: NSMenu = {
        let bar = NSMenu(), item = NSMenuItem(), app = NSMenu()
        app.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: "Quit Matchbook", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = app
        bar.addItem(item)
        return bar
    }()
}
