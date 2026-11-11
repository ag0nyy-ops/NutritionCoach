import CoreGraphics

/// Finds a spot for a small chart label (like "Goal") that doesn't touch the line, the trend dot, the band or any
/// other mark. Pure geometry so it can be tested without a chart.
public enum LabelPlacement {
    /// - Parameters:
    ///   - lineY: y of the line the label belongs to (the goal line), in the same space as `plot`.
    ///   - preferAbove: which side of the line to try first at each x (away from where the data is).
    ///   - obstacles: rectangles the label must stay clear of.
    /// - Returns: the label's rect, or nil if there is nowhere clear (better no label than one on top of the data).
    public static func place(size: CGSize, lineY: CGFloat, plot: CGRect, obstacles: [CGRect],
                             preferAbove: Bool, margin: CGFloat = 3, step: CGFloat = 10) -> CGRect? {
        var x = plot.maxX - size.width - 4
        while x >= plot.minX {
            for above in [preferAbove, !preferAbove] {
                let y = above ? lineY - size.height - 3 : lineY + 3
                let r = CGRect(x: x, y: y, width: size.width, height: size.height)
                guard plot.contains(r) else { continue }
                let padded = r.insetBy(dx: -margin, dy: -margin)
                if !obstacles.contains(where: { $0.intersects(padded) }) { return r }
            }
            x -= step
        }
        return nil
    }
}
