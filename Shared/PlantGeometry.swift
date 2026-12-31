import CoreGraphics

struct ArtAnchor {
    let x: CGFloat
    let y: CGFloat
    let bounds: CGRect

    init(_ x: CGFloat, _ y: CGFloat, _ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat) {
        self.x = x
        self.y = y
        bounds = CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    func frame(at point: CGPoint, scale: CGFloat) -> CGRect {
        CGRect(x: point.x - x * scale, y: point.y - y * scale, width: 512 * scale, height: 512 * scale)
    }
}

struct PlantGeometry {
    let potFrame: CGRect
    let soil: CGFloat
    private let width: CGFloat
    static let bottom: CGFloat = 495

    init?(pot: PotKind) {
        guard let anchor = PlantAnchors.pots[pot] else { return nil }
        let scale = min(260 / anchor.bounds.width, 194 / anchor.bounds.height)
        width = anchor.bounds.width * scale
        soil = Self.bottom - (anchor.bounds.maxY - anchor.y) * scale
        potFrame = anchor.frame(at: CGPoint(x: 256, y: soil), scale: scale)
    }

    func plantFrame(_ kind: PlantKind, stage: Int) -> CGRect? {
        guard let stages = PlantAnchors.plants[kind], stages.indices.contains(stage),
              Habit.growthThresholds.indices.contains(stage) else { return nil }
        let root = stages[stage]
        let heights: [CGFloat] = [0.27, 0.49, 0.71, 0.86, 1]
        let widths: [CGFloat] = [152, 235, 302, 365, 486]
        let above = (soil - 12) * heights[stage] / max(1, root.y - root.bounds.minY)
        let below = (Self.bottom - soil) / max(1, root.bounds.maxY - root.y)
        let halfSpan = max(root.x - root.bounds.minX, root.bounds.maxX - root.x)
        let scale = min(above, below, widths[stage] / (2 * max(1, halfSpan)))
        return root.frame(at: CGPoint(x: 256, y: soil), scale: scale)
    }

    func contact(side: CGFloat) -> CGRect {
        let unit = side / 512
        let span = width * 0.92 * unit
        return CGRect(x: (side - span) / 2, y: (Self.bottom - 12) * unit,
                      width: span, height: 24 * unit)
    }
}
