import XCTest
@testable import OpenDeviceHubViewer

/// A 1512x982 laptop screen minus the menu bar, in AppKit coordinates.
private let visible = CGRect(x: 0, y: 0, width: 1512, height: 957)
private let phone = CGSize(width: 402, height: 906)
private let pad = CGSize(width: 744, height: 1165)

final class WindowPlacementTests: XCTestCase {
    func testAWindowGoesToTheMiddleOfTheRightEdge() {
        let origin = WindowPlacement.origin(for: CGSize(width: 402, height: 700), in: visible, margin: 12)
        XCTAssertEqual(origin, CGPoint(x: 1512 - 12 - 402, y: 128.5))
    }

    func testItRespectsAScreenThatDoesNotStartAtZero() {
        let second = CGRect(x: 1512, y: 100, width: 1920, height: 1055)
        let origin = WindowPlacement.origin(for: phone, in: second, margin: 12)
        XCTAssertEqual(origin.x, 1512 + 1920 - 12 - 402)
        XCTAssertEqual(origin.y + phone.height / 2, second.midY)
    }

    func testAWindowTallerThanTheScreenKeepsItsTopOnScreen() {
        let origin = WindowPlacement.origin(for: pad, in: visible, margin: 12)
        XCTAssertEqual(origin.y + pad.height, visible.maxY)
    }

    func testAWindowWiderThanTheScreenStartsAtTheLeftEdge() {
        let huge = CGSize(width: 2000, height: 900)
        let origin = WindowPlacement.origin(for: huge, in: visible, margin: 12)
        XCTAssertEqual(origin.x, 0)
    }
}

final class WindowFrameCodecTests: XCTestCase {
    func testRoundTripsAFrame() {
        let frame = CGRect(x: 120, y: 44, width: 402, height: 906)
        let decoded = WindowFrameCodec.decode(WindowFrameCodec.encode(frame))
        XCTAssertEqual(decoded, frame)
    }

    func testRoundTripsNegativeOrigins() {
        let frame = CGRect(x: -50.5, y: -12.25, width: 402, height: 906)
        XCTAssertEqual(WindowFrameCodec.decode(WindowFrameCodec.encode(frame)), frame)
    }

    func testRejectsMalformedText() {
        XCTAssertNil(WindowFrameCodec.decode(""))
        XCTAssertNil(WindowFrameCodec.decode("1,2,3"))
        XCTAssertNil(WindowFrameCodec.decode("1,2,3,4,5"))
        XCTAssertNil(WindowFrameCodec.decode("a,b,c,d"))
    }

    func testRejectsAFrameWithNoArea() {
        XCTAssertNil(WindowFrameCodec.decode("0,0,0,900"))
        XCTAssertNil(WindowFrameCodec.decode("0,0,400,0"))
        XCTAssertNil(WindowFrameCodec.decode("0,0,-400,900"))
    }
}

private final class InMemoryFrameStorage: PreferenceStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func text(forKey key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    func setText(_ text: String, forKey key: String) {
        lock.lock(); defer { lock.unlock() }
        values[key] = text
    }

    func removeText(forKey key: String) {
        lock.lock(); defer { lock.unlock() }
        values[key] = nil
    }

    func keys(withPrefix prefix: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        return values.keys.filter { $0.hasPrefix(prefix) }
    }
}

final class WindowFrameStoreTests: XCTestCase {
    private func makeStore() -> WindowFrameStore {
        WindowFrameStore(storage: InMemoryFrameStorage(), prefix: "t.")
    }

    func testItCountsWhatItRemembers() {
        let store = makeStore()
        XCTAssertEqual(store.rememberedCount, 0)
        store.save(CGRect(x: 0, y: 0, width: 400, height: 900), for: "a")
        store.save(CGRect(x: 10, y: 10, width: 400, height: 900), for: "b")
        XCTAssertEqual(store.rememberedCount, 2)
    }

    /// By prefix rather than by asking the adapter which devices exist, because a device deleted
    /// since its window was placed still has a key and would otherwise be left behind for ever.
    func testForgettingEverythingLeavesNothingBehind() {
        let store = makeStore()
        store.save(CGRect(x: 0, y: 0, width: 400, height: 900), for: "a")
        store.save(CGRect(x: 10, y: 10, width: 400, height: 900), for: "deleted-device")
        store.forgetAll()
        XCTAssertEqual(store.rememberedCount, 0)
        XCTAssertNil(store.frame(for: "a"))
        XCTAssertNil(store.frame(for: "deleted-device"))
    }

    func testForgettingEverythingLeavesOtherSettingsAlone() {
        let storage = InMemoryFrameStorage()
        storage.setText("keep me", forKey: "other.thing")
        let store = WindowFrameStore(storage: storage, prefix: "t.")
        store.save(CGRect(x: 0, y: 0, width: 400, height: 900), for: "a")
        store.forgetAll()
        XCTAssertEqual(storage.text(forKey: "other.thing"), "keep me")
    }

    func testRemembersAFramePerDevice() {
        let store = makeStore()
        let a = CGRect(x: 10, y: 20, width: 402, height: 906)
        let b = CGRect(x: 500, y: 20, width: 744, height: 1165)
        store.save(a, for: "UDID-A")
        store.save(b, for: "UDID-B")
        XCTAssertEqual(store.frame(for: "UDID-A"), a)
        XCTAssertEqual(store.frame(for: "UDID-B"), b)
    }

    func testAnUnknownDeviceHasNoFrame() {
        XCTAssertNil(makeStore().frame(for: "UDID-MISSING"))
    }

    func testForgettingOneDeviceLeavesTheOther() {
        let store = makeStore()
        store.save(CGRect(x: 1, y: 2, width: 3, height: 4), for: "A")
        store.save(CGRect(x: 5, y: 6, width: 7, height: 8), for: "B")
        store.forget("A")
        XCTAssertNil(store.frame(for: "A"))
        XCTAssertNotNil(store.frame(for: "B"))
    }

    func testAFrameSurvivesAStoreRecreatedOverTheSameStorage() {
        let storage = InMemoryFrameStorage()
        let frame = CGRect(x: 900, y: -197, width: 335, height: 759)
        WindowFrameStore(storage: storage, prefix: "t.").save(frame, for: "A")
        XCTAssertEqual(WindowFrameStore(storage: storage, prefix: "t.").frame(for: "A"), frame)
    }

    func testCorruptStoredTextIsIgnoredRatherThanCrashing() {
        let storage = InMemoryFrameStorage()
        storage.setText("not a frame", forKey: "t.A")
        XCTAssertNil(WindowFrameStore(storage: storage, prefix: "t.").frame(for: "A"))
    }
}
