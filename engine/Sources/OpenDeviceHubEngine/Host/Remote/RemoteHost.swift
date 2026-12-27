import CoreGraphics
import Foundation

/// Simulators on another machine, through x86Sim's server there. Verified against x86Sim 0.19.1.
public struct RemoteHost: SimulatorHost {
    public let client: RemoteClient

    public init(client: RemoteClient) {
        self.client = client
    }

    public init(address: RemoteAddress) throws {
        client = RemoteClient(address: address, token: try RemoteCredentials().token(for: address))
    }

    // MARK: Devices

    /// The server lists its devices by name; the UDID, which is what stupidsim prints and takes, is
    /// asked of each.
    private func udid(ofPhone name: String) throws -> String {
        let answer = try client.call("sim_getenv", ["phone": name, "name": "SIMULATOR_UDID"])
        guard let udid = answer.json["value"] as? String, !udid.isEmpty else {
            throw RemoteError.unexpected(host: client.address.base, reason: "\(name) has no UDID")
        }
        return udid
    }

    /// The server's name for the device a command named, by UDID or by that name.
    func phone(_ argument: String) throws -> String {
        let names = (try client.call("sim_devices").json["devices"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }
        if names.contains(argument) { return argument }
        var known: [String] = []
        for name in names {
            let udid = try udid(ofPhone: name)
            if udid.caseInsensitiveCompare(argument) == .orderedSame { return name }
            known.append("\(name) (\(udid))")
        }
        throw RemoteError.deviceNotFound(argument: argument, known: known)
    }

    public func devices() throws -> [DeviceInfo] {
        let phones = try client.call("phones_list").json["phones"] as? [[String: Any]] ?? []
        return try phones.compactMap { phone in
            guard let name = phone["name"] as? String else { return nil }
            return Self.info(phone, name: name, udid: try udid(ofPhone: name))
        }
    }

    static func info(_ phone: [String: Any], name: String, udid: String) -> DeviceInfo {
        let os = phone["os"] as? String ?? ""
        let model = phone["model"] as? String ?? ""
        // `unresponsive` is a device that runs but does not answer: booted, and commands on it say why.
        let state: DeviceState = switch phone["state"] as? String {
        case "running", "unresponsive": .booted
        case "starting": .booting
        case "stopping": .shuttingDown
        default: .shutdown
        }
        return DeviceInfo(
            udid: udid,
            name: name,
            deviceTypeIdentifier: "com.apple.CoreSimulator.SimDeviceType.\(model.replacingOccurrences(of: " ", with: "-"))",
            runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime."
                + os.replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: ".", with: "-"),
            runtimeName: os,
            state: state,
            isAvailable: phone["installed"] as? Bool ?? true
        )
    }

    // MARK: Input

    public func openInput(_ udid: String) throws -> any InputSession {
        let phone = try phone(udid)
        return RemoteInputSession(client: client, phone: phone) {
            try RemoteInputSession.Screen(size: self.snapshot(phone).screen, orientation: self.orientation(phone: phone))
        }
    }

    public func setOrientation(_ orientation: DeviceOrientation, udid: String) throws {
        let phone = try phone(udid)
        try client.call("sim_orientation", ["phone": phone, "set": X86SimHost.simhidName(orientation)])
        let reached = try self.orientation(phone: phone)
        guard reached == orientation else {
            throw RemoteError.tool(name: "sim_orientation", message: "the device stayed in \(reached.rawValue)")
        }
    }

    public func orientation(_ udid: String) async throws -> DeviceOrientation {
        try orientation(phone: phone(udid))
    }

    private func orientation(phone: String) throws -> DeviceOrientation {
        let name = try client.call("sim_orientation", ["phone": phone]).json["orientation"] as? String ?? ""
        // simhid's names, read as on the machine itself: "unknown" is a device not turned since it booted.
        guard let orientation = X86SimHost.orientation(named: name) else {
            throw RemoteError.unexpected(host: client.address.base, reason: "it reported the orientation as \"\(name)\"")
        }
        return orientation
    }

    // MARK: Accessibility

    struct Snapshot {
        let screen: CGSize
        let front: [String]
        let elements: [[String: Any]]
    }

    private func snapshot(_ phone: String) throws -> Snapshot {
        let json = try client.call("snapshot", ["phone": phone, "json": true, "all": true]).json
        guard let screen = json["screen"] as? [Double], screen.count == 2, screen[0] > 0, screen[1] > 0 else {
            throw RemoteError.unexpected(host: client.address.base, reason: "the snapshot has no screen size")
        }
        return Snapshot(
            screen: CGSize(width: screen[0], height: screen[1]),
            front: json["front"] as? [String] ?? [],
            elements: json["elements"] as? [[String: Any]] ?? []
        )
    }

    public func accessibilityTree(_ udid: String, springboard: Bool) throws -> AccessibilityElement {
        Self.tree(try snapshot(phone(udid)), springboard: springboard)
    }

    static let springBoard = "com.apple.springboard"

    /// The server's flat list as a tree of one level, holding what the same command shows on the
    /// machine itself: the app in front, or SpringBoard, without the status bar.
    static func tree(_ snapshot: Snapshot, springboard: Bool) -> AccessibilityElement {
        let app = springboard ? springBoard : snapshot.front.first
        let children = snapshot.elements.filter { element in
            guard element["layer"] as? String != "status" else { return false }
            let owner = element["app"] as? String
            return springboard ? owner == springBoard : owner != springBoard || app == springBoard
        }.compactMap(element)
        return AccessibilityElement(
            role: "AXApplication", roleDescription: "application", label: app, title: nil, identifier: nil, value: nil,
            frame: CGRect(origin: .zero, size: snapshot.screen), children: children
        )
    }

    static func element(_ record: [String: Any]) -> AccessibilityElement? {
        guard let frame = record["frame"] as? [Double], frame.count == 4 else { return nil }
        let role = record["role"] as? String ?? "element"
        return AccessibilityElement(
            role: "AX" + (roles[role] ?? role.prefix(1).uppercased() + role.dropFirst()),
            roleDescription: role,
            label: record["label"] as? String,
            title: nil,
            identifier: record["id"] as? String,
            value: record["value"] as? String,
            frame: CGRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3]),
            children: []
        )
    }

    /// The server's role names where stupidsim's own differ by more than a capital, so `--role`
    /// takes the same words here and there.
    static let roles = [
        "icon": "Button", "text": "StaticText", "adjustable": "Slider", "field": "TextField",
        "textfield": "TextField", "searchfield": "TextField", "tabbar": "TabBar", "switch": "CheckBox",
    ]

    public func accessibilityElement(_ udid: String, at shown: CGPoint) throws -> AccessibilityHit? {
        throw RemoteError.unsupported(what: "Reading the element at a point")
    }

    public func notificationBanner(_ udid: String) throws -> NotificationBanner? {
        throw RemoteError.unsupported(what: "Reading a notification banner")
    }

    public func performBannerAction(_ action: NotificationBannerAction, udid: String) throws {
        throw RemoteError.unsupported(what: "Acting on a notification banner")
    }

    // MARK: Screen

    public func screenshot(_ udid: String) throws -> Data {
        try client.download(client.call("sim_screenshot", ["phone": phone(udid)]))
    }

    public func screenFrame(_ udid: String) throws -> ScreenFrame {
        try ScreenFrame(png: screenshot(udid))
    }

    // MARK: Apps and data

    public func push(_ payload: String, bundleID: String?, udid: String) throws {
        guard let json = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else {
            throw RemoteError.tool(name: "push", message: "the payload is not a JSON object")
        }
        var arguments: [String: Any] = ["phone": try phone(udid), "payload": json]
        arguments["bundle_id"] = bundleID
        try client.call("sim_push", arguments)
    }

    public func setPasteboard(_ text: String, udid: String) throws {
        try client.call("sim_pasteboard", ["phone": phone(udid), "action": "set", "text": text])
    }

    public func pasteboard(_ udid: String) throws -> String {
        try client.call("sim_pasteboard", ["phone": phone(udid), "action": "get"]).json["text"] as? String ?? ""
    }

    /// Sends the build and has the server install it. A `.app` or `.xcarchive` is a folder, so it
    /// goes as a .tar.gz, which keeps the executable bits and symlinks a bundle needs.
    public func installApp(_ app: URL, udid: String) throws -> String {
        let phone = try phone(udid)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: app.path, isDirectory: &isDirectory) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: app.path])
        }
        var file = app
        var name = app.lastPathComponent
        var archive: URL?
        defer { if let archive { try? FileManager.default.removeItem(at: archive) } }
        if isDirectory.boolValue {
            let packed = FileManager.default.temporaryDirectory.appending(path: "stupidsim-\(UUID().uuidString).tar.gz")
            archive = packed
            // COPYFILE_DISABLE keeps macOS's tar from adding a ._ file beside every file with attributes.
            let result = try ProcessRunner.run("/usr/bin/env", [
                "COPYFILE_DISABLE=1", "tar", "-czf", packed.path,
                "-C", app.deletingLastPathComponent().path, "--", name,
            ])
            guard result.status == 0 else {
                throw RemoteError.tool(name: "install", message: "could not pack \(app.path): \(result.standardError)")
            }
            file = packed
            name += ".tar.gz"
        }
        let path = try client.upload(file, name: name)
        let answer = try client.call("app_install", ["phone": phone, "path": path], timeout: 600)
        return (answer.json["installed"] as? [String: Any])?["bundle_id"] as? String ?? name
    }

    public func launchApp(_ bundleID: String, arguments: [String], udid: String) throws {
        try client.call("app_launch", ["phone": phone(udid), "bundle_id": bundleID, "args": arguments, "after": "none"])
    }
}
