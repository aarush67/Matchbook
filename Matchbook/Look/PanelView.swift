//  What hangs from the menu bar.

import SwiftUI

struct PanelView: View {
    static let width: CGFloat = 400
    @ObservedObject var model: Model
    @ObservedObject var stage: PanelStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 0

    var body: some View {
        Group {
            switch model.page {
            case .settings: SettingsPage(model: model)
            case .book: BookPage(model: model, isRisen: stage.isRisen)
            }
        }
        .foregroundStyle(Color.primary, Color.quiet, Color(nsColor: .tertiaryLabelColor))
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
            if height == 0 || reduceMotion { height = new } else { withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { height = new } }
        }
        .frame(height: height > 0 ? height : nil, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: PanelGlass.radius, style: .continuous))
        .background { PanelGlass() }
        .scaleEffect(stage.isOpen || reduceMotion ? 1 : 0.94, anchor: .top)
        .opacity(stage.isOpen ? 1 : 0)
        .padding(PanelStage.room)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - What's left

extension View {
    func block() -> some View { background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.08))) }
}

private struct BookPage: View {
    @ObservedObject var model: Model
    /// The tiles come up once the panel is open.
    let isRisen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(headline).font(.system(size: 24, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 5) }
                VStack(spacing: 14) {
                    if let phone = model.phone { phoneRow(phone) }
                    if let siri = model.shown { DeviceRow(name: "Mac", left: siri.left, limit: siri.limit, low: siri.isLow, isRisen: isRisen) } else { DeviceRow(name: "Mac", note: macNote) }
                }
                .padding(16).block().padding(.top, 18)
                if model.shown != nil {
                    VStack(spacing: 0) {
                        ForEach(Array(Kind.others(in: model.reading).enumerated()), id: \.element) { i, kind in
                            if i > 0 { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.leading, 16) }
                            LimitRow(name: model.reading.isMixed && kind == .shortcuts ? "Shortcuts and apps" : kind.name, feature: model.reading.isMixed && kind == .shortcuts ? model.reading.both : model.reading[kind], isRisen: isRisen)
                        }
                    }
                    .block().padding(.top, 10)
                }
                UpdateRow(updates: model.updates)
                if model.phone == nil {
                    Button("Show My iPhone Too") { model.go(.settings) }.buttonStyle(FlatButton()).padding(.top, 14)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
            HStack(spacing: 4) {
                Text(Words.ends(model.shown, model.phoneBook)).font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if model.phoneState == .reading { ProgressView().controlSize(.small).frame(width: 30, height: 30).accessibilityLabel("Reading your iPhone") }
                else { IconButton(symbol: "arrow.clockwise", name: "Refresh (⌘R)") { model.refresh() }.keyboardShortcut("r") }
                IconButton(symbol: "gearshape", name: "Settings (⌘,)") { model.go(.settings) }.keyboardShortcut(",")
            }
            .padding(.leading, 20).padding(.trailing, 12).frame(minHeight: 54)
        }
    }

    private var phoneLeft: Int? { model.phone == nil ? nil : model.phoneBook.flatMap { $0.isOver() ? nil : $0.left } }

    private var headline: String {
        if let problem = model.problem { return problem }
        return Words.headline(mac: model.shown?.left, phone: phoneLeft) ?? (model.isReading ? "Looking for your Siri AI limit" : "No Siri AI limit yet")
    }

    private var detail: String? {
        guard model.problem == nil, model.shown == nil, phoneLeft == nil, !model.isReading else { return nil }
        return model.reading.isDaily == false ? "Apple’s new daily limits aren’t on for this Mac yet." : "Ask Siri something, then refresh."
    }

    private var macNote: String { model.isReading ? "Reading its number…" : model.reading.isDaily == false ? "The new limits aren’t on yet" : "No number yet" }

    @ViewBuilder private func phoneRow(_ phone: Phone) -> some View {
        if let left = phoneLeft, let limit = model.phoneBook?.limit {
            DeviceRow(name: "iPhone", left: left, limit: limit, low: Feature(kind: .siri, left: left, limit: limit).isLow, isRisen: isRisen)
        } else { DeviceRow(name: "iPhone", note: Words.phone(model.phoneBook, model.phoneState)) }
    }
}

/// One tile for each request, or a twentieth of a bigger limit.
nonisolated enum Tiles {
    static func lit(_ left: Int, of limit: Int, count: Int) -> Int { limit > 0 ? min(count, max(0, Int((Double(left) / Double(limit) * Double(count)).rounded(.up)))) : 0 }
    static func count(_ limit: Int) -> Int { min(20, max(1, limit)) }
}

private struct DeviceRow: View {
    let name: String
    var left: Int?
    var limit = 0
    var low = false
    var isRisen = true
    var note = ""

    var body: some View {
        HStack(spacing: 14) {
            Text(name).font(.system(size: 15, weight: .medium)).frame(width: 54, alignment: .leading)
            if let left {
                TileStrip(left: left, limit: limit, low: low, isRisen: isRisen).frame(height: 36)
                Count(left: left, low: low, size: 20).frame(minWidth: 26, alignment: .trailing)
            } else { Text(note).font(.system(size: 14)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading) }
        }
        .help(left.map { Words.left($0, of: limit) } ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(left.map { "\(name): \(Words.left($0, of: limit))" } ?? "\(name): \(note)")
    }
}

/// Images, Shortcuts and apps. Quieter than Siri's.
private struct LimitRow: View {
    let name: String, feature: Feature?, isRisen: Bool
    var body: some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let feature {
                TileStrip(left: feature.left, limit: feature.limit, low: feature.isLow, isRisen: isRisen, gap: 2.5, radius: 2.5).frame(width: 92, height: 14)
                Count(left: feature.left, low: feature.isLow, size: 15).frame(minWidth: 26, alignment: .trailing)
            } else { Text("Use it once to see").font(.system(size: 14)).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 16).frame(minHeight: 42)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(feature.map { "\(name): \(Words.left($0.left, of: $0.limit))" } ?? "\(name): use it once to see")
    }
}

private struct Count: View {
    let left: Int, low: Bool, size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Text(left, format: .number).font(.system(size: size, weight: .semibold)).monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(left)))
            .foregroundStyle(low ? Color.low : .primary)
            .animation(reduceMotion ? nil : .smooth(duration: 0.3).delay(0.45), value: left)
    }
}

/// A used one glows red like a struck match, then sinks away.
private struct TileStrip: View {
    let left: Int, limit: Int, low: Bool, isRisen: Bool
    var gap: CGFloat = 3
    var radius: CGFloat = 3.5
    @State private var up = 0
    @State private var struck: Range<Int> = 0..<0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var count: Int { Tiles.count(limit) }
    private var lit: Int { isRisen ? Tiles.lit(left, of: limit, count: count) : 0 }

    var body: some View {
        HStack(spacing: gap) {
            ForEach(0..<count, id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(0.1))
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(low || struck.contains(i) ? Ink.red : Color.primary.opacity(0.84))
                        .scaleEffect(y: i < up || reduceMotion ? 1 : 0.08, anchor: .bottom).opacity(i < up ? 1 : 0)
                        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.78).delay(Double(i) * 0.011), value: up)
                        .animation(.easeOut(duration: 0.14), value: struck)
                }
            }
        }
        .onAppear { up = lit }
        .onChange(of: lit) { old, new in
            guard new < old, isRisen, !reduceMotion else { struck = 0..<0; up = new; return }
            struck = new..<old
            Task {
                try? await Task.sleep(for: .seconds(0.45))
                guard lit == new else { return }
                up = new
                try? await Task.sleep(for: .seconds(0.4))
                if lit == new { struck = 0..<0 }
            }
        }
    }
}

// MARK: - Settings

private struct SettingsPage: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                IconButton(symbol: "chevron.left", name: "Back") { model.go(.book) }
                Text("Settings").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.leading, 12).padding(.trailing, 20).frame(height: 54)
            Group {
                VStack(spacing: 0) {
                    row("My iPhone", "Connect it with a cable the first time. If Wi‑Fi doesn’t work after that, turn on “Show this iPhone when on Wi‑Fi” in Finder.") {
                        Menu(model.phone?.name ?? "Off") {
                            Button("Off") { model.phone = nil }
                            ForEach(model.phones.filter { $0.id != model.phone?.id } + (model.phone.map { [$0] } ?? [])) { one in Button(one.name) { model.phone = one } }
                        }
                        .fixedSize().accessibilityLabel("My iPhone")
                    }
                    line
                    row("Save to iCloud Drive", model.phoneNote) { flip("Save to iCloud Drive", $model.savesForPhone) }
                    if Droppy.isInstalled {
                        line
                        row("Show in Droppy", "Lets the Matchbook droplet put these numbers in your notch.") { flip("Show in Droppy", $model.showsInDroppy) }
                    }
                }
                .block()
                VStack(spacing: 0) {
                    row("Number in the menu bar") { flip("Number in the menu bar", $model.showsNumber) }
                    line
                    row("Tell me when I’m running low") { flip("Tell me when I’m running low", $model.warns) }
                    line
                    row("Open at login") { flip("Open at login", $model.opensAtLogin) }
                }
                .block().padding(.top, 12)
                UpdateSettings(updates: model.updates).block().padding(.top, 12)
                Text("Matchbook only keeps the lines about limits from the log. Thanks to [pdfux](https://gist.github.com/pdfux/824cf9d79ad17f9750116bf2f2a4be64), who worked out where the numbers are.")
                    .font(.system(size: 13)).foregroundStyle(.secondary).tint(.primary).padding(.horizontal, 4).padding(.top, 14)
                HStack(spacing: 8) {
                    Button("Show Welcome Again") { model.welcome() }.buttonStyle(FlatButton())
                    Button("Quit Matchbook") { NSApp.terminate(nil) }.buttonStyle(FlatButton()).keyboardShortcut("q")
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 20)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 20)
        .onAppear { model.findPhones() }
    }

    private var line: some View { SettingsRow<EmptyView>.line }

    private func row(_ title: String, _ detail: String? = nil, @ViewBuilder control: @escaping () -> some View) -> some View { SettingsRow(title: title, detail: detail, control: control) }

    private func flip(_ title: String, _ isOn: Binding<Bool>) -> some View { Toggle(title, isOn: isOn).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Ink.red) }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let control: () -> Control
    static var line: some View { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.leading, 16) }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium))
                if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.horizontal, 16).padding(.vertical, 11).frame(minHeight: 46)
    }
}

private struct UpdateSettings: View {
    @ObservedObject var updates: Updates
    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(title: "Matchbook \(Updates.mine)", detail: updates.line) {
                if updates.state == .checking { ProgressView().controlSize(.small).frame(height: 34) }
                else { Button(updates.isBusy ? "Show Update" : "Check for Updates") { updates.check() }.buttonStyle(FlatButton(main: updates.isBusy)).fixedSize() }
            }
            SettingsRow<EmptyView>.line
            SettingsRow(title: "Check for updates by itself") {
                Toggle("Check for updates by itself", isOn: Binding { updates.isAutomatic } set: { updates.isAutomatic = $0 }).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(Ink.red)
            }
        }
    }
}

/// Only there when a new version was found.
private struct UpdateRow: View {
    @ObservedObject var updates: Updates
    var body: some View {
        if updates.isBusy {
            HStack {
                Text("Matchbook \(updates.version) is ready").font(.system(size: 14, weight: .medium))
                Spacer()
                Button("Update") { updates.check() }.buttonStyle(FlatButton(main: true))
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: 50).block().padding(.top, 10)
        }
    }
}

enum Haptic {
    static func tick() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
}
