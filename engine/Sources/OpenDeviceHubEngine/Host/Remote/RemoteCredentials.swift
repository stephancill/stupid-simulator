import Foundation

/// The token for each remote machine, in a file only this user can read. A token drives the
/// simulators of the machine that made it until it expires or is revoked there.
public struct RemoteCredentials: Sendable {
    /// Overrides the saved token, for CI.
    public static let environmentVariable = "STUPIDSIM_TOKEN"

    let directory: URL

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let home = environment["HOME"].map(URL.init(fileURLWithPath:)) ?? FileManager.default.homeDirectoryForCurrentUser
        let config = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appending(path: ".config")
        directory = config.appending(path: "stupidsim")
    }

    init(directory: URL) {
        self.directory = directory
    }

    private var tokens: URL { directory.appending(path: "hosts.json") }
    private var sessions: URL { directory.appending(path: "sessions.json") }

    public func token(
        for address: RemoteAddress,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> String {
        if let token = environment[Self.environmentVariable], !token.isEmpty { return token }
        guard let token = try read(tokens)[address.base] else { throw RemoteError.noToken(host: address.base) }
        return token
    }

    public func save(token: String, for address: RemoteAddress) throws {
        try update(tokens) { $0[address.base] = token }
    }

    /// Whether there was a token to forget.
    public func forget(_ address: RemoteAddress) throws -> Bool {
        let known = try read(tokens)[address.base] != nil
        try update(tokens) { $0[address.base] = nil }
        try update(sessions) { $0[address.base] = nil }
        return known
    }

    /// The server's session, kept between commands: x86Sim allows 16 at a time and
    /// ends one after five idle minutes, so a script opening one for each command would soon be refused.
    /// Losing the file only costs a new session.
    func session(for address: RemoteAddress) -> String? {
        try? read(sessions)[address.base]
    }

    func save(session: String, for address: RemoteAddress) {
        try? update(sessions) { $0[address.base] = session }
    }

    private func read(_ file: URL) throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }

    private func update(_ file: URL, _ change: (inout [String: String]) -> Void) throws {
        var entries = try read(file)
        change(&entries)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Written under another name with its permissions already set, then moved into place, so the
        // token is never readable by anyone else and a reader never sees half a file.
        let temporary = directory.appending(path: ".\(file.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(
            atPath: temporary.path, contents: try encoder.encode(entries), attributes: [.posixPermissions: 0o600]
        ), rename(temporary.path, file.path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path])
        }
    }
}
