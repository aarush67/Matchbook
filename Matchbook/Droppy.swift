//  Answers the Matchbook droplet in Droppy, if you turned that on.
//
//  It asks with   matchbook://left?requestId=<id>&callback=droppy://droplet/matchbook/left[&fresh=1]
//  and the answer is that callback with the numbers added. Any app can open such an address,
//  so the answer only ever goes to Matchbook's own droplet, and only holds the numbers.
//  matchbook://settings opens the settings.

import AppKit

enum Droppy {
    static var isInstalled: Bool { URL(string: "droppy://droplet").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil }

    static func answer(_ url: URL, isOn: Bool, mac: Feature?, isDaily: Bool?, hasPhone: Bool, phone: PhoneBook?, now: Date = Date()) -> URL? {
        guard url.host() == "left", let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let id = asked.first(where: { $0.name == "requestId" })?.value, (1...64).contains(id.count),
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
              var back = asked.first(where: { $0.name == "callback" })?.value.flatMap(callback) else { return nil }
        var items = [URLQueryItem(name: "requestId", value: id)]
        func add(_ name: String, _ value: Int?) { if let value { items.append(URLQueryItem(name: name, value: String(value))) } }
        func add(_ name: String, _ date: Date?) { add(name, date.map { Int($0.timeIntervalSince1970) }) }
        if isOn {
            add("mac", mac?.left); add("macLimit", mac?.limit); add("macEnds", mac?.back)
            add("macDaily", isDaily.map { $0 ? 1 : 0 })
            add("hasPhone", hasPhone ? 1 : 0)
            if hasPhone, let phone {
                add("phoneDaily", phone.isDaily ? 1 : 0)
                if !phone.isOver(at: now), let left = phone.left { add("phone", left); add("phoneLimit", phone.limit); add("phoneEnds", phone.ends); add("phoneRead", phone.date) }
            }
        } else { items.append(URLQueryItem(name: "off", value: "1")) }
        back.queryItems = items
        return back.url
    }

    /// Only droppy://droplet/matchbook/left, in Droppy or Droppy Playground.
    private static func callback(_ text: String) -> URLComponents? {
        guard let parts = URLComponents(string: text), ["droppy", "droppy-playground"].contains(parts.scheme), parts.host == "droplet", parts.path == "/matchbook/left",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil else { return nil }
        return parts
    }

    static func send(_ url: URL) {
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        NSWorkspace.shared.open(url, configuration: quietly)
    }
}
