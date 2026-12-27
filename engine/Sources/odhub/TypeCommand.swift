import ArgumentParser
import Foundation
import OpenDeviceHubEngine

struct Type: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "type",
        abstract: "Type text on a booted simulator using its hardware keyboard.",
        discussion: "Characters are typed as on a US keyboard, holding Shift for capitals and symbols."
    )

    @Argument(help: ArgumentHelp(stringLiteral: DeviceArgument.help), transform: DeviceArgument.resolve)
    var udid: String

    @Argument(help: "The text to type.")
    var text: String

    @Option(help: "Milliseconds between key presses.")
    var keyMilliseconds: Int = 25

    @OptionGroup var verification: Verification

    func run() async throws {
        // The first text typed into a field after a boot took over 3 s to appear in a 4-vCPU cloud
        // session, about a character a second while iOS loaded its keyboard code (x86Sim 0.5.0, iOS
        // 27.2): the default wait reported no change for keys that had landed. The wait ends at the
        // first change, so a longer one costs only a failure's time.
        try await verification.check(udid, defaultTimeout: 10) { try await send() }
    }

    private func send() async throws {
        let host = try SimulatorHosts.current()
        let session = try host.openInput(udid)
        defer { session.close() }
        let count = try await Self.type(text, session: session, keyMilliseconds: keyMilliseconds)
        print("typed \(count) keys")
    }

    /// Shared with `notification reply`. Returns how many keys were pressed.
    static func type(_ text: String, session: any InputSession, keyMilliseconds: Int) async throws -> Int {
        guard let keys = KeyboardMap.keys(forTyping: text) else {
            throw ValidationError("That text contains a character with no key on a US keyboard.")
        }
        if let session = session as? any TextInputSession {
            try await session.type(text)
            return keys.count
        }
        for key in keys {
            if key.shifted {
                try await session.key(KeyEvent(phase: .down, usage: KeyboardMap.leftShiftUsage))
            }
            try await session.key(KeyEvent(phase: .down, usage: key.usage))
            try await Task.sleep(for: .milliseconds(keyMilliseconds))
            try await session.key(KeyEvent(phase: .up, usage: key.usage))
            if key.shifted {
                try await session.key(KeyEvent(phase: .up, usage: KeyboardMap.leftShiftUsage))
            }
            try await Task.sleep(for: .milliseconds(keyMilliseconds))
        }
        return keys.count
    }
}
