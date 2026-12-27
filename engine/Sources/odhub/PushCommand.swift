import ArgumentParser
import Foundation
import OpenDeviceHubEngine

struct Push: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "push",
        abstract: "Send a simulated push notification to an app on a booted simulator.",
        discussion: """
            The payload is a JSON object with an "aps" key, 4096 bytes or less, read from a file, from
            standard input, or built from --title and --body:
            stupidsim push <udid> payload.apns
            stupidsim push <udid> --bundle-id com.example.App --title "Hello" --body "World"
            The app is --bundle-id, or the payload's "Simulator Target Bundle" key when that is
            omitted. Only ordinary app pushes are supported: not VoIP, complication or file provider.
            A push with nothing to show, such as a silent content-available push, is refused.
            When the payload has "mutable-content": 1 and the app has a Notification Service
            Extension, the extension runs first, as on a device, and the banner shows what it made.
            Its title, subtitle, body, thread, category, badge and userInfo are delivered; its
            attachments and a Communication Notification's avatar are reported but cannot be shown.
            The avatar's report says whether one is attached, its size and type; --save-avatar
            copies it to a file to look at.
            --verify waits for a banner showing the alert's title, subtitle and body, or every
            --expect instead, and prints its text. A push the app in front chooses not to present
            fails it. Act on the banner with `stupidsim notification`.
            """
    )

    @Argument(help: ArgumentHelp(stringLiteral: DeviceArgument.help), transform: DeviceArgument.resolve)
    var udid: String

    @Argument(help: "A JSON payload file. Standard input is read when this and --title/--body are omitted.")
    var payload: String?

    @Option(help: "The bundle identifier of the app to notify.")
    var bundleID: String?

    @Option(help: "The alert title, building the payload instead of reading one.")
    var title: String?

    @Option(help: "The alert body, building the payload instead of reading one.")
    var body: String?

    @Flag(help: "Deliver the payload as it is, without running the app's Notification Service Extension.")
    var skipServiceExtension = false

    @Option(help: "Copy the Communication Notification's avatar to this file. Fails, without pushing, when there is none.")
    var saveAvatar: String?

    @Flag(help: "Fail unless a banner with the alert's text appears, and print the banner's text.")
    var verify = false

    @Option(help: "Text the banner must contain with --verify, ignoring case, in place of the alert's own. Repeat for several.")
    var expect: [String] = []

    @Option(help: "Seconds to wait for the banner with --verify.")
    var verifyTimeout: Double = 5

    func validate() throws {
        guard verifyTimeout > 0 else { throw ValidationError("--verify-timeout must be more than zero.") }
        if !expect.isEmpty, !verify {
            throw ValidationError("--expect needs --verify.")
        }
        if saveAvatar != nil, skipServiceExtension {
            throw ValidationError("--save-avatar needs the Notification Service Extension, which --skip-service-extension turns off.")
        }
        let builds = title != nil || body != nil
        if builds, payload != nil {
            throw ValidationError("Pass a payload file or --title/--body, not both.")
        }
        if builds, bundleID == nil {
            throw ValidationError("--title and --body need --bundle-id to say which app to notify.")
        }
    }

    func run() async throws {
        // Refused before anything is sent, rather than once the push is already on screen.
        if verify, try RemoteAddress.selected() != nil {
            throw RemoteError.unsupported(what: "Checking that the banner appeared (--verify)")
        }
        let host = try SimulatorHosts.current()
        var json = try payloadJSON()
        // Read before the extension runs: one that replaces userInfo drops the payload's
        // "Simulator Target Bundle" key, so the app is named to simctl explicitly.
        let app = bundleID ?? Self.targetBundle(inPayload: json)
        let target = app ?? "the payload's target bundle"
        if !skipServiceExtension, let serviced = try serviceExtension(json, target: target) {
            json = serviced
        } else if saveAvatar != nil {
            throw NoAvatar(reason: "the Notification Service Extension did not run: the payload needs \"mutable-content\": 1 and the app a service extension")
        }
        do {
            try host.push(json, bundleID: app, udid: udid)
        } catch EngineError.simctl(_, _, let stderr) where stderr.contains(Self.notAuthorized) {
            throw PushNotAuthorized(target: target)
        }
        print("sent a push to \(target)")
        guard verify else { return }
        // The command's own line comes before the verdict, even when stdout is a pipe.
        fflush(nil)

        let expected = expect.isEmpty ? Self.alertText(inPayload: json) : expect
        do {
            let banner = try await BannerWatch.wait(host: host, udid: udid, matching: expected, timeout: verifyTimeout)
            print("verified: \(banner.label)")
        } catch let error as BannerNotFound {
            FileHandle.standardError.write(Data("\(error.description)\n".utf8))
            if error.showing == nil {
                FileHandle.standardError.write(Data("\(Self.noBannerAdvice)\n".utf8))
            }
            throw ExitCode(Self.unverifiedExitCode)
        }
    }

    /// Runs the app's service extension when a device would, and returns the payload to deliver in
    /// its place, or nil when the extension does not apply.
    private func serviceExtension(_ json: String, target: String) throws -> String? {
        #if os(macOS)
        guard let original = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let aps = original["aps"] as? [String: Any],
              (aps["mutable-content"] as? Int) == 1,
              let app = bundleID ?? Self.targetBundle(inPayload: json),
              let extensionID = try ServiceExtensionHost.extensionIdentifier(appBundleID: app, udid: udid) else {
            return nil
        }
        let serviced = try ServiceExtensionHost.service(
            payload: Data(json.utf8), appBundleID: app, extensionID: extensionID, udid: udid
        )
        print("ran \(extensionID): \(Self.describe(serviced))")
        if !serviced.attachments.isEmpty {
            print("  \(serviced.attachments.count) attachment(s), not shown: " + serviced.attachments.map(\.url).joined(separator: ", "))
        }
        if let communication = serviced.communication {
            print("  " + Self.describe(communication))
            let avatar = try communication.avatar(udid: udid)
            print("  " + Self.describe(avatar: avatar, in: communication))
            if let saveAvatar {
                guard let avatar else { throw NoAvatar(reason: "the extension attached none") }
                let destination = URL(fileURLWithPath: saveAvatar)
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.copyItem(at: avatar.file, to: destination)
                print("  saved the avatar to \(destination.path(percentEncoded: false))")
            }
        } else if saveAvatar != nil {
            throw NoAvatar(reason: "the extension did not make a Communication Notification")
        }
        let payload = serviced.payload(replacing: original)
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
        #else
        // Running an extension takes simctl and the Mac's CoreSimulator; delivering the payload
        // as it is would show something other than a device shows, so say so instead.
        guard let original = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let aps = original["aps"] as? [String: Any],
              (aps["mutable-content"] as? Int) == 1 else { return nil }
        throw ServiceExtensionUnavailable()
        #endif
    }

    #if os(macOS)
    private static func describe(_ content: ServicedContent) -> String {
        [("title", content.title), ("subtitle", content.subtitle), ("body", content.body)]
            .filter { !$0.1.isEmpty }
            .map { "\($0.0) \"\($0.1)\"" }
            .joined(separator: ", ")
    }

    static func describe(_ communication: Communication) -> String {
        guard communication.isGroup else { return "a Communication Notification (a direct message)" }
        return "a Communication Notification in the group conversation" + (communication.displayName.map { " \"\($0)\"" } ?? "")
    }

    /// Worded so "not drawn" is never read as "not attached": the simulator shows the app icon either way.
    static func describe(avatar: Avatar?, in communication: Communication) -> String {
        if let avatar {
            return "avatar attached: \(avatar.width)×\(avatar.height) \(avatar.type) at \(avatar.file.path(percentEncoded: false)); the simulator does not draw it"
        }
        if let name = communication.imageName {
            return "avatar attached: \(communication.isSystemImage ? "the system image" : "the app's image") \"\(name)\"; the simulator does not draw it"
        }
        return "no avatar attached"
    }
    #endif

    static func targetBundle(inPayload json: String) -> String? {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])?["Simulator Target Bundle"] as? String
    }

    /// The same code `--verify` uses on the input commands for "the device did not act on it".
    static let unverifiedExitCode: Int32 = 2

    /// The alert's title, subtitle and body, which the banner shows unless something changed them.
    /// A payload that does not parse yields nothing, and simctl has already said why.
    static func alertText(inPayload json: String) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let aps = object["aps"] as? [String: Any] else { return [] }
        if let alert = aps["alert"] as? String { return [alert] }
        guard let alert = aps["alert"] as? [String: Any] else { return [] }
        return ["title", "subtitle", "body"].compactMap { alert[$0] as? String }.filter { !$0.isEmpty }
    }

    /// What simctl says when the app is not installed. Verified on Xcode 27 (27A266a).
    static let notAuthorized = "Source is not authorized"

    private func payloadJSON() throws -> String {
        if title != nil || body != nil {
            return try Self.alertPayload(title: title, body: body)
        }
        if let payload {
            return try String(contentsOf: URL(fileURLWithPath: payload), encoding: .utf8)
        }
        return String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    }

    static func alertPayload(title: String?, body: String?) throws -> String {
        var alert: [String: String] = [:]
        alert["title"] = title
        alert["body"] = body
        let data = try JSONSerialization.data(
            withJSONObject: ["aps": ["alert": alert]],
            options: [.sortedKeys]
        )
        return String(decoding: data, as: UTF8.self)
    }

    static let noBannerAdvice = """
        Check the app is allowed to send notifications and that, when it is in front, it presents \
        them.
        """
}

struct ServiceExtensionUnavailable: Error, CustomStringConvertible {
    var description: String {
        """
        The payload has "mutable-content": 1, and Notification Service Extensions only run on a Mac's \
        simulators. Pass --skip-service-extension to deliver it as it is.
        """
    }
}

struct NoAvatar: Error, CustomStringConvertible {
    let reason: String

    var description: String { "No avatar to save, so nothing was pushed: \(reason)." }
}

struct PushNotAuthorized: Error, CustomStringConvertible {
    let target: String

    var description: String {
        "The simulator would not take a push for \(target). Is the app installed on this simulator?"
    }
}
