import CoreGraphics
import Foundation

/// A run of text as the reader found it in a picture: its words and the corners of the box around them, which lean with the
/// text (normalized, origin at the bottom left, as Vision gives them).
struct ReadRun: Sendable, Equatable {
    let text: String
    /// The upright box around the run, as the reader gives it.
    let boundingBox: CGRect
    let bottomLeft: CGPoint
    let bottomRight: CGPoint
    let topRight: CGPoint
    let topLeft: CGPoint

    var corners: [CGPoint] { [bottomLeft, bottomRight, topRight, topLeft] }
}

extension ScreenshotParser {

    /// The runs of a picture as the parser reads them (R15, 2026-11-29). Real pictures are not screenshots: a phone photographed
    /// or drawn at an angle, a caption printed upright beside it, a phone cut by the picture's edge.
    /// - A run cut by the picture's edge is a fragment ("lodafone", "aybuy", "...bury's"): it is left out. A screenshot's own
    ///   text never touches its edge.
    /// - When the phone's text leans one way (between 2° and 30°, the same for most of its runs), every run on the phone is
    ///   turned back by that angle about the picture's middle, so a row's name and amount share a line again. Text that leans
    ///   another way outside the phone (an upright caption or badge beside a tilted phone) is not the phone's, and is left out.
    /// A screenshot, upright and uncut, comes through unchanged.
    nonisolated static func uprightRuns(_ runs: [ReadRun], pictureSize size: CGSize) -> [TextObservation] {
        let inside = runs.filter { run in
            run.corners.allSatisfy { $0.x > 0.003 && $0.x < 0.997 && $0.y > 0.003 && $0.y < 0.997 }
        }
        guard size.width > 0, size.height > 0 else { return inside.map(box) }
        let angle = { (run: ReadRun) -> Double in
            let dx = Double(run.bottomRight.x - run.bottomLeft.x) * Double(size.width)
            let dy = Double(run.bottomRight.y - run.bottomLeft.y) * Double(size.height)
            return atan2(dy, dx) * 180 / .pi
        }
        // The lean, from runs long enough to show it.
        let long = inside.filter { $0.text.filter { !$0.isWhitespace }.count >= 4 }
        let leaning = long.map(angle).filter { abs($0) >= 2 && abs($0) <= 30 }.sorted()
        guard leaning.count >= 6 else { return inside.map(box) }
        let tilt = leaning[leaning.count / 2]
        let phone = long.filter { abs(angle($0) - tilt) <= 7 }
        guard phone.count >= 6, phone.count * 3 >= long.count else { return inside.map(box) }
        // The phone's place on the picture: where its leaning runs are, with a little room around them.
        let points = phone.flatMap(\.corners)
        let area = CGRect(x: (points.map(\.x).min() ?? 0) - 0.01, y: (points.map(\.y).min() ?? 0) - 0.01,
                          width: (points.map(\.x).max() ?? 1) - (points.map(\.x).min() ?? 0) + 0.02,
                          height: (points.map(\.y).max() ?? 1) - (points.map(\.y).min() ?? 0) + 0.02)
        let kept = inside.filter { run in
            let own = angle(run)
            let centre = CGPoint(x: run.corners.map(\.x).reduce(0, +) / 4, y: run.corners.map(\.y).reduce(0, +) / 4)
            // Vision gives some short runs no lean at all: on the phone they are the phone's.
            if area.contains(centre) { return abs(own - tilt) <= 12 || abs(own) < 0.5 }
            return abs(own - tilt) <= 7
        }
        let radians = -tilt * .pi / 180
        let (cosine, sine) = (cos(radians), sin(radians))
        let (w, h) = (Double(size.width), Double(size.height))
        return kept.map { run in
            let turned = run.corners.map { point -> CGPoint in
                let x = (Double(point.x) - 0.5) * w, y = (Double(point.y) - 0.5) * h
                return CGPoint(x: (x * cosine - y * sine) / w + 0.5, y: (x * sine + y * cosine) / h + 0.5)
            }
            let xs = turned.map(\.x), ys = turned.map(\.y)
            let minX = xs.min() ?? 0, minY = ys.min() ?? 0
            return TextObservation(text: run.text, boundingBox: CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX,
                                                                        height: (ys.max() ?? 0) - minY))
        }
    }

    private nonisolated static func box(_ run: ReadRun) -> TextObservation {
        TextObservation(text: run.text, boundingBox: run.boundingBox)
    }
}
