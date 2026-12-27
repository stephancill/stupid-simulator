import Foundation

/// Where another machine's simulators are served from: x86Sim's server (`x86sim serve`), by
/// whatever name or address reaches it. Nothing here knows what kind of network that is.
public struct RemoteAddress: Sendable, Hashable {
    /// Names the host for every command, as `--host` does for one.
    public static let environmentVariable = "STUPIDSIM_HOST"
    public static let defaultPort = 7380

    /// Scheme, host and port, with no trailing slash, such as `http://simbox:7380`.
    public let base: String

    /// Takes `simbox`, `simbox:7380`, `[fd7a::1]:7380` or a URL. Without a scheme it is http on
    /// x86Sim's port; an https URL keeps https's own port, for a proxy in front of the server.
    public init(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = trimmed.contains("://")
        guard let parts = URLComponents(string: hasScheme ? trimmed : "http://\(trimmed)"),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else {
            throw RemoteError.badAddress(text)
        }
        let name = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let port = parts.port ?? (hasScheme ? nil : Self.defaultPort)
        base = "\(scheme)://\(name.lowercased())" + (port.map { ":\($0)" } ?? "")
    }

    /// The host `--host` or `$STUPIDSIM_HOST` names, or nil to drive this machine's simulators.
    public static func selected(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> RemoteAddress? {
        guard let text = environment[environmentVariable], !text.isEmpty else { return nil }
        return try RemoteAddress(text)
    }

    /// Takes `--host <address>` out of a command line, from anywhere before `--`, so that every
    /// command accepts it without declaring it. A missing value is an error rather than a command
    /// that quietly drives this machine's simulators.
    public static func extract(from arguments: [String]) throws -> (host: String?, rest: [String]) {
        var rest = arguments
        let end = rest.firstIndex(of: "--") ?? rest.endIndex
        guard let flag = rest[..<end].firstIndex(where: { $0 == "--host" || $0.hasPrefix("--host=") }) else {
            return (nil, arguments)
        }
        let host: String
        if rest[flag] == "--host" {
            guard flag + 1 < end else { throw RemoteError.badAddress("") }
            host = rest[flag + 1]
            rest.removeSubrange(flag...(flag + 1))
        } else {
            host = String(rest[flag].dropFirst("--host=".count))
            rest.remove(at: flag)
        }
        _ = try RemoteAddress(host)
        return (host, rest)
    }
}

public enum RemoteError: LocalizedError, Equatable {
    case badAddress(String)
    case noToken(host: String)
    case refused(host: String)
    case unreachable(host: String, reason: String)
    case unexpected(host: String, reason: String)
    case tool(name: String, message: String)
    case unsupported(what: String)
    case deviceNotFound(argument: String, known: [String])

    public var errorDescription: String? {
        switch self {
        case .badAddress(let text):
            return "\"\(text)\" is not an address for --host. Give a name or address, such as simbox or simbox:7380."
        case .noToken(let host):
            return "\(host) asks for a token, and none is saved for it. Run `stupidsim connect \(host)` with the token `stupidsim-linux serve` prints there."
        case .refused(let host):
            return "\(host) refused the token: it expired, was revoked, or is not an agent token. Get a new one there with `stupidsim-linux serve`, then run `stupidsim connect \(host)`."
        case .unreachable(let host, let reason):
            return "Could not reach \(host): \(reason)"
        case .unexpected(let host, let reason):
            return "\(host) did not answer as x86Sim's server does: \(reason)"
        case .tool(let name, let message):
            return "\(name) failed on the remote machine: \(message)"
        case .unsupported(let what):
            return "\(what) is not available on a remote simulator."
        case .deviceNotFound(let argument, let known):
            let list = known.isEmpty ? "there are none" : known.joined(separator: ", ")
            return "No simulator on the remote machine is called or has the UDID \(argument). Simulators: \(list)."
        }
    }
}
