//
//  Filmstack
//

import CoreGraphics
import SwiftUI

/// A fine, tiled monochrome noise that breaks up smooth gradients so they
/// read as photographic rather than drawn. Keep it faint.
struct FilmGrain: View {

    var body: some View {
        Image(decorative: Self.tile, scale: 2)
            .resizable(resizingMode: .tile)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// One 128×128 tile of random grey, generated once.
    private static let tile: CGImage = makeTile(size: 128)

    private static func makeTile(size: Int) -> CGImage {
        var generator = SystemRandomNumberGenerator()
        // Grey + alpha per pixel: random lightness, full alpha.
        var bytes = [UInt8](repeating: 255, count: size * size * 2)
        for index in stride(from: 0, to: bytes.count, by: 2) {
            bytes[index] = UInt8.random(in: 0...255, using: &generator)
        }
        let data = CFDataCreate(nil, bytes, bytes.count)!
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 16,
            bytesPerRow: size * 2,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }
}
