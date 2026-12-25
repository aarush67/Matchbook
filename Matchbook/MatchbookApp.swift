//
//  MatchbookApp.swift
//  Matchbook
//
//  Created by Aarush Prakash on 12/24/26.
//

import AppKit

@main
enum MatchbookApp {
    private static let delegate = AppDelegate()
    static func main() {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: Model?
    private var bar: MenuBar?
    private var welcome: WelcomeWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        if let folder = UserDefaults.standard.string(forKey: "pictures") { Pictures.take(into: URL(fileURLWithPath: folder)); return }
        if let name = UserDefaults.standard.string(forKey: "phone") { Pictures.phone(name); return }
        if let folder = UserDefaults.standard.string(forKey: "wire") { Pictures.wire(folder); return }
        if UserDefaults.standard.bool(forKey: "check") { Pictures.check(); return }
        #endif
        let model = Model()
        self.model = model
        bar = MenuBar(model)
        model.start()
        model.updates.start()
        let welcome = WelcomeWindow(model)
        self.welcome = welcome
        welcome.ended = { [weak self] isFinished in
            UserDefaults.standard.set(true, forKey: "hasWelcomed")
            // Shows where it lives. A moment later, or the app that comes forward closes it again.
            if isFinished { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.bar?.open() } }
        }
        model.welcome = { [weak self] in self?.bar?.close(); self?.welcome?.show() }
        if !UserDefaults.standard.bool(forKey: "hasWelcomed") { welcome.show() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.host() == "settings" { model?.go(.settings); bar?.open() } else { model?.answerDroppy(url) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model?.stop() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { bar?.open() }
        return flag
    }
}
