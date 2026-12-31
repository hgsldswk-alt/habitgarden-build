import SwiftUI

struct PlantFrame: View {
    let kind: PlantKind
    let small: Bool
    let geometry: PlantGeometry
    let pose: PlantPose
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let scale = displayScale
        Canvas { context, size in
            let unit = size.width / 512
            let painter = PlantPainter(kind: kind, small: small, geometry: geometry, pixelsPerUnit: unit * scale)
            context.scaleBy(x: unit, y: unit)
            painter.draw(pose.lower, opacity: 1 - pose.mix, in: context)
            if let upper = pose.upper {
                painter.draw(upper, opacity: pose.mix, in: context)
            }
            painter.water(pose, in: &context)
        }
        .allowsHitTesting(false)
    }
}

private struct PlantPainter {
    let kind: PlantKind
    let small: Bool
    let geometry: PlantGeometry
    let pixelsPerUnit: CGFloat

    func draw(_ pose: CanopyPose, opacity: Double, in context: GraphicsContext) {
        guard opacity > 0, let frame = geometry.plantFrame(kind, stage: pose.stage) else { return }
        var layer = context
        layer.opacity = opacity
        layer.blendMode = .plusLighter
        let asset = GardenPhotos.plant(kind, pose.stage, small: small)
        let image = layer.resolve(Image(asset, bundle: .main).renderingMode(.original))
        if pose == CanopyPose(stage: pose.stage) {
            layer.draw(image, in: frame)
            return
        }

        let root = geometry.soil
        let edges = FillStyle(antialiased: false)
        var base = layer
        base.clip(to: Path(CGRect(x: 0, y: root, width: 512, height: 512 - root)), style: edges)
        base.draw(image, in: frame)

        let count = max(1, min(56, Int(ceil(root * pixelsPerUnit / 1.5))))
        let height = root / CGFloat(count)
        let stretch = CGFloat(pose.stem)
        for i in 0..<count {
            let y = CGFloat(i) * height
            let distance = Double((y + height / 2) / stretch)
            let spread = CGFloat(pose.spread(height: distance))
            let shift = CGFloat(pose.bend(height: distance))
            let source = CGRect(x: 256 + shift + (frame.minX - 256) * spread,
                                y: root + (frame.minY - root) * stretch,
                                width: frame.width * spread, height: frame.height * stretch)
            var strip = layer
            let band = CGRect(x: 0, y: root - y - height, width: 512, height: height)
            strip.clip(to: Path(band), style: edges)
            strip.draw(image, in: source)
        }
    }

    func water(_ pose: PlantPose, in context: inout GraphicsContext) {
        if let drop = pose.dropRect(soil: geometry.soil) {
            context.draw(Image("action_drop").renderingMode(.original), in: drop)
        }
        if let splash = pose.splash, let impact = pose.impact(soil: geometry.soil) {
            context.opacity = 1 - splash
            context.stroke(Path(ellipseIn: impact.ripple), with: .color(.white), lineWidth: 7)
            for droplet in impact.droplets {
                context.fill(Path(ellipseIn: droplet),
                             with: .color(Color(red: 0.79, green: 0.87, blue: 0.44)))
            }
        }
    }
}
