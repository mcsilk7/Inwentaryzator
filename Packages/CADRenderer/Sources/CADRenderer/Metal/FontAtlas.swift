#if canImport(Metal) && canImport(CoreGraphics) && canImport(CoreText) && os(iOS)
import Foundation
import Metal
import CoreGraphics
import CoreText
import UIKit

/// GPU vertex for font-atlas text quads (32 bytes, matching `GlyphVertexIn` in `CADShaders.metal`).
public struct GPUGlyphVertex: Sendable {
    public var screenPos: SIMD2<Float>
    public var uv: SIMD2<Float>
    public var color: SIMD4<Float>

    public init(screenPos: SIMD2<Float>, uv: SIMD2<Float>, color: SIMD4<Float>) {
        self.screenPos = screenPos
        self.uv = uv
        self.color = color
    }
}

/// High-DPI single-channel (`r8Unorm`) glyph atlas rasterized via CoreText for 120 FPS Metal labels.
public final class FontAtlas {
    public struct GlyphMetric: Sendable {
        public let uvMin: SIMD2<Float>
        public let uvMax: SIMD2<Float>
        public let sizePoints: SIMD2<Float>
        public let advancePoints: Float
    }

    public let texture: MTLTexture
    public let baseFontSizePoints: Float
    private let metrics: [Character: GlyphMetric]

    public init?(device: MTLDevice, baseFontSizePoints: Float = 24.0) {
        self.baseFontSizePoints = baseFontSizePoints

        let atlasSize = 1024
        let scale: CGFloat = 2.0
        let pixelFontSize = CGFloat(baseFontSizePoints) * scale

        let charset = " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~ąćęłńóśźżĄĆĘŁŃÓŚŹŻ²°±×•"
        let font = UIFont.monospacedSystemFont(ofSize: pixelFontSize, weight: .semibold)
        let colorSpace = CGColorSpaceCreateDeviceGray()

        guard let ctx = CGContext(
            data: nil,
            width: atlasSize,
            height: atlasSize,
            bitsPerComponent: 8,
            bytesPerRow: atlasSize,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: atlasSize, height: atlasSize))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)

        var builtMetrics: [Character: GlyphMetric] = [:]
        var cursorX: CGFloat = 6
        var cursorY: CGFloat = 6
        let padding: CGFloat = 8
        let cellHeight = ceil(font.lineHeight) + 6

        UIGraphicsPushContext(ctx)
        // Flip CoreGraphics context so UIKit NSString.draw renders upright into top-left texture space.
        ctx.translateBy(x: 0, y: CGFloat(atlasSize))
        ctx.scaleBy(x: 1, y: -1)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.white
        ]

        for ch in charset {
            let str = String(ch) as NSString
            let size = str.size(withAttributes: attrs)
            let w = max(ceil(size.width) + 2, 4)
            let h = max(ceil(size.height), cellHeight)

            if cursorX + w + padding >= CGFloat(atlasSize) {
                cursorX = 6
                cursorY += cellHeight + padding
            }
            if cursorY + h + padding >= CGFloat(atlasSize) {
                break
            }

            str.draw(at: CGPoint(x: cursorX, y: cursorY), withAttributes: attrs)

            let invAtlas = Float(1.0 / Double(atlasSize))
            let uvMin = SIMD2<Float>(Float(cursorX) * invAtlas, Float(cursorY) * invAtlas)
            let uvMax = SIMD2<Float>(Float(cursorX + w) * invAtlas, Float(cursorY + h) * invAtlas)

            builtMetrics[ch] = GlyphMetric(
                uvMin: uvMin,
                uvMax: uvMax,
                sizePoints: SIMD2<Float>(Float(w / scale), Float(h / scale)),
                advancePoints: Float(size.width / scale)
            )
            cursorX += w + padding
        }
        UIGraphicsPopContext()

        guard let dataPtr = ctx.data else { return nil }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: atlasSize,
            height: atlasSize,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        tex.replace(
            region: MTLRegionMake2D(0, 0, atlasSize, atlasSize),
            mipmapLevel: 0,
            withBytes: dataPtr,
            bytesPerRow: atlasSize
        )

        self.texture = tex
        self.metrics = builtMetrics
    }

    /// Appends screen-space textured quads for `label` into `vertices`.
    public func appendQuads(
        for label: GPULabelItem,
        atScreenPos screenPos: SIMD2<Float>,
        into vertices: inout [GPUGlyphVertex]
    ) {
        let ratio = label.fontSizePoints / baseFontSizePoints
        var totalWidth: Float = 0
        var maxHeight: Float = 0

        for ch in label.text {
            let m = metrics[ch] ?? metrics[" "]
            if let m {
                totalWidth += m.advancePoints * ratio
                maxHeight = max(maxHeight, m.sizePoints.y * ratio)
            }
        }

        var penX = label.centered ? (screenPos.x - totalWidth * 0.5) : screenPos.x
        let topY = label.centered ? (screenPos.y - maxHeight * 0.5) : screenPos.y

        for ch in label.text {
            guard let m = metrics[ch] ?? metrics[" "] else { continue }
            let w = m.sizePoints.x * ratio
            let h = m.sizePoints.y * ratio

            if ch != " " {
                let x0 = penX
                let y0 = topY
                let x1 = penX + w
                let y1 = topY + h

                let v00 = GPUGlyphVertex(screenPos: SIMD2<Float>(x0, y0), uv: SIMD2<Float>(m.uvMin.x, m.uvMin.y), color: label.color)
                let v10 = GPUGlyphVertex(screenPos: SIMD2<Float>(x1, y0), uv: SIMD2<Float>(m.uvMax.x, m.uvMin.y), color: label.color)
                let v01 = GPUGlyphVertex(screenPos: SIMD2<Float>(x0, y1), uv: SIMD2<Float>(m.uvMin.x, m.uvMax.y), color: label.color)
                let v11 = GPUGlyphVertex(screenPos: SIMD2<Float>(x1, y1), uv: SIMD2<Float>(m.uvMax.x, m.uvMax.y), color: label.color)
                vertices.append(contentsOf: [v00, v10, v11, v00, v11, v01])
            }

            penX += m.advancePoints * ratio
        }
    }
}
#endif
