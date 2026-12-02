import SwiftUI

struct SoundWaveRipplesView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var playsAnimation: Bool { !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if let animation = SoundWaveAnimation.bundled {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playsAnimation)) { timeline in
                    Canvas { context, size in
                        let time = timeline.date.timeIntervalSinceReferenceDate
                        let frame = playsAnimation ? animation.loopingFrame(at: time) : 20
                        animation.draw(frame: frame, in: context, size: size)
                    }
                }
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .accessibilityHidden(true)
    }
}

// This bundled Lottie uses shape layers with rectangles, ellipses, fills, and strokes.
struct SoundWaveAnimation: Decodable {
    static let bundled: Self? = {
        guard let url = Bundle.main.url(forResource: "SoundWaveRipples", withExtension: "json", subdirectory: "Animations"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }()

    let w: Double
    let h: Double
    let fr: Double
    let ip: Double
    let op: Double
    private let layers: [Layer]

    func loopingFrame(at time: TimeInterval) -> Double {
        let duration = (op - ip) / fr
        let phase = time.truncatingRemainder(dividingBy: duration)
        return ip + (phase < 0 ? phase + duration : phase) * fr
    }

    struct FrameShape: Equatable {
        enum Geometry: Equatable {
            case ellipse
            case roundedRectangle(radius: Double)
        }

        let geometry: Geometry
        let rect: CGRect
        let color: [Double]
        let opacity: Double
        let strokeWidth: Double?
    }

    func shapes(at frame: Double) -> [FrameShape] {
        // Lottie lists the topmost layer first.
        layers.reversed().compactMap { layer in
            guard layer.ty == 4, layer.shapes.count == 2 else { return nil }
            let path = layer.shapes[0]
            let paint = layer.shapes[1]
            guard let layerPosition = layer.ks.p.value(at: frame).point,
                  let point = path.p?.value(at: frame).point,
                  let size = path.s?.value(at: frame).point,
                  let color = paint.c?.value(at: frame), color.count == 4,
                  paint.ty == "fl" || paint.ty == "st" else { return nil }

            let geometry: FrameShape.Geometry
            switch path.ty {
            case "el": geometry = .ellipse
            case "rc": geometry = .roundedRectangle(radius: path.r?.value(at: frame).first ?? 0)
            default: return nil
            }
            let alpha = (layer.ks.o.value(at: frame).first ?? 100) / 100
            let fillAlpha = (paint.o?.value(at: frame).first ?? 100) / 100
            let rect = CGRect(x: layerPosition.x + point.x - size.x / 2,
                              y: layerPosition.y + point.y - size.y / 2,
                              width: size.x, height: size.y)
            return FrameShape(geometry: geometry, rect: rect, color: color, opacity: alpha * fillAlpha,
                              strokeWidth: paint.ty == "st" ? paint.w?.value(at: frame).first : nil)
        }
    }

    func draw(frame: Double, in context: GraphicsContext, size: CGSize) {
        let scale = min(size.width / w, size.height / h)
        var canvas = context
        canvas.translateBy(x: (size.width - w * scale) / 2, y: (size.height - h * scale) / 2)
        canvas.scaleBy(x: scale, y: scale)
        for shape in shapes(at: frame) where shape.opacity > 0 {
            let path: Path
            switch shape.geometry {
            case .ellipse: path = Path(ellipseIn: shape.rect)
            case let .roundedRectangle(radius): path = Path(roundedRect: shape.rect, cornerRadius: radius)
            }
            let color = Color(red: shape.color[0], green: shape.color[1], blue: shape.color[2],
                              opacity: shape.color[3] * shape.opacity)
            if let width = shape.strokeWidth { canvas.stroke(path, with: .color(color), lineWidth: width) }
            else { canvas.fill(path, with: .color(color)) }
        }
    }

    private struct Layer: Decodable {
        struct Transform: Decodable {
            let p: Property
            let o: Property
        }

        let ty: Int
        let ks: Transform
        let shapes: [Shape]
    }

    private struct Shape: Decodable {
        let ty: String
        let p: Property?
        let s: Property?
        let r: Property?
        let c: Property?
        let o: Property?
        let w: Property?
    }

    private enum Property: Decodable {
        case constant([Double])
        case animated([Keyframe])

        private enum CodingKeys: String, CodingKey { case a, k }

        init(from decoder: Decoder) throws {
            if let value = try? decoder.singleValueContainer().decode(Double.self) {
                self = .constant([value])
                return
            }
            let values = try decoder.container(keyedBy: CodingKeys.self)
            if try values.decode(Int.self, forKey: .a) == 1 {
                self = .animated(try values.decode([Keyframe].self, forKey: .k))
            } else if let vector = try? values.decode([Double].self, forKey: .k) {
                self = .constant(vector)
            } else {
                self = .constant([try values.decode(Double.self, forKey: .k)])
            }
        }

        func value(at frame: Double) -> [Double] {
            switch self {
            case let .constant(values):
                return values
            case let .animated(keys):
                guard let first = keys.first else { return [] }
                guard frame > first.t, let index = keys.firstIndex(where: { $0.t > frame }) else {
                    return frame <= first.t ? first.s : (keys.last?.s ?? first.s)
                }
                let start = keys[index - 1]
                let end = keys[index]
                let progress = (frame - start.t) / (end.t - start.t)
                let eased = start.eased(progress)
                return zip(start.s, end.s).map { $0 + ($1 - $0) * eased }
            }
        }
    }

    private struct Keyframe: Decodable {
        struct Handle: Decodable {
            let x: Double
            let y: Double
        }

        let t: Double
        let s: [Double]
        let o: Handle?
        let i: Handle?

        func eased(_ progress: Double) -> Double {
            guard let o, let i, o.x != o.y || i.x != i.y else { return progress }

            // Solve the Bézier's x-coordinate to retrieve the eased y-coordinate.
            func cubic(_ t: Double, _ a: Double, _ b: Double) -> Double {
                let remaining = 1 - t
                return 3 * remaining * remaining * t * a + 3 * remaining * t * t * b + t * t * t
            }
            var lower = 0.0
            var upper = 1.0
            for _ in 0..<20 {
                let candidate = (lower + upper) / 2
                if cubic(candidate, o.x, i.x) < progress { lower = candidate } else { upper = candidate }
            }
            return cubic((lower + upper) / 2, o.y, i.y)
        }
    }
}

private extension Array where Element == Double {
    var point: CGPoint? {
        guard count >= 2 else { return nil }
        return CGPoint(x: self[0], y: self[1])
    }
}
