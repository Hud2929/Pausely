import CoreGraphics
import Foundation

/// Vision's runs gathered into the lines a person reads (`ScreenshotParser`): runs side by side on one line, by how much
/// of their height they share.
extension ScreenshotParser {
    // MARK: - Spatial Line Clustering

    static func clusterLines(_ observations: [TextObservation]) -> [VisualLine] {
        let cleaned = observations.compactMap { obs -> TextObservation? in
            let trimmed = ReceiptTextAnalyzer.normalizingDigits(obs.text).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return TextObservation(text: trimmed, boundingBox: obs.boundingBox)
        }
        // Top-to-bottom (higher midY first in Vision normalized space), then left-to-right.
        let sorted = cleaned.sorted { lhs, rhs in
            if abs(lhs.boundingBox.midY - rhs.boundingBox.midY) > 0.003 {
                return lhs.boundingBox.midY > rhs.boundingBox.midY
            }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }

        var groups: [[TextObservation]] = []
        for obs in sorted {
            if let idx = groups.firstIndex(where: { belongsToSameVisualLine(obs, group: $0) }) {
                groups[idx].append(obs)
            } else {
                groups.append([obs])
            }
        }

        return groups.map { group in
            let ordered = group.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            let minY = ordered.map(\.boundingBox.minY).min() ?? 0
            let maxY = ordered.map(\.boundingBox.maxY).max() ?? 0
            let midY = ordered.map(\.boundingBox.midY).reduce(0, +) / CGFloat(ordered.count)
            let height = max(maxY - minY, 0.004)
            let joined = ordered.map(\.text).joined(separator: "  ")
            return VisualLine(text: joined, parts: ordered, minY: minY, maxY: maxY, midY: midY, height: height)
        }
        .sorted { $0.midY > $1.midY }
    }

    /// Two OCR boxes share a visual line when they sit on the same horizontal band. Vertically stacked
    /// boxes in the same column (overlapping horizontally) are kept separate even on tall scrolling captures.
    private static func belongsToSameVisualLine(_ obs: TextObservation, group: [TextObservation]) -> Bool {
        let avgY = group.map(\.boundingBox.midY).reduce(0, +) / CGFloat(group.count)
        let maxH = max(group.map(\.boundingBox.height).max() ?? 0.015, obs.boundingBox.height)
        let dy = abs(obs.boundingBox.midY - avgY)

        for member in group {
            let overlapX = min(obs.boundingBox.maxX, member.boundingBox.maxX) - max(obs.boundingBox.minX, member.boundingBox.minX)
            let minW = max(min(obs.boundingBox.width, member.boundingBox.width), 0.001)
            if overlapX > minW * 0.35 {
                let minH = min(obs.boundingBox.height, member.boundingBox.height)
                if abs(obs.boundingBox.midY - member.boundingBox.midY) > minH * 0.45 {
                    return false
                }
            }
        }
        return dy <= max(maxH * 0.68, min(maxH * 1.15, 0.012))
    }
}
