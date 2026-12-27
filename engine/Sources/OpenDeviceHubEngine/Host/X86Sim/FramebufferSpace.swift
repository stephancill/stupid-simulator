import CoreGraphics

/// stupidsim-guest's frames are in the framebuffer's points, portrait whichever way the device is
/// turned (x86Sim 0.19.1, iOS 27.2: 402x874 in landscape too). The rest of stupidsim takes frames as
/// the guest shows them, as they come on a Mac, and turns those into places to tap; frames that went
/// there as they were got turned twice, so taps missed in landscape.
///
/// The elements of web pages need none of this: WebKit reports them as shown.
struct FramebufferSpace {
    /// The framebuffer in points, portrait.
    let bounds: CGRect
    let orientation: DeviceOrientation

    /// The whole screen as shown.
    var shownBounds: CGRect {
        CGRect(origin: .zero, size: orientation.displayedSize(portraitNative: bounds.size))
    }

    func shown(_ native: CGRect) -> CGRect {
        guard orientation != .portrait, bounds.width > 0, bounds.height > 0 else { return native }
        let screen = shownBounds
        func turned(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let point = CoordinateMapper.shownPoint(
                fromPortraitNative: CGPoint(x: (x - bounds.minX) / bounds.width, y: (y - bounds.minY) / bounds.height),
                orientation: orientation
            )
            return CGPoint(x: point.x * screen.width, y: point.y * screen.height)
        }
        let a = turned(native.minX, native.minY), b = turned(native.maxX, native.maxY)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    func shown(_ element: AccessibilityElement) -> AccessibilityElement {
        guard orientation != .portrait else { return element }
        var element = element
        element.frame = shown(element.frame)
        element.children = element.children.map(shown)
        return element
    }
}
