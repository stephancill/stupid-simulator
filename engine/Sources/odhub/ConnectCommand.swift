import ArgumentParser
import Foundation
import OpenDeviceHubEngine

struct Connect: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "connect",
        abstract: "Save the token for another machine's simulators, so --host can drive them.",
        discussion: """
            Run `stupidsim-linux serve` on that machine to get a token. It is read from standard \
            input or $\(RemoteCredentials.environmentVariable), never from the command line, checked \
            against the machine and saved where only you can read it. A machine that serves with \
            --no-token needs neither a token nor this command. After that every command takes \
            `--host <address>`; $\(RemoteAddress.environmentVariable) does the same for all of them.
            """
    )

    @Argument(help: "The machine's name or address, such as simbox or simbox:7380.")
    var address: String

    func run() throws {
        let address = try RemoteAddress(address)
        let client = try Self.client(for: address)
        let devices = try RemoteHost(client: client).devices()
        if let token = client.token { try RemoteCredentials().save(token: token, for: address) }

        let running = devices.filter { $0.state == .booted }.map(\.name)
        print("connected to \(address.base): " + (running.isEmpty ? "no simulator is booted" : "\(running.joined(separator: ", ")) booted"))
        print("use it with: stupidsim --host \(self.address) list")
    }

    /// Asks for a token only where the server does.
    private static func client(for address: RemoteAddress) throws -> RemoteClient {
        do {
            let open = RemoteClient(address: address, token: nil)
            try open.connect()
            return open
        } catch RemoteError.noToken {
            let client = RemoteClient(address: address, token: try readToken(for: address))
            try client.connect()
            return client
        }
    }

    private static func readToken(for address: RemoteAddress) throws -> String {
        var text = ProcessInfo.processInfo.environment[RemoteCredentials.environmentVariable] ?? ""
        if text.isEmpty {
            if isatty(STDIN_FILENO) != 0 {
                // Reads from the terminal without showing what is pasted.
                text = getpass("Token for \(address.base): ").map { String(cString: $0) } ?? ""
            } else {
                text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
            }
        }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !token.contains(where: \.isWhitespace) else {
            throw ValidationError("Expected one token on standard input, as `stupidsim-linux serve` prints it.")
        }
        return token
    }
}

struct Disconnect: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "disconnect",
        abstract: "Forget the token saved for another machine. It keeps working for anyone else who has it."
    )

    @Argument(help: "The machine's name or address, as given to connect.")
    var address: String

    func run() throws {
        let address = try RemoteAddress(address)
        guard try RemoteCredentials().forget(address) else {
            throw ValidationError("No token is saved for \(address.base).")
        }
        print("forgot \(address.base)")
    }
}
