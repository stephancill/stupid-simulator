import CoreGraphics
import Foundation
import Testing
@testable import OpenDeviceHubEngine

@Suite struct RemoteAddressTests {
    @Test(arguments: [
        ("simbox", "http://simbox:7380"), ("SimBox:8000", "http://simbox:8000"),
        ("simbox.example.ts.net", "http://simbox.example.ts.net:7380"), ("192.0.2.7", "http://192.0.2.7:7380"),
        ("[fd7a::1]:7380", "http://[fd7a::1]:7380"), ("https://sim.example.com/", "https://sim.example.com"),
    ])
    func addresses(text: String, base: String) throws {
        #expect(try RemoteAddress(text).base == base)
    }

    @Test(arguments: ["", "ftp://simbox", "http://user:secret@simbox", "simbox/path", "two words"])
    func refusesWhatIsNotAnAddress(text: String) {
        #expect(throws: RemoteError.self) { try RemoteAddress(text) }
    }

    @Test func hostIsTakenFromAnywhereBeforeTheTerminator() throws {
        for given in [["--host", "simbox", "tap", "0.5"], ["tap", "--host=simbox", "0.5"], ["tap", "0.5", "--host", "simbox"]] {
            let (host, rest) = try RemoteAddress.extract(from: given)
            #expect(host == "simbox")
            #expect(rest == ["tap", "0.5"])
        }
        let literal = ["type", "--", "--host"]
        #expect(try RemoteAddress.extract(from: literal).host == nil)
        #expect(try RemoteAddress.extract(from: literal).rest == literal)
    }

    /// Otherwise the command would drive this machine's simulator instead.
    @Test(arguments: [["list", "--host"], ["list", "--host="], ["--host", "--", "x"]])
    func aHostWithoutAValueIsAnError(given: [String]) {
        #expect(throws: RemoteError.self) { try RemoteAddress.extract(from: given) }
    }
}

@Suite struct RemoteCredentialsTests {
    @Test func tokensAreReadableByTheirOwnerAlone() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "credentials-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = RemoteCredentials(directory: directory)
        let simbox = try RemoteAddress("simbox"), other = try RemoteAddress("other")
        #expect(throws: RemoteError.noToken(host: simbox.base)) { try credentials.token(for: simbox, environment: [:]) }

        try credentials.save(token: "one", for: simbox)
        try credentials.save(token: "two", for: other)
        credentials.save(session: "s", for: simbox)
        #expect(try credentials.token(for: simbox, environment: [:]) == "one")
        #expect(try credentials.token(for: simbox, environment: ["STUPIDSIM_TOKEN": "ci"]) == "ci")
        for name in ["hosts.json", "sessions.json"] {
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        }

        #expect(try credentials.forget(simbox))
        #expect(try !credentials.forget(simbox))
        #expect(credentials.session(for: simbox) == nil)
        #expect(try credentials.token(for: other, environment: [:]) == "two")
    }
}

@Suite struct RemoteClientTests {
    /// A proxy's CONNECT answer comes first in curl's output, and progress before the reply.
    @Test func readsTheLastResponseAndTheReplyToItsRequest() {
        let text = "HTTP/1.1 200 Connection established\r\n\r\nHTTP/1.1 200 OK\r\nMcp-Session-Id: abc\r\n\r\n"
            + ": keepalive\n\nid: 1\ndata: {\"method\":\"notifications/progress\"}\n\n"
            + "data: {\"id\":6,\"result\":{\"a\":0}}\n\ndata: {\"id\":7,\"result\":{\"a\":1}}\n\n"
        let response = HTTPResponse(text, request: 7)
        #expect(response.status == 200)
        #expect(response.header("mcp-session-id") == "abc")
        let reply = RemoteClient.reply(to: response.request, in: response.body)
        #expect((reply?["result"] as? [String: Int]) == ["a": 1])
        #expect(RemoteClient.reply(to: 8, in: response.body) == nil)
        #expect(RemoteClient.reply(to: 2, in: #"{"id":2,"error":{"message":"no"}}"#) != nil)
    }

    /// A value must not be able to add an option of its own to curl's configuration.
    @Test func curlOptionsAreQuoted() {
        #expect(RemoteClient.configuration([("data-binary", "a\"b\\c\nurl = \"x")]) == #"data-binary = "a\"b\\c\nurl = \"x""# + "\n")
    }
}

@Suite struct RemoteInputTests {
    private func events(_ points: [CGPoint], edge: TouchEvent.Edge = .none) -> [TouchEvent] {
        points.enumerated().map { index, point in
            TouchEvent(phase: index == 0 ? .began : index == points.count - 1 ? .ended : .moved, points: [point], edge: edge)
        }
    }

    @Test func contactsBecomeWholeGestures() {
        let a = CGPoint(x: 0.5, y: 0.8), b = CGPoint(x: 0.5, y: 0.3)
        #expect(RemoteInputSession.gesture(events([a, a])) == .tap(at: a))
        #expect(RemoteInputSession.gesture(events([a, CGPoint(x: 0.5, y: 0.5), b])) == .drag(from: a, to: b))
        // Out and back again is a drag, though it ends where it began.
        #expect(RemoteInputSession.gesture(events([a, b, a])) == .drag(from: a, to: a))
        let home = HomeGesture.swipePath(), switcher = HomeGesture.appSwitcherPath()
        #expect(RemoteInputSession.gesture(events(home, edge: .bottom)) == .home)
        #expect(RemoteInputSession.gesture(events(switcher + HomeGesture.settlePath(around: switcher.last!), edge: .bottom)) == .appSwitcher)
    }

    @Test func onlyAHorizontalPinchHasAnEquivalent() throws {
        func pair(_ half: Double, vertical: Bool = false) -> [CGPoint] {
            vertical ? [CGPoint(x: 200, y: 400 + half), CGPoint(x: 200, y: 400 - half)]
                : [CGPoint(x: 200 + half, y: 400), CGPoint(x: 200 - half, y: 400)]
        }
        let pinch = try #require(RemoteInputSession.pinch(from: pair(40), to: pair(140)))
        #expect(pinch.centre == CGPoint(x: 200, y: 400))
        #expect(pinch.from == 40)
        #expect(pinch.to == 140)
        #expect(RemoteInputSession.pinch(from: pair(40, vertical: true), to: pair(140, vertical: true)) == nil)
    }

    @Test func everyKeyTheCommandLineNamesHasAServerName() {
        #expect(RemoteInputSession.keyName(0x04, modifiers: [0xE3]) == "cmd+a")
        #expect(RemoteInputSession.keyName(0x2B, modifiers: [0xE1]) == "shift+tab")
        for (name, usage) in KeyboardMap.usageByKeyName where name != "forward-delete" {
            #expect(RemoteInputSession.keyName(usage, modifiers: []) != nil, "\(name)")
        }
    }
}

@Suite struct RemoteTreeTests {
    private let snapshot = RemoteHost.Snapshot(screen: CGSize(width: 402, height: 874), front: ["com.example.app"], elements: [
        ["app": "com.apple.springboard", "layer": "status", "role": "text", "label": "7:28", "frame": [56.0, 22.0, 36.0, 20.0]],
        ["app": "com.apple.springboard", "layer": "overlay", "role": "button", "label": "Allow", "frame": [56.0, 400.0, 36.0, 20.0]],
        ["app": "com.example.app", "layer": "app", "role": "searchfield", "label": "Search", "id": "search", "frame": [0.0, 0.0, 402.0, 437.0]],
    ])

    @Test func showsTheAppInFrontWithStupidsimsRoles() {
        let tree = RemoteHost.tree(snapshot, springboard: false)
        #expect(tree.children.map(\.label) == ["Search"])
        #expect(tree.children.first?.displayRole == "TextField")
        #expect(tree.children.first?.normalizedCenter(in: tree.frame) == CGPoint(x: 0.5, y: 0.25))
    }

    @Test func springboardIsWithoutTheStatusBar() {
        #expect(RemoteHost.tree(snapshot, springboard: true).children.map(\.label) == ["Allow"])
    }
}

@Suite struct PNGDecoderTests {
    @Test func readsBackWhatPNGEncoderWrites() throws {
        let rgb: [UInt8] = [255, 0, 0, 0, 255, 0, 0, 0, 255, 1, 2, 3]
        let frame = try PNGDecoder.decode(PNGEncoder.encode(rgb: rgb, width: 2, height: 2))
        #expect(frame.width == 2 && frame.height == 2)
        #expect(frame.pixels == [0x0000FF, 0x00FF00, 0xFF0000, 0x030201])
    }

    /// Made with each of the five row filters, one a row, by another PNG writer.
    @Test func undoesEveryRowFilter() throws {
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAMAAAAFCAIAAAAPE8H1AAAAK0lEQVR4nGNgYGBQjZ7utU2PMV/wKJAFRExAFgQx31Pi8jJbB0QsIFkwAgB7kRAzTmh4cQAAAABJRU5ErkJggg=="))
        let frame = try PNGDecoder.decode(png)
        #expect(frame.width == 3 && frame.height == 5)
        for (index, pixel) in frame.pixels.enumerated() {
            #expect(Int(pixel & 0xFF) == index * 37 % 256)
            #expect(Int(pixel >> 8 & 0xFF) == index * 91 % 256)
            #expect(Int(pixel >> 16) == index * 151 % 256)
        }
    }

    @Test func refusesACutOffFile() throws {
        let png = try PNGEncoder.encode(rgb: [UInt8](repeating: 9, count: 12), width: 2, height: 2)
        #expect(throws: (any Error).self) { try PNGDecoder.decode(png.prefix(50)) }
        #expect(throws: (any Error).self) { try PNGDecoder.decode(Data("no".utf8)) }
    }
}
