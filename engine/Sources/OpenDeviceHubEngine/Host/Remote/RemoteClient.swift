import Foundation

/// Calls the tools x86Sim's server offers to agents (MCP over Streamable HTTP at `/mcp`), which is
/// the one way in that installs apps, drives devices and can be limited to doing only that.
///
/// Through curl, which macOS and every distribution x86Sim runs on have: FoundationNetworking would
/// add libcurl and libxml2 to the statically linked Linux build.
public struct RemoteClient: Sendable {
    public let address: RemoteAddress
    /// Nil for a server that asks for none (`stupidsim-linux serve --no-token`).
    public let token: String?
    let credentials: RemoteCredentials

    static let protocolVersion = "2025-06-18"

    public init(address: RemoteAddress, token: String?, credentials: RemoteCredentials = RemoteCredentials()) {
        self.address = address
        self.token = token
        self.credentials = credentials
    }

    /// One tool's answer: its text, and the same as JSON where the tool gives it.
    struct Answer {
        let text: String
        let json: [String: Any]
    }

    /// Runs a tool and returns its answer, failing with the tool's own message when it reports one.
    @discardableResult
    func call(_ tool: String, _ arguments: [String: Any] = [:], timeout: Int = 90) throws -> Answer {
        let result = try request("tools/call", ["name": tool, "arguments": arguments], timeout: timeout)
        let content = result["content"] as? [[String: Any]] ?? []
        let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard result["isError"] as? Bool != true else { throw RemoteError.tool(name: tool, message: text) }
        return Answer(text: text, json: result["structuredContent"] as? [String: Any] ?? [:])
    }

    /// Opens a new session, which is what proves the address and token work.
    public func connect() throws {
        _ = try openSession()
    }

    private func request(_ method: String, _ parameters: [String: Any], timeout: Int) throws -> [String: Any] {
        if let session = credentials.session(for: address) {
            let response = try post(method, parameters, session: session, timeout: timeout)
            // The server ends a session after five idle minutes and says 404 without running the
            // call, so asking again in a new one cannot do anything twice.
            if response.status != 404 { return try result(of: response) }
        }
        return try result(of: post(method, parameters, session: openSession(), timeout: timeout))
    }

    private func openSession() throws -> String {
        let response = try post("initialize", [
            "protocolVersion": Self.protocolVersion,
            "capabilities": [String: Any](),
            "clientInfo": ["name": Brand.commandName, "version": Brand.version],
        ], session: nil, timeout: 30)
        _ = try result(of: response)
        guard let session = response.header("mcp-session-id") else {
            throw RemoteError.unexpected(host: address.base, reason: "it opened no session")
        }
        _ = try post("notifications/initialized", nil, session: session, timeout: 30)
        credentials.save(session: session, for: address)
        return session
    }

    private func result(of response: HTTPResponse) throws -> [String: Any] {
        switch response.status {
        case 200: break
        case 401, 403: throw token == nil ? RemoteError.noToken(host: address.base) : RemoteError.refused(host: address.base)
        default:
            let body = response.body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
            throw RemoteError.unexpected(host: address.base, reason: "HTTP \(response.status) \(body)")
        }
        guard let message = Self.reply(to: response.request, in: response.body) else {
            throw RemoteError.unexpected(host: address.base, reason: "the answer was not JSON-RPC")
        }
        if let error = message["error"] as? [String: Any] {
            throw RemoteError.unexpected(host: address.base, reason: error["message"] as? String ?? "\(error)")
        }
        return message["result"] as? [String: Any] ?? [:]
    }

    /// The JSON-RPC reply in a body that is either JSON or server-sent events, where notifications
    /// about progress can come first.
    static func reply(to request: Int, in body: String) -> [String: Any]? {
        let candidates = [body[...]] + body.split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("data:") }.map { $0.dropFirst("data:".count) }
        for candidate in candidates {
            if let message = try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any],
               message["id"] as? Int == request, message["result"] != nil || message["error"] != nil {
                return message
            }
        }
        return nil
    }

    private func post(_ method: String, _ parameters: [String: Any]?, session: String?, timeout: Int) throws -> HTTPResponse {
        var message: [String: Any] = ["jsonrpc": "2.0", "method": method]
        // Commands running at the same time share a session, and the server tells their requests
        // apart by this alone: with the same number, one got the other's answer and the rest none.
        let request = Int.random(in: 1...Int(Int32.max))
        if let parameters {
            message["params"] = parameters
            message["id"] = request
        }
        let body = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
        var options = [
            ("url", address.base + "/mcp"), ("request", "POST"), ("data-binary", body),
            ("header", "Content-Type: application/json"),
            ("header", "Accept: application/json, text/event-stream"),
            ("header", "Expect:"),
            ("max-time", String(timeout)),
        ]
        if let token { options.append(("header", "Authorization: Bearer \(token)")) }
        if let session { options.append(("header", "Mcp-Session-Id: \(session)")) }
        return HTTPResponse(try curl(options, arguments: ["--include"]), request: request)
    }

    /// Sends a file and returns the path it has on the server. The server answers with a one-time
    /// link under the name it was reached by; only the link's path is used, against the address this
    /// client was given, so a proxy's rewriting cannot send the file elsewhere.
    func upload(_ file: URL, name: String) throws -> String {
        let answer = try call("file_upload_url", ["name": name])
        guard let link = (answer.json["url"] as? String).flatMap(URLComponents.init(string:)),
              let path = answer.json["path"] as? String else {
            throw RemoteError.unexpected(host: address.base, reason: "it gave no upload link")
        }
        _ = try curl(
            [("url", address.base + link.percentEncodedPath), ("header", "Expect:")],
            arguments: ["--fail", "--upload-file", file.path]
        )
        return path
    }

    /// Downloads the one file a tool's answer links to.
    func download(_ answer: Answer) throws -> Data {
        guard let files = answer.json["downloads"] as? [[String: Any]], files.count == 1,
              let link = (files[0]["url"] as? String).flatMap(URLComponents.init(string:)) else {
            throw RemoteError.unexpected(host: address.base, reason: "it gave no download link")
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "stupidsim-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try curl(
            [("url", address.base + link.percentEncodedPath), ("max-time", "60")],
            arguments: ["--fail", "--output", file.path]
        )
        return try Data(contentsOf: file)
    }

    /// Everything private (the token, one-time links, typed text) goes to curl on standard input,
    /// since other users of this machine can read its arguments.
    private func curl(_ options: [(String, String)], arguments: [String]) throws -> String {
        let result = try ProcessRunner.run(
            "/usr/bin/env",
            ["curl", "-q", "--silent", "--show-error", "--connect-timeout", "10"] + arguments + ["--config", "-"],
            standardInput: Self.configuration(options)
        )
        guard result.status == 0 else {
            let reason = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            throw RemoteError.unreachable(host: address.base, reason: reason.isEmpty ? "curl exited \(result.status)" : reason)
        }
        return result.standardOutput
    }

    /// curl's config file format: one option a line, its value quoted.
    static func configuration(_ options: [(String, String)]) -> String {
        options.map { name, value in
            let quoted = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\t", with: "\\t")
            return "\(name) = \"\(quoted)\"\n"
        }.joined()
    }
}

/// What `curl --include` prints: each response's head, the last being the one that counts (a proxy's
/// CONNECT and any 100 Continue come before it), then the body.
struct HTTPResponse {
    /// The JSON-RPC id of the request this answers.
    let request: Int
    let status: Int
    let headers: [String: String]
    let body: String

    init(_ text: String, request: Int) {
        self.request = request
        var rest = text.replacingOccurrences(of: "\r\n", with: "\n")[...]
        var status = 0
        var headers: [String: String] = [:]
        while rest.hasPrefix("HTTP/"), let end = rest.range(of: "\n\n") {
            let lines = rest[..<end.lowerBound].split(separator: "\n")
            status = lines.first.map { $0.split(separator: " ") }.flatMap { $0.count > 1 ? Int($0[1]) : nil } ?? 0
            headers = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            rest = rest[end.upperBound...]
        }
        self.status = status
        self.headers = headers
        body = String(rest)
    }

    func header(_ name: String) -> String? { headers[name] }
}
