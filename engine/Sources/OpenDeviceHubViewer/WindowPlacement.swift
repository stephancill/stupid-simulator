import CoreGraphics

public enum WindowPlacement {
    /// Where to put a new device window, in AppKit screen coordinates whose origin is the bottom
    /// left: against the right edge of the screen, `margin` in from it, and centred vertically.
    /// Every new window goes to the same place, whatever else is open, so it always appears where
    /// the user expects it. Tiling them in rows pushed later windows below the earlier ones.
    public static func origin(for size: CGSize, in visible: CGRect, margin: CGFloat) -> CGPoint {
        let x = max(visible.minX, visible.maxX - margin - size.width)
        // A window taller than the screen keeps its title bar on screen rather than being centred.
        let y = min(visible.midY - size.height / 2, visible.maxY - size.height)
        return CGPoint(x: x, y: y)
    }
}
