import ArgumentParser
import Foundation
import OpenDeviceHubEngine

@main
struct ODHub: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: Brand.commandName,
        abstract: "Inspect, view and drive iOS simulators from the active Xcode.",
        discussion: """
            Commands that act on one simulator take its UDID first. Leave it out to use \
            $\(DeviceArgumentNormalizer.environmentVariable), or else the only booted simulator; \
            `--udid <udid>` works too.

            `--host <address>`, or $\(RemoteAddress.environmentVariable), drives the simulators of \
            another machine; see `\(Brand.commandName) help connect`.
            """,
        version: Brand.version,
        subcommands: [Doctor.self, List.self, View.self, Tap.self, Swipe.self, Pinch.self, Type.self, Key.self, Push.self, NotificationCommand.self, Paste.self, Copy.self, Button.self, Remote.self, Rotate.self, HomeSwipe.self, AppSwitcher.self, UITree.self, Wait.self, Screenshot.self, Install.self, Launch.self, Connect.self, Disconnect.self]
    )

    /// The subcommands whose first positional argument is one simulator.
    static let deviceCommands: Set<String> = Set(
        [Tap.self, Swipe.self, Pinch.self, Type.self, Key.self, Push.self, NotificationCommand.self, Paste.self, Copy.self, Button.self, Remote.self, Rotate.self, HomeSwipe.self, AppSwitcher.self, UITree.self, Wait.self, Screenshot.self, Install.self, Launch.self]
            .map { ($0 as any ParsableCommand.Type).configuration.commandName ?? "" }
    )

    static func main() async {
        let host: String?
        let given: [String]
        do {
            (host, given) = try RemoteAddress.extract(from: Array(CommandLine.arguments.dropFirst()))
        } catch {
            exit(withError: error)
        }
        // Every command, and resolving `booted` while arguments are still being parsed, finds the
        // host in one place.
        if let host { setenv(RemoteAddress.environmentVariable, host, 1) }
        await main(DeviceArgumentNormalizer.normalize(given, deviceCommands: deviceCommands))
    }
}
