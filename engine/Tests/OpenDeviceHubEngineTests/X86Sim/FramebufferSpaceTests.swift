import CoreGraphics
import Testing
@testable import OpenDeviceHubEngine

@Suite struct FramebufferSpaceTests {
    private let screen = CGRect(x: 0, y: 0, width: 402, height: 874)

    /// Safari's Back button as stupidsim-guest read it in each landscape (x86Sim 0.19.1, iOS 27.2):
    /// at the top left of what is shown both times.
    @Test(arguments: [(DeviceOrientation.landscapeRight, 348.0, 72.0), (.landscapeLeft, 10.0, 758.0)])
    func backIsAtTheTopLeftInBothLandscapes(orientation: DeviceOrientation, x: Double, y: Double) {
        let space = FramebufferSpace(bounds: screen, orientation: orientation)
        let shown = space.shown(CGRect(x: x, y: y, width: 44, height: 44))
        #expect(space.shownBounds == CGRect(x: 0, y: 0, width: 874, height: 402))
        #expect(abs(shown.minX - 72) < 0.001)
        #expect(abs(shown.minY - 10) < 0.001)
        #expect(abs(shown.width - 44) < 0.001)
    }

    /// The place to tap is where the framebuffer has the element, at any depth.
    @Test(arguments: DeviceOrientation.allCases)
    func tapsLandWhereTheElementIsDrawn(orientation: DeviceOrientation) throws {
        let child = AccessibilityElement(frame: CGRect(x: 348, y: 278, width: 44, height: 318), children: [])
        let space = FramebufferSpace(bounds: screen, orientation: orientation)
        let tree = space.shown(AccessibilityElement(frame: screen, children: [child]))
        #expect(tree.frame == space.shownBounds)
        let centre = try #require(tree.children[0].normalizedCenter(in: tree.frame, orientation: orientation))
        #expect(abs(centre.x - 370.0 / 402) < 0.001)
        #expect(abs(centre.y - 437.0 / 874) < 0.001)
    }
}
