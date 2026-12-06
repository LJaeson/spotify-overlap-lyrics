import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LyricsCore

/// A PNG made of horizontal colour bands: (colour, share of the image height).
private func pngData(bands: [(ColorRGB, Double)], size: Int = 80) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var y = 0.0
    for (color, share) in bands {
        context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
        let height = share * Double(size)
        context.fill(CGRect(x: 0, y: y, width: Double(size), height: height))
        y += height
    }
    let image = context.makeImage()!
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

/// A PNG filled with `background`, then each rect painted on top (in 0...1 units).
private func pngData(background: ColorRGB, rects: [(ColorRGB, CGRect)], size: Int = 80) -> Data {
    let scale = Double(size)
    return pngData(bands: [(background, 1)], size: size, overlay: rects.map {
        ($0.0, CGRect(x: $0.1.minX * scale, y: $0.1.minY * scale, width: $0.1.width * scale, height: $0.1.height * scale))
    })
}

private func pngData(bands: [(ColorRGB, Double)], size: Int, overlay: [(ColorRGB, CGRect)]) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for (color, share) in bands {
        context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: Double(size), height: share * Double(size)))
    }
    for (color, rect) in overlay {
        context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
        context.fill(rect)
    }
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

private let red = ColorRGB(red: 0.8, green: 0.05, blue: 0.05)
private let blue = ColorRGB(red: 0.1, green: 0.2, blue: 0.9)
private let white = ColorRGB(red: 1, green: 1, blue: 1)
private let black = ColorRGB(red: 0, green: 0, blue: 0)

struct ArtworkColorTests {
    @Test func hsbRoundTrips() {
        for color in [red, blue, ColorRGB(red: 0.3, green: 0.7, blue: 0.2), ColorRGB(red: 0.5, green: 0.5, blue: 0.5)] {
            let (h, s, b) = color.hsb
            let back = ColorRGB(hue: h, saturation: s, brightness: b)
            #expect(abs(back.red - color.red) < 0.001)
            #expect(abs(back.green - color.green) < 0.001)
            #expect(abs(back.blue - color.blue) < 0.001)
        }
    }

    @Test func picksTheColourEvenWhenWhiteAndBlackCoverMore() throws {
        let data = pngData(bands: [(white, 0.4), (red, 0.25), (black, 0.35)])
        let color = try #require(ArtworkColor.dominantColor(inImageData: data))
        #expect(color.red > 0.7 && color.green < 0.15 && color.blue < 0.15)
    }

    @Test func favoursSaturatedOverGrey() throws {
        let grey = ColorRGB(red: 0.5, green: 0.5, blue: 0.5)
        let data = pngData(bands: [(grey, 0.55), (blue, 0.45)])
        let color = try #require(ArtworkColor.dominantColor(inImageData: data))
        #expect(color.blue > 0.8)
    }

    @Test func blackAndWhiteCoverFallsBackToAverage() throws {
        let data = pngData(bands: [(white, 0.5), (black, 0.5)])
        let color = try #require(ArtworkColor.dominantColor(inImageData: data))
        #expect(color.hsb.saturation < 0.05)
    }

    /// Regression: "Mine (Taylor's Version)" (plum background, violet dress, blond
    /// hair and skin in the middle) came out tan instead of purple.
    @Test func portraitCoverTakesTheBackgroundNotTheSkin() throws {
        let plum = ColorRGB(red: 0.30, green: 0.14, blue: 0.31)
        let violet = ColorRGB(red: 0.50, green: 0.25, blue: 0.78)
        let skin = ColorRGB(red: 0.86, green: 0.62, blue: 0.46)
        let hair = ColorRGB(red: 0.78, green: 0.55, blue: 0.25)
        let data = pngData(background: plum, rects: [
            (hair, CGRect(x: 0.15, y: 0.15, width: 0.6, height: 0.6)),
            (skin, CGRect(x: 0.3, y: 0.25, width: 0.35, height: 0.45)),
            (violet, CGRect(x: 0, y: 0, width: 1, height: 0.15)),
        ])
        let color = try #require(ArtworkColor.dominantColor(inImageData: data))
        let degrees = color.hsb.hue * 360
        #expect(degrees > 260 && degrees < 330, "expected purple, got #\(color.hex) at \(degrees)°")
    }

    /// Reds just below 360° and just above 0° are the same colour and must be
    /// grouped together, not averaged into cyan.
    @Test func redsAcrossTheHueWrapStayRed() throws {
        let crimson = ColorRGB(red: 0.85, green: 0.05, blue: 0.15)
        let scarlet = ColorRGB(red: 0.85, green: 0.15, blue: 0.05)
        let data = pngData(bands: [(crimson, 0.5), (scarlet, 0.5)])
        let color = try #require(ArtworkColor.dominantColor(inImageData: data))
        let degrees = color.hsb.hue * 360
        #expect(degrees < 15 || degrees > 345, "expected red, got #\(color.hex) at \(degrees)°")
        #expect(color.hsb.saturation > 0.7)
    }

    @Test func recognisesSkinAndHairTones() {
        #expect(ArtworkColor.isSkinOrHair(hue: 25.0 / 360, saturation: 0.45, brightness: 0.8))
        #expect(!ArtworkColor.isSkinOrHair(hue: 25.0 / 360, saturation: 0.95, brightness: 0.9)) // vivid orange
        #expect(!ArtworkColor.isSkinOrHair(hue: 290.0 / 360, saturation: 0.5, brightness: 0.5))
    }

    @Test func rejectsNonImages() {
        #expect(ArtworkColor.dominantColor(inImageData: Data("not an image".utf8)) == nil)
    }

    @Test func backgroundForLightTextIsDarkButKeepsHue() {
        let yellow = ColorRGB(red: 1, green: 0.9, blue: 0.1)
        let bg = ArtworkColor.background(from: yellow, forLightText: true)
        #expect(bg.hsb.brightness <= 0.42 + 0.001)
        #expect(abs(bg.hsb.hue - yellow.hsb.hue) < 0.01)

        let nearBlack = ColorRGB(red: 0.05, green: 0.02, blue: 0.1)
        #expect(ArtworkColor.background(from: nearBlack, forLightText: true).hsb.brightness >= 0.25 - 0.001)
    }

    @Test func backgroundForDarkTextIsPale() {
        let bg = ArtworkColor.background(from: blue, forLightText: false)
        #expect(bg.hsb.brightness >= 0.88 - 0.001)
        #expect(bg.hsb.saturation <= 0.35 + 0.001)
    }

    @Test func requestsSmallThumbnail() {
        #expect(ArtworkColorService.thumbnailURL(for: "https://i.scdn.co/image/ab67616d0000b273abc")
            == "https://i.scdn.co/image/ab67616d00004851abc")
        #expect(ArtworkColorService.thumbnailURL(for: "https://example.com/x.jpg") == "https://example.com/x.jpg")
    }

    @Test func serviceCachesByURL() async throws {
        let png = pngData(bands: [(red, 1)])
        let counter = FetchCounter()
        let service = ArtworkColorService { request in
            counter.increment()
            return (png, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let url = "https://i.scdn.co/image/ab67616d0000b273abc"
        let first = try await service.dominantColor(forArtworkURL: url)
        let second = try await service.dominantColor(forArtworkURL: url)
        #expect(first != nil && first == second)
        #expect(counter.value == 1)
        #expect(try await service.dominantColor(forArtworkURL: "http://insecure.example/x.png") == nil)
    }
}

private final class FetchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
