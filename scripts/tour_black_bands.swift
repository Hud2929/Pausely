import AppKit

// Finds parts of a screen nothing painted.
//
// usage: swift scripts/tour_black_bands.swift [--dark | --light | --demo-appearance=dark|light] <tour dir>/*.png
//
// Pausely's background is ink (#0C0C0C in dark mode, #FAF7F0 in light mode), never pure black
// (<= 2) and never pure white (>= 253). A vertical band of pure black (dark mode) or pure white
// (light mode) running most of a capture's height is the window showing through: a scroll view
// that shrank to its content (the empty Insights tab did, in Arabic, at the largest text size and
// on iPad, until 2026-11-12).
//
// With no mode flag, checks both black (<= 2) and white (>= 253) bands; pass --dark or --light
// (or --appearance=dark|light / --demo-appearance=dark|light) to check only one.
// Prints each capture that has one, with the band's columns. Nothing printed means nothing found.

var checkBlack = true
var checkWhite = true
var paths: [String] = []

for arg in CommandLine.arguments.dropFirst() {
    switch arg {
    case "--dark", "--appearance=dark", "--demo-appearance=dark":
        checkBlack = true
        checkWhite = false
    case "--light", "--appearance=light", "--demo-appearance=light":
        checkBlack = false
        checkWhite = true
    default:
        paths.append(arg)
    }
}

func bands(in columns: [Int], width: Int) -> [String] {
    var result: [String] = []
    var start: Int?
    var previous = -2
    for x in columns + [Int.max] {
        if x != previous + 1 {
            if let first = start, previous - first + 1 >= max(6, width / 100) {
                result.append("\(first)-\(previous)")
            }
            start = x == Int.max ? nil : x
        }
        previous = x
    }
    return result
}

var found = false
for path in paths {
    guard let image = NSImage(contentsOfFile: path),
          let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let width = picture.width, height = picture.height
    guard width > 0, height > 0 else { continue }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
    context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))

    // A column counts when it is unpainted black (<= 2) or white (>= 253) on 85% of the rows
    // sampled across the middle of the screen.
    let rows = Array(stride(from: height / 5, to: height * 4 / 5, by: max(1, height / 60)))
    guard !rows.isEmpty else { continue }
    let threshold = Double(rows.count) * 0.85
    var blackColumns: [Int] = []
    var whiteColumns: [Int] = []
    for x in 0..<width {
        var black = 0
        var white = 0
        for y in rows {
            let i = (y * width + x) * 4
            let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
            if checkBlack && r <= 2 && g <= 2 && b <= 2 { black += 1 }
            if checkWhite && r >= 253 && g >= 253 && b >= 253 { white += 1 }
        }
        if checkBlack && Double(black) >= threshold { blackColumns.append(x) }
        if checkWhite && Double(white) >= threshold { whiteColumns.append(x) }
    }

    let blackBands = checkBlack ? bands(in: blackColumns, width: width) : []
    let whiteBands = checkWhite ? bands(in: whiteColumns, width: width) : []
    if !blackBands.isEmpty {
        found = true
        print((path as NSString).lastPathComponent, "black", blackBands.joined(separator: " "), "of", width)
    }
    if !whiteBands.isEmpty {
        found = true
        print((path as NSString).lastPathComponent, "white", whiteBands.joined(separator: " "), "of", width)
    }
}
exit(found ? 1 : 0)
