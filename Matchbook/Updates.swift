//  New versions. Sparkle checks, downloads and installs them. What you see is Matchbook's own.

import Combine
import Sparkle
import SwiftUI

final class Updates: NSObject, ObservableObject, SPUUserDriver {
    enum State: Equatable { case idle, checking, current(Date), failed(String), found, downloading(Double), preparing }

    @Published private(set) var state = State.idle
    @Published private(set) var version = ""
    @Published private(set) var notes = ""
    @Published private(set) var size: UInt64 = 0

    static let mine = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    private var updater: SPUUpdater?
    private var answer: ((SPUUserUpdateChoice) -> Void)?
    private var stop: (() -> Void)?
    private var got: UInt64 = 0
    #if DEBUG
    private var quiet: AnyCancellable?
    #endif
    private lazy var window = UpdateWindow(self)

    func start() {
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: nil)
        #if DEBUG
        // Matchbook -quietUpdate YES: a whole update without a window, for testing one.
        if UserDefaults.standard.bool(forKey: "quietUpdate") {
            quiet = $state.removeDuplicates().sink { state in
                print("update:", state); fflush(stdout)
                if state == .found { DispatchQueue.main.async { self.install() } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.updater?.checkForUpdatesInBackground() }
        }
        #endif
        do { try updater.start(); self.updater = updater } catch { state = .failed("Updates aren’t working in this copy of Matchbook.") }
    }

    var isAutomatic: Bool {
        get { updater?.automaticallyChecksForUpdates ?? false }
        set { objectWillChange.send(); updater?.automaticallyChecksForUpdates = newValue }
    }

    var isBusy: Bool { switch state { case .found, .downloading, .preparing: true; default: false } }

    /// Checks, or shows the one that was found already.
    func check() { if isBusy { window.show() } else { updater?.checkForUpdates() } }

    func install() {
        guard let answer else { return }
        self.answer = nil
        state = .downloading(0)
        answer(.install)
    }

    func later() { finish(.dismiss) }
    func skip() { finish(.skip) }

    private func finish(_ choice: SPUUserUpdateChoice) {
        let answer = answer, stop = stop
        self.answer = nil; self.stop = nil
        if state != .preparing { state = .idle }
        window.close()
        if let answer { answer(choice) } else { stop?() }
    }

    /// Under "Matchbook 1.0" in the settings.
    var line: String {
        switch state {
        case .idle: "Free and open source"
        case .checking: "Checking for updates…"
        case .current(let date): "Up to date, checked at \(Words.time(date))"
        case .failed(let why): why
        case .found: "Matchbook \(version) is ready"
        case .downloading, .preparing: "Getting Matchbook \(version)"
        }
    }

    // MARK: What Sparkle says

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { state = .checking }

    func showUpdateFound(with item: SUAppcastItem, state found: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        version = item.displayVersionString
        notes = item.itemDescription ?? ""
        size = item.contentLength
        answer = reply
        state = .found
        // One it found by itself waits in the panel, so it's never in the way.
        if found.userInitiated { window.show() }
    }

    func showUpdateReleaseNotes(with data: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? Int
        state = reason == Int(SPUNoUpdateFoundReason.systemIsTooOld.rawValue) ? .failed("There’s a new version, but it needs a newer macOS.") : .current(Date())
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        state = .failed(isBusy ? "Couldn’t update. Try again in a while." : "Couldn’t check for updates. Try again in a while.")
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) { stop = cancellation; got = 0; state = .downloading(0) }
    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) { size = length }
    func showDownloadDidReceiveData(ofLength length: UInt64) {
        got += length
        state = .downloading(size > 0 ? min(1, Double(got) / Double(size)) : 0)
    }
    func showDownloadDidStartExtractingUpdate() { stop = nil; state = .preparing }
    func showExtractionReceivedProgress(_ progress: Double) {}
    /// "Update and Reopen" was the yes for this too.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { state = .preparing; reply(.install) }
    func showInstallingUpdate(withApplicationTerminated isGone: Bool, retryTerminatingApplication retry: @escaping () -> Void) { state = .preparing }
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func showUpdateInFocus() { if isBusy { window.show() } }
    func dismissUpdateInstallation() {
        answer = nil; stop = nil
        if isBusy || state == .checking { state = .idle }
        if case .failed = state {} else { window.close() }
    }

    #if DEBUG
    func pose(_ state: State, _ version: String, notes: String = "", size: UInt64 = 0) { self.version = version; self.notes = notes; self.size = size; self.state = state }
    #endif
}

// MARK: - The window

struct UpdateView: View {
    static let size = CGSize(width: Stand.size.width, height: 590)
    static let edge: CGFloat = 226
    @ObservedObject var updates: Updates
    @State private var stand = Stand(groups: 3, up: 0, edge: edge)

    var body: some View {
        ZStack(alignment: .top) {
            Color(.sRGB, red: 0.10, green: 0.10, blue: 0.11)
            Matches(stand: stand)
            cover.padding(.top, Self.edge)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .clipped().ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { settle() } }
        .onChange(of: updates.state) { settle() }
    }

    /// The matches are the progress bar.
    private func settle() {
        switch updates.state {
        case .downloading(let part): stand = Stand(groups: Stand.all, up: Int(part * Double(Stand.all)), edge: Self.edge)
        case .preparing: stand = Stand(groups: Stand.all, up: Stand.all, edge: Self.edge)
        default: stand = Stand(groups: 3, up: 3, edge: Self.edge)
        }
    }

    private var cover: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 28, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 15)).monospacedDigit().foregroundStyle(.white.opacity(0.9)).padding(.top, 6)
            if updates.state == .found, !lines.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                if line.isPoint { Circle().fill(.white.opacity(0.7)).frame(width: 5, height: 5).offset(y: -3).accessibilityHidden(true) }
                                Text(line.text).font(.system(size: 15, weight: line.isTitle ? .semibold : .regular)).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(16)
                }
                .scrollBounceBehavior(.basedOnSize)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.24)))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 16).padding(.bottom, 18)
            } else { Spacer(minLength: 0) }
            HStack(spacing: 10) {
                switch updates.state {
                case .found:
                    Button("Skip This Version") { updates.skip() }.buttonStyle(.plain).font(.system(size: 15, weight: .medium)).underline()
                    Spacer()
                    Button("Later") { updates.later() }.buttonStyle(CoverButton()).keyboardShortcut(.cancelAction)
                    Button("Update and Reopen") { updates.install() }.buttonStyle(CoverButton(main: true)).keyboardShortcut(.defaultAction)
                case .downloading:
                    Spacer()
                    Button("Cancel") { updates.later() }.buttonStyle(CoverButton()).keyboardShortcut(.cancelAction)
                case .failed:
                    Spacer()
                    Button("Close") { updates.later() }.buttonStyle(CoverButton(main: true)).keyboardShortcut(.defaultAction)
                default: EmptyView()
                }
            }
            .frame(minHeight: 38)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 26)
        .frame(width: Self.size.width, height: Self.size.height - Self.edge, alignment: .topLeading)
        .background { CoverGlass(stand: stand, height: Self.size.height - Self.edge) }
    }

    private var title: String {
        switch updates.state {
        case .downloading: "Getting Matchbook \(updates.version)"
        case .preparing: "Almost done"
        case .failed: "That didn’t work"
        default: "Matchbook \(updates.version) is ready"
        }
    }

    private var detail: String {
        switch updates.state {
        case .downloading(let part):
            guard updates.size > 0 else { return "Downloading…" }
            let all = Int64(updates.size)
            return "\(Int64(Double(all) * part).formatted(.byteCount(style: .file))) of \(all.formatted(.byteCount(style: .file)))"
        case .preparing: return "Matchbook closes and opens again by itself."
        case .failed(let why): return why
        default: return "You have \(Updates.mine)." + (lines.isEmpty ? "" : " Here’s what’s new.")
        }
    }

    private var lines: [NoteLine] { NoteLine.lines(updates.notes) }
}

/// The notes are plain text or simple Markdown: titles, points and paragraphs.
nonisolated struct NoteLine: Equatable {
    var text: AttributedString
    var isPoint = false
    var isTitle = false

    static func lines(_ notes: String) -> [NoteLine] {
        notes.split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let isTitle = line.hasPrefix("#"), isPoint = line.hasPrefix("- ") || line.hasPrefix("* ")
            if isTitle { line = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) } else if isPoint { line = String(line.dropFirst(2)) }
            return NoteLine(text: (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(line), isPoint: isPoint, isTitle: isTitle)
        }
    }
}

final class UpdateWindow: NSObject, NSWindowDelegate {
    private unowned let updates: Updates
    private var window: NSWindow?
    init(_ updates: Updates) { self.updates = updates }

    func show() {
        if window == nil {
            let new = WelcomeWindow.make(UpdateView(updates: updates), size: UpdateView.size, title: "Matchbook Update")
            new.delegate = self
            new.center()
            window = new
        }
        WelcomeWindow.bringForward(window)
    }

    func close() { window?.close() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if updates.state != .preparing { updates.later() }
        return false
    }
    func windowWillClose(_ notification: Notification) { window = nil; WelcomeWindow.leaveDock(notification.object as? NSWindow) }
}
