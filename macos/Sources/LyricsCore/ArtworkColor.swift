import CoreGraphics
import Foundation
import ImageIO

/// An sRGB colour with components from 0 to 1.
public struct ColorRGB: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Hue in 0..<1; saturation and brightness in 0...1.
    public init(hue: Double, saturation: Double, brightness: Double) {
        let sector = (hue - hue.rounded(.down)) * 6
        let chroma = brightness * saturation
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let m = brightness - chroma
        let (r, g, b): (Double, Double, Double)
        switch sector {
        case ..<1: (r, g, b) = (chroma, x, 0)
        case ..<2: (r, g, b) = (x, chroma, 0)
        case ..<3: (r, g, b) = (0, chroma, x)
        case ..<4: (r, g, b) = (0, x, chroma)
        case ..<5: (r, g, b) = (x, 0, chroma)
        default: (r, g, b) = (chroma, 0, x)
        }
        self.init(red: r + m, green: g + m, blue: b + m)
    }

    public var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maxValue = max(red, green, blue)
        let delta = maxValue - min(red, green, blue)
        var hue = 0.0
        if delta > 0 {
            if maxValue == red {
                hue = (green - blue) / delta
            } else if maxValue == green {
                hue = (blue - red) / delta + 2
            } else {
                hue = (red - green) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maxValue == 0 ? 0 : delta / maxValue, maxValue)
    }

    public var hex: String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

/// Picks a background colour from album artwork, the way Spotify tints its lyrics view.
public enum ArtworkColor {
    /// The cover's main colour, the one a Spotify-style lyrics view would be tinted with.
    ///
    /// - Neighbouring hues are grouped (±40°), so a cover in plum, violet and magenta
    ///   counts as one purple rather than three small colours.
    /// - Pixels near the edge count double: that's usually the background, which is
    ///   what the cover "looks like" at a glance.
    /// - Skin and hair tones count for less, since so many covers are portraits.
    /// - Near-black and near-white pixels are ignored unless the cover has nothing else.
    public static func dominantColor(inImageData data: Data) -> ColorRGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return dominantColor(in: image)
    }

    public static func dominantColor(in image: CGImage) -> ColorRGB? {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        struct Sample {
            let hue: Double, saturation: Double, brightness: Double, weight: Double
        }
        let hueBins = 36 // 10° each
        let edge = 4     // pixels from the border that count as "background"
        var samples: [Sample] = []
        var hueWeights = [Double](repeating: 0, count: hueBins)
        var grey = (red: 0.0, green: 0.0, blue: 0.0, weight: 0.0)
        var total = (red: 0.0, green: 0.0, blue: 0.0, count: 0.0)

        for y in 0..<side {
            for x in 0..<side {
                let offset = (y * side + x) * 4
                let alpha = Double(pixels[offset + 3]) / 255
                guard alpha > 0.5 else { continue }
                let color = ColorRGB(
                    red: Double(pixels[offset]) / 255 / alpha,
                    green: Double(pixels[offset + 1]) / 255 / alpha,
                    blue: Double(pixels[offset + 2]) / 255 / alpha
                )
                total = (total.red + color.red, total.green + color.green, total.blue + color.blue, total.count + 1)

                let (hue, saturation, brightness) = color.hsb
                let nearBlack = brightness < 0.12
                let nearWhite = brightness > 0.92 && saturation < 0.12
                guard !nearBlack, !nearWhite else { continue }

                let isEdge = x < edge || y < edge || x >= side - edge || y >= side - edge
                var weight = isEdge ? 2.0 : 1.0
                if saturation < 0.18 {
                    weight *= 0.6
                    grey = (grey.red + color.red * weight, grey.green + color.green * weight,
                            grey.blue + color.blue * weight, grey.weight + weight)
                    continue
                }
                weight *= 0.5 + saturation
                if isSkinOrHair(hue: hue, saturation: saturation, brightness: brightness) {
                    weight *= 0.35
                }
                samples.append(Sample(hue: hue, saturation: saturation, brightness: brightness, weight: weight))
                hueWeights[Int(hue * Double(hueBins)) % hueBins] += weight
            }
        }

        guard total.count > 0 else { return nil }
        let average = ColorRGB(red: total.red / total.count, green: total.green / total.count, blue: total.blue / total.count)

        // Find the strongest hue region: each bin's score adds its neighbours
        // within ±40°, tapering off with distance.
        let reach = 4
        let scores = (0..<hueBins).map { bin in
            (-reach...reach).reduce(0.0) { score, step in
                score + hueWeights[(bin + step + hueBins) % hueBins] * Double(reach + 1 - abs(step)) / Double(reach + 1)
            }
        }
        guard let peak = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[peak] > 0 else {
            // No colour at all: greys if there are any, otherwise the plain average.
            guard grey.weight > 0 else { return average }
            return ColorRGB(red: grey.red / grey.weight, green: grey.green / grey.weight, blue: grey.blue / grey.weight)
        }

        // Average the pixels near the peak in HSB, so mixing violet and magenta
        // gives a saturated purple rather than a muddier RGB average.
        let peakHue = (Double(peak) + 0.5) / Double(hueBins)
        let cluster = samples.filter { hueDistance($0.hue, peakHue) <= 40.0 / 360 }
        let clusterWeight = cluster.reduce(0) { $0 + $1.weight }
        if grey.weight > clusterWeight * 1.5 {
            // A mostly grey cover with a small splash of colour reads as grey.
            return ColorRGB(red: grey.red / grey.weight, green: grey.green / grey.weight, blue: grey.blue / grey.weight)
        }
        var hueVector = (x: 0.0, y: 0.0)
        var saturation = 0.0
        var brightness = 0.0
        for sample in cluster {
            let angle = sample.hue * 2 * .pi
            hueVector.x += cos(angle) * sample.weight
            hueVector.y += sin(angle) * sample.weight
            saturation += sample.saturation * sample.weight
            brightness += sample.brightness * sample.weight
        }
        var hue = atan2(hueVector.y, hueVector.x) / (2 * .pi)
        if hue < 0 { hue += 1 }
        return ColorRGB(hue: hue, saturation: saturation / clusterWeight, brightness: brightness / clusterWeight)
    }

    /// Warm, moderately saturated oranges and tans: faces, skin and blond or brown hair.
    static func isSkinOrHair(hue: Double, saturation: Double, brightness: Double) -> Bool {
        let degrees = hue * 360
        return degrees >= 8 && degrees <= 50 && saturation >= 0.15 && saturation <= 0.75 && brightness >= 0.3
    }

    /// Shortest distance between two hues on the colour wheel, in 0...0.5.
    private static func hueDistance(_ a: Double, _ b: Double) -> Double {
        let difference = abs(a - b)
        return min(difference, 1 - difference)
    }

    /// Keeps the artwork's hue but moves the colour into a range where text stays
    /// readable: a fairly dark shade behind light text, a pale tint behind dark text.
    public static func background(from color: ColorRGB, forLightText lightText: Bool) -> ColorRGB {
        let (hue, saturation, brightness) = color.hsb
        if lightText {
            // A touch more saturation than the cover's average, which reads as
            // flat once darkened; Spotify's backgrounds are rich colours.
            return ColorRGB(hue: hue, saturation: min(saturation * 1.25, 0.85), brightness: min(max(brightness, 0.25), 0.42))
        }
        return ColorRGB(hue: hue, saturation: min(saturation, 0.35), brightness: max(brightness, 0.88))
    }
}

/// Downloads album artwork and remembers its colour for the session.
public actor ArtworkColorService {
    private let fetch: HTTPFetch
    private var cache: [String: ColorRGB] = [:]

    public init(fetch: @escaping HTTPFetch = HTTP.live) {
        self.fetch = fetch
    }

    public func dominantColor(forArtworkURL urlString: String) async throws -> ColorRGB? {
        if let cached = cache[urlString] { return cached }
        guard let url = URL(string: Self.thumbnailURL(for: urlString)), url.scheme == "https" else { return nil }

        let (data, response) = try await fetch(URLRequest(url: url, timeoutInterval: 10))
        guard (200..<300).contains(response.statusCode) else { throw LyricsError.http(status: response.statusCode) }
        guard let color = ArtworkColor.dominantColor(inImageData: data) else { return nil }

        if cache.count >= 500 { cache.removeAll() }
        cache[urlString] = color
        return color
    }

    /// Spotify cover URLs carry a size code; swap the 640 px or 300 px code for
    /// the 64 px one, which is plenty for picking a colour.
    static func thumbnailURL(for urlString: String) -> String {
        for largeSize in ["ab67616d0000b273", "ab67616d00001e02"] where urlString.contains(largeSize) {
            return urlString.replacingOccurrences(of: largeSize, with: "ab67616d00004851")
        }
        return urlString
    }
}
