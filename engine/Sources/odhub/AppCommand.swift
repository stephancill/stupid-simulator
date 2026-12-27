import ArgumentParser
import Foundation
import OpenDeviceHubEngine

struct Install: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "install",
        abstract: "Install an app on a booted simulator.",
        discussion: """
            Takes a simulator build (.app). On Linux and with --host also an .ipa, an .xcarchive, or \
            a .zip or .tar.gz holding one of them; device builds are converted. With --host the app \
            is sent from this machine first.
            """
    )

    @Argument(help: ArgumentHelp(stringLiteral: DeviceArgument.help), transform: DeviceArgument.resolve)
    var udid: String

    @Argument(help: "The app to install.", completion: .file())
    var app: String

    func run() throws {
        let file = URL(fileURLWithPath: app).standardizedFileURL
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw ValidationError("There is no file at \(file.path).")
        }
        print("installed \(try SimulatorHosts.current().installApp(file, udid: udid))")
    }
}

struct Launch: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "launch",
        abstract: "Open an installed app on a booted simulator."
    )

    @Argument(help: ArgumentHelp(stringLiteral: DeviceArgument.help), transform: DeviceArgument.resolve)
    var udid: String

    @Argument(help: "The app's bundle identifier.")
    var bundleID: String

    @Argument(parsing: .postTerminator, help: "Arguments for the app, after `--`.")
    var arguments: [String] = []

    func run() throws {
        try SimulatorHosts.current().launchApp(bundleID, arguments: arguments, udid: udid)
        print("launched \(bundleID)")
    }
}
