import CoreGraphics
import RealityKit
import UIKit

// 画像ファイルを持たずに、質感用の画像をその場で描く
enum Tex {
    struct Rng {
        var s: UInt64 = 7
        mutating func next() -> CGFloat {
            s = (s &* 6364136223846793005) &+ 1442695040888963407
            return CGFloat((s >> 33) % 10000) / 10000
        }
    }

    static func image(width: Int, height: Int, _ draw: (CGContext, CGFloat, CGFloat) -> Void) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(ctx, CGFloat(width), CGFloat(height))
        return ctx.makeImage()
    }

    static func texture(_ image: CGImage?, raw: Bool = false) -> TextureResource? {
        guard let image else { return nil }
        return try? TextureResource.generate(from: image, options: .init(semantic: raw ? .raw : .color))
    }

    // フローリング。base は板の基本色（0〜1）
    static func planks(base: (CGFloat, CGFloat, CGFloat), rows: Int) -> CGImage? {
        image(width: 1024, height: 1024) { g, w, h in
            var r = Rng()
            let rh = h / CGFloat(rows)
            for i in 0..<rows {
                let y = CGFloat(i) * rh
                var x = -r.next() * 300
                while x < w {
                    let len = 260 + r.next() * 260
                    let k = (r.next() - 0.5) * 0.07
                    g.setFillColor(red: base.0 + k, green: base.1 + k, blue: base.2 + k * 0.8, alpha: 1)
                    g.fill(CGRect(x: x, y: y, width: len, height: rh))
                    for s in 0..<7 {
                        g.setStrokeColor(red: 0.42, green: 0.30, blue: 0.18, alpha: 0.04 + r.next() * 0.05)
                        g.setLineWidth(1)
                        let yy = y + 3 + CGFloat(s) * (rh - 6) / 7
                        g.move(to: CGPoint(x: x, y: yy))
                        g.addCurve(to: CGPoint(x: x + len, y: yy + 1),
                                   control1: CGPoint(x: x + len * 0.3, y: yy + 1.5),
                                   control2: CGPoint(x: x + len * 0.6, y: yy - 1.5))
                        g.strokePath()
                    }
                    g.setFillColor(red: 0.42, green: 0.30, blue: 0.18, alpha: 0.35)
                    g.fill(CGRect(x: x, y: y, width: 1.2, height: rh))
                    x += len
                }
                g.setFillColor(red: 0.42, green: 0.30, blue: 0.18, alpha: 0.45)
                g.fill(CGRect(x: 0, y: y, width: w, height: 1.2))
            }
        }
    }

    // タイル（4×4 枚）
    static func tiles() -> CGImage? {
        image(width: 512, height: 512) { g, w, h in
            var r = Rng()
            g.setFillColor(red: 0.74, green: 0.72, blue: 0.69, alpha: 1)
            g.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let s = w / 4
            for i in 0..<4 {
                for j in 0..<4 {
                    let k = (r.next() - 0.5) * 0.03
                    g.setFillColor(red: 0.84 + k, green: 0.82 + k, blue: 0.79 + k, alpha: 1)
                    g.fill(CGRect(x: CGFloat(i) * s + 2, y: CGFloat(j) * s + 2, width: s - 4, height: s - 4))
                }
            }
        }
    }

    // 布・ラグ用の細かい粒
    static func speckle(base: (CGFloat, CGFloat, CGFloat), spread: CGFloat, count: Int) -> CGImage? {
        image(width: 512, height: 512) { g, w, h in
            var r = Rng()
            g.setFillColor(red: base.0, green: base.1, blue: base.2, alpha: 1)
            g.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for _ in 0..<count {
                let k = (r.next() - 0.5) * spread
                g.setFillColor(red: base.0 + k, green: base.1 + k, blue: base.2 + k, alpha: 1)
                let s = 0.8 + r.next() * 1.6
                g.fill(CGRect(x: r.next() * w, y: r.next() * h, width: s, height: s))
            }
        }
    }

    // 家具の足元に置く、縁のぼけた影（黒＋透明度）
    static func softShadow() -> CGImage? {
        image(width: 128, height: 128) { g, w, h in
            g.clear(CGRect(x: 0, y: 0, width: w, height: h))
            // 白＋透明度で濃さを表す（不透明度の画像として使う）
            g.setShadow(offset: .zero, blur: 16, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            g.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            g.fill(CGRect(x: 30, y: 30, width: w - 60, height: h - 60))
        }
    }

    // 環境光用の空（正距円筒図法、上が天頂）
    static func sky() -> CGImage? {
        image(width: 2048, height: 1024) { g, w, h in
            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let colors = [
                CGColor(srgbRed: 0.93, green: 0.92, blue: 0.90, alpha: 1),
                CGColor(srgbRed: 0.90, green: 0.90, blue: 0.87, alpha: 1),
                CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1),
                CGColor(srgbRed: 0.80, green: 0.88, blue: 0.98, alpha: 1),
            ] as CFArray
            let stops: [CGFloat] = [0, 0.48, 0.52, 1]
            if let grad = CGGradient(colorsSpace: space, colors: colors, locations: stops) {
                g.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
            }
            // 地平線に遠くの木立を描く（窓の外が単色にならないように）
            var r = Rng()
            for layer in 0..<2 {
                let base = h * 0.5 - 2, amp: CGFloat = layer == 0 ? 26 : 14
                g.setFillColor(red: layer == 0 ? 0.56 : 0.44, green: layer == 0 ? 0.66 : 0.56, blue: layer == 0 ? 0.55 : 0.42, alpha: 1)
                g.move(to: CGPoint(x: 0, y: base))
                var x: CGFloat = 0
                while x <= w {
                    g.addLine(to: CGPoint(x: x, y: base + amp * (0.45 + 0.55 * r.next())))
                    x += 10 + r.next() * 22
                }
                g.addLine(to: CGPoint(x: w, y: base))
                g.closePath()
                g.fillPath()
            }
        }
    }
}
