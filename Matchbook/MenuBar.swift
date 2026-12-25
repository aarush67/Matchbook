//  The icon in the menu bar and the glass panel that hangs from it.

import Combine
import SwiftUI

final class PanelStage: ObservableObject {
    /// Clear room around the glass for its shadow.
    static let room: CGFloat = 26
    @Published var isOpen = false
    @Published var isRisen = false
}

final class Panel: NSPanel {
    var leave: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { leave() }

    init(_ view: some View) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: PanelView.width + PanelStage.room * 2, height: 760), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        contentView = host
    }
}

final class MenuBar: NSObject {
    private let model: Model
    private let stage = PanelStage()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var panel = Panel(PanelView(model: model, stage: stage))
    private var watching: Set<AnyCancellable> = []
    private var clicks: Any?

    init(_ model: Model) {
        self.model = model
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        panel.leave = { [weak self] in self?.close() }
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.draw() }.store(in: &watching)
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: panel).sink { [weak self] _ in self?.close() }.store(in: &watching)
        draw()
    }

    private func draw() {
        guard let button = item.button else { return }
        let shown = model.shown
        button.image = BarIcon.image(left: shown.map { $0.limit > 0 ? Double($0.left) / Double($0.limit) : 0 })
        button.attributedTitle = NSAttributedString(string: model.showsNumber ? shown.map { " " + $0.left.formatted() } ?? "" : "",
                                                    attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)])
        let words = shown.map { "\($0.kind.name): \(Words.left($0.left, of: $0.limit))" } ?? "Matchbook"
        button.toolTip = words
        button.setAccessibilityLabel(words)
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    @objc private func toggle() { stage.isOpen ? close() : open() }

    func open() {
        guard let button = item.button, let window = button.window, let screen = window.screen ?? NSScreen.main else { return }
        let spot = window.convertToScreen(button.convert(button.bounds, to: nil)), size = panel.frame.size
        let room = PanelStage.room
        let x = min(max(spot.midX - size.width / 2, screen.visibleFrame.minX - room + 8), screen.visibleFrame.maxX - size.width + room - 8)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: (spot.minY - 8 + room - size.height).rounded()))
        button.highlight(true)
        model.opened()
        panel.makeKeyAndOrderFront(nil)
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.8)) { stage.isOpen = true }
        stage.isRisen = true
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }

    func close() {
        guard stage.isOpen else { return }
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        item.button?.highlight(false)
        withAnimation(.easeIn(duration: 0.13)) { stage.isOpen = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, !self.stage.isOpen else { return }
            self.panel.orderOut(nil)
            self.stage.isRisen = false
            self.model.go(.book)
        }
    }
}
