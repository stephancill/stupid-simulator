import CoreGraphics
import Foundation

/// Input for a device on another machine. The server takes whole gestures and key presses, not the
/// touch-down, move and touch-up events the commands send, so each contact is gathered until it lifts
/// and then sent as the gesture it was. That also keeps its timing: over a network, events sent one
/// at a time arrive unevenly, and iOS reads a drag's speed from them.
final class RemoteInputSession: InputSession, @unchecked Sendable {
    /// What turns normalized coordinates into the points the server takes.
    struct Screen {
        /// In points, as the guest shows it: wider than tall in landscape.
        let size: CGSize
        let orientation: DeviceOrientation
    }

    enum Gesture: Equatable {
        case tap(at: CGPoint)
        case drag(from: CGPoint, to: CGPoint)
        case home
        case appSwitcher
        case twoFingers(began: [CGPoint], ended: [CGPoint])
    }

    private let client: RemoteClient
    private let phone: String
    private let readScreen: () throws -> Screen
    private let lock = NSLock()
    private var contact: [TouchEvent] = []
    private var began = Date()
    private var modifiers: [UInt32] = []
    private var pressed: [HardwareButton: Date] = [:]

    init(client: RemoteClient, phone: String, readScreen: @escaping () throws -> Screen) {
        self.client = client
        self.phone = phone
        self.readScreen = readScreen
    }

    func touch(_ event: TouchEvent) async throws {
        guard let (events, milliseconds) = gather(event) else { return }
        switch Self.gesture(events) {
        case .tap(let point):
            let shown = try points(point, in: readScreen())
            try send("tap", ["x": Double(shown.x), "y": Double(shown.y), "hold_ms": milliseconds])
        case .drag(let from, let to):
            let screen = try readScreen()
            let start = points(from, in: screen)
            let end = points(to, in: screen)
            try send("swipe", [
                "x1": Double(start.x), "y1": Double(start.y), "x2": Double(end.x), "y2": Double(end.y),
                "ms": max(milliseconds, 1),
            ])
        case .home:
            try send("swipe", ["direction": "home"])
        case .appSwitcher:
            // x86Sim 0.19.1 has no gesture that starts at the edge and rests: its `drag` from there
            // scrolls the app instead.
            throw RemoteError.unsupported(what: "The app switcher gesture")
        case .twoFingers(let began, let ended):
            let screen = try readScreen()
            guard let pinch = Self.pinch(from: began.map { points($0, in: screen) }, to: ended.map { points($0, in: screen) }) else {
                throw RemoteError.unsupported(what: "A two-finger gesture other than a pinch along a horizontal line")
            }
            try send("pinch", [
                "x": Double(pinch.centre.x), "y": Double(pinch.centre.y), "radius": pinch.from, "to_radius": pinch.to, "ms": milliseconds,
            ])
        }
    }

    /// The contact's events and how long it lasted, once it has lifted.
    private func gather(_ event: TouchEvent) -> ([TouchEvent], Int)? {
        lock.withLock {
            switch event.phase {
            case .began:
                contact = [event]
                began = Date()
                return nil
            case .moved:
                contact.append(event)
                return nil
            case .cancelled:
                contact = []
                return nil
            case .ended:
                defer { contact = [] }
                return (contact + [event], Int((Date().timeIntervalSince(began) * 1000).rounded()))
            }
        }
    }

    /// Movement under this fraction of the screen, about 2 points on a phone, is a finger resting.
    static let restingDistance = 0.005

    static func gesture(_ events: [TouchEvent]) -> Gesture {
        let path = events.compactMap(\.points.first)
        guard let first = path.first, let last = path.last, events.allSatisfy({ $0.points.count == 1 }) else {
            return .twoFingers(began: events.first?.points ?? [], ended: events.last?.points ?? [])
        }
        func isResting(_ point: CGPoint, near other: CGPoint) -> Bool {
            abs(point.x - other.x) < restingDistance && abs(point.y - other.y) < restingDistance
        }
        // Only SystemGesture names an edge. Its two strokes differ in whether the contact comes to
        // rest before it lifts (see HomeGesture).
        if events[0].edge != .none {
            let resting = path.reversed().prefix { isResting($0, near: last) }.count
            return resting > 5 ? .appSwitcher : .home
        }
        return path.allSatisfy { isResting($0, near: first) } ? .tap(at: first) : .drag(from: first, to: last)
    }

    /// The server's pinch: two fingers on a horizontal line, each `from` and then `to` points from a
    /// centre that stays put. Nil for contacts that did anything else.
    static func pinch(from began: [CGPoint], to ended: [CGPoint]) -> (centre: CGPoint, from: Double, to: Double)? {
        guard began.count == 2, ended.count == 2 else { return nil }
        func centre(_ pair: [CGPoint]) -> CGPoint {
            CGPoint(x: (pair[0].x + pair[1].x) / 2, y: (pair[0].y + pair[1].y) / 2)
        }
        let start = centre(began), end = centre(ended)
        guard abs(start.x - end.x) < 1, abs(start.y - end.y) < 1,
              (began + ended).allSatisfy({ abs($0.y - start.y) < 1 }) else { return nil }
        func radius(_ pair: [CGPoint]) -> Double { max(Double(abs(pair[0].x - pair[1].x)) / 2, 1) }
        return (start, radius(began), radius(ended))
    }

    private func points(_ native: CGPoint, in screen: Screen) -> CGPoint {
        let shown = CoordinateMapper.shownPoint(fromPortraitNative: native, orientation: screen.orientation)
        return CGPoint(x: shown.x * screen.size.width, y: shown.y * screen.size.height)
    }

    func key(_ event: KeyEvent) async throws {
        let isModifier = Self.modifierNames[event.usage] != nil
        let held: [UInt32]? = lock.withLock {
            if isModifier {
                modifiers.removeAll { $0 == event.usage }
                if event.phase == .down { modifiers.append(event.usage) }
                return nil
            }
            return event.phase == .up ? modifiers : nil
        }
        guard let held else { return }
        guard let name = Self.keyName(event.usage, modifiers: held) else {
            throw RemoteError.unsupported(what: "That key")
        }
        try send("key", ["key": name])
    }

    static let modifierNames: [UInt32: String] = [0xE3: "cmd", 0xE1: "shift", 0xE0: "ctrl", 0xE2: "option"]

    /// The server's names for keys with no character; `page-up` and `page-down` are spelled without
    /// the hyphen there, and it has none for forward delete.
    static let keyNames: [UInt32: String] = [
        0x28: "return", 0x29: "escape", 0x2A: "delete", 0x2B: "tab", 0x2C: "space",
        0x4F: "right", 0x50: "left", 0x51: "down", 0x52: "up",
        0x4A: "home", 0x4D: "end", 0x4B: "pageup", 0x4E: "pagedown",
    ]

    static func keyName(_ usage: UInt32, modifiers: [UInt32]) -> String? {
        guard let key = keyNames[usage]
            ?? KeyboardMap.usageByCharacter.first(where: { $0.value == usage }).map({ String($0.key) }) else { return nil }
        return (modifiers.compactMap { modifierNames[$0] } + [key]).joined(separator: "+")
    }

    func button(_ button: HardwareButton, phase: ButtonPhase) async throws {
        let since: Date? = lock.withLock {
            if phase == .down {
                pressed[button] = Date()
                return nil
            }
            return pressed.removeValue(forKey: button)
        }
        guard let since else { return }
        if button == .softwareKeyboard {
            try send("sim_keyboard", ["keyboard": "software", "action": "toggle"])
            return
        }
        guard let name = Self.buttonNames[button] else { throw RemoteError.unsupported(what: "That button") }
        try client.call("sim_button", [
            "phone": phone, "name": name, "ms": max(Int(Date().timeIntervalSince(since) * 1000), 1),
        ])
    }

    static let buttonNames: [HardwareButton: String] = [
        .home: "home", .lock: "lock", .volumeUp: "volup", .volumeDown: "voldown", .siri: "siri",
        .actionButton: "action", .playPause: "playpause",
    ]

    func close() {}

    private func send(_ tool: String, _ arguments: [String: Any]) throws {
        var arguments = arguments
        arguments["phone"] = phone
        // Without the screen that follows, which the server would wait to settle and send back.
        arguments["after"] = "none"
        try client.call(tool, arguments)
    }
}

/// A session that takes a whole text at once: one request rather than one for each key.
extension RemoteInputSession: TextInputSession {
    func type(_ text: String) async throws {
        try send("type", ["text": text, "keys": true])
    }
}
