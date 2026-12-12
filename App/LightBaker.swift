import CoreGraphics
import Foundation
import RealityKit
import UIKit
import simd

// 光の回り込みを事前に計算して、床・壁・天井に「焼き込む」。
// 太陽と空からの光を、面ごとの細かいマス目で光線を飛ばして求める（跳ね返りを 2 回まで追う）。
// 計算は端末の CPU だけで行い、結果は画像にして面の上に貼る。

struct BakeBox {
    var lo: SIMD3<Float>
    var hi: SIMD3<Float>
    var albedo: SIMD3<Float>
}

struct BakeSurface {
    var o: SIMD3<Float>          // 左下の角
    var u: SIMD3<Float>          // 横の辺（長さつき）
    var v: SIMD3<Float>          // 縦の辺（長さつき）
    var albedo: SIMD3<Float>
    var level: Int
    var isCeiling = false
    var floorKind = 0            // 0=単色, 1=フローリング, 2=タイル
    var nx = 2
    var ny = 2
    var pixels: [SIMD3<Float>] = []
    // 面のうち実際に貼る範囲（u0, u1, v0, v1。0〜1）。空なら全面。
    // 壁は開口で分かれていても 1 枚の画像を共有し、継ぎ目で明るさが変わらないようにする
    var quads: [SIMD4<Float>] = []
}

final class LightBaker {
    private(set) var surfaces: [BakeSurface] = []
    private var boxes: [BakeBox] = []
    // 部屋の天井の照明（位置）。窓のない部屋が真っ暗にならないようにする
    private var lamps: [SIMD3<Float>] = []
    private let lampI = SIMD3<Float>(0.95, 0.85, 0.70)
    let levelY: [Float]

    // 1m あたりのマス目の数、1 マスあたりの光線の本数
    private let texelsPerMeter: Float = 10
    private let samples = 144       // 跳ね返ってくる光を測る光線の本数
    private let sunSamples = 8      // 太陽が見えるかを測る光線の本数
    private let toSun = simd_normalize(SIMD3<Float>(-7, 13, 10))
    private let sunI = SIMD3<Float>(6.2, 5.8, 5.1)

    init(plan: Plan3D) {
        let m = SceneBuilder.m
        levelY = plan.levels.map { m($0.z) }
        let wallA = SIMD3<Float>(0.86, 0.85, 0.83)
        let ceilA = SIMD3<Float>(0.90, 0.90, 0.89)
        let woodA = SIMD3<Float>(0.70, 0.58, 0.44)
        let tileA = SIMD3<Float>(0.72, 0.70, 0.67)

        let xs = plan.levels.flatMap { $0.rooms.flatMap { [$0.x, $0.x + $0.w] } }
        let ys = plan.levels.flatMap { $0.rooms.flatMap { [$0.y, $0.y + $0.h] } }
        let bx0 = m(xs.min() ?? 0), bx1 = m(xs.max() ?? 0), by0 = m(ys.min() ?? 0), by1 = m(ys.max() ?? 0)

        // 地面
        boxes.append(BakeBox(lo: SIMD3<Float>(-40, -1, -40), hi: SIMD3<Float>(60, -0.2, 40), albedo: SIMD3<Float>(0.45, 0.50, 0.36)))

        for (idx, lv) in plan.levels.enumerated() {
            let y = m(lv.z)
            let h = m(lv.ceil)
            let isTop = idx == plan.levels.count - 1

            for rm in lv.rooms {
                if idx > 0 && rm.type == "stairs" { continue }
                let x0 = m(rm.x), x1 = m(rm.x + rm.w), zS = -m(rm.y), zN = -m(rm.y + rm.h)
                let wet = ["bath", "washroom", "toilet", "entry"].contains(rm.type)
                let fa = wet ? tileA : woodA
                boxes.append(BakeBox(lo: SIMD3<Float>(x0, y - 0.2, zN), hi: SIMD3<Float>(x1, y + 0.02, zS), albedo: fa))
                boxes.append(BakeBox(lo: SIMD3<Float>(x0, y + h, zN), hi: SIMD3<Float>(x1, y + h + 0.02, zS), albedo: ceilA))
                let ln = max(1, Int((m(rm.w) / 2.6).rounded())), lm = max(1, Int((m(rm.h) / 2.6).rounded()))
                for li in 0..<ln {
                    for lj in 0..<lm {
                        lamps.append(SIMD3<Float>(x0 + (x1 - x0) * (Float(li) + 0.5) / Float(ln), y + h - 0.15, zS + (zN - zS) * (Float(lj) + 0.5) / Float(lm)))
                    }
                }
                // 床（上向き）: 南西の角から、東へ u、北へ v
                surfaces.append(BakeSurface(o: SIMD3<Float>(x0, y + 0.026, zS), u: SIMD3<Float>(x1 - x0, 0, 0), v: SIMD3<Float>(0, 0, zN - zS),
                                            albedo: fa, level: idx, floorKind: wet ? 2 : 1))
                // 天井（下向き）: 北西の角から、東へ u、南へ v
                surfaces.append(BakeSurface(o: SIMD3<Float>(x0, y + h - 0.003, zN), u: SIMD3<Float>(x1 - x0, 0, 0), v: SIMD3<Float>(0, 0, zS - zN),
                                            albedo: ceilA, level: idx, isCeiling: true))
            }

            for w in lv.walls {
                let height: Float = (w.ext && !isTop) ? m(lv.story) : h
                let t = m(w.t), c = m(w.c)
                let ext: Float = w.ext ? t / 2 : 0
                var pieces: [(Float, Float, Float, Float)] = []
                var s = m(w.a) - ext
                for sp in w.spans {
                    let a = m(sp.s0), b = m(sp.s1)
                    pieces.append((s, a, 0, height))
                    if sp.kind == "window" {
                        let sill = m(sp.sill ?? 900), head = min(m(sp.head ?? 2000), height)
                        pieces.append((a, b, 0, sill))
                        pieces.append((a, b, head, height))
                    } else if sp.kind != "open" {
                        pieces.append((a, b, min(2.0, height), height))
                    }
                    s = b
                }
                pieces.append((s, m(w.b) + ext, 0, height))
                let e: Float = 0.006
                let a0 = m(w.a) - ext, b0 = m(w.b) + ext
                guard b0 - a0 > 0.05, height > 0.05 else { continue }
                let solid = pieces.filter { $0.1 - $0.0 > 0.02 && $0.3 - $0.2 > 0.02 }
                for (s0, s1, y0, y1) in solid {
                    if w.o == "h" {
                        boxes.append(BakeBox(lo: SIMD3<Float>(s0, y + y0, -c - t / 2), hi: SIMD3<Float>(s1, y + y1, -c + t / 2), albedo: wallA))
                    } else {
                        boxes.append(BakeBox(lo: SIMD3<Float>(c - t / 2, y + y0, -s1), hi: SIMD3<Float>(c + t / 2, y + y1, -s0), albedo: wallA))
                    }
                }
                // 直交する壁が突き当たる位置で、壁の面を区切る。
                // 区切らないと、隣の部屋の明るさが角からにじんで見える
                var cutsFront: [Float] = [], cutsBack: [Float] = []
                for w2 in lv.walls where w2.o != w.o {
                    let p = m(w2.c), lo2 = m(w2.a), hi2 = m(w2.b)
                    guard p > a0 + 0.05, p < b0 - 0.05 else { continue }
                    if w.o == "h" {
                        if lo2 < c - 0.05 && hi2 > c - 0.2 { cutsFront.append(p) }   // 南側から突き当たる
                        if hi2 > c + 0.05 && lo2 < c + 0.2 { cutsBack.append(p) }    // 北側から
                    } else {
                        if hi2 > c + 0.05 && lo2 < c + 0.2 { cutsFront.append(p) }   // 東側から
                        if lo2 < c - 0.05 && hi2 > c - 0.2 { cutsBack.append(p) }    // 西側から
                    }
                }
                for (isFront, cuts) in [(true, cutsFront), (false, cutsBack)] {
                    let bounds = [a0] + cuts.sorted() + [b0]
                    for k in 0..<(bounds.count - 1) {
                        let p = bounds[k], q = bounds[k + 1], len = q - p
                        guard len > 0.05 else { continue }
                        var surf: BakeSurface
                        if w.o == "h" {
                            surf = isFront
                                ? BakeSurface(o: SIMD3<Float>(p, y, -c + t / 2 + e), u: SIMD3<Float>(len, 0, 0), v: SIMD3<Float>(0, height, 0), albedo: wallA, level: idx)   // 南の面
                                : BakeSurface(o: SIMD3<Float>(q, y, -c - t / 2 - e), u: SIMD3<Float>(-len, 0, 0), v: SIMD3<Float>(0, height, 0), albedo: wallA, level: idx)  // 北の面
                        } else {
                            surf = isFront
                                ? BakeSurface(o: SIMD3<Float>(c + t / 2 + e, y, -p), u: SIMD3<Float>(0, 0, -len), v: SIMD3<Float>(0, height, 0), albedo: wallA, level: idx)  // 東の面
                                : BakeSurface(o: SIMD3<Float>(c - t / 2 - e, y, -q), u: SIMD3<Float>(0, 0, len), v: SIMD3<Float>(0, height, 0), albedo: wallA, level: idx)   // 西の面
                        }
                        for (s0, s1, y0, y1) in solid {
                            let c0 = max(s0, p), c1 = min(s1, q)
                            guard c1 - c0 > 0.02 else { continue }
                            surf.quads.append(isFront
                                ? SIMD4<Float>((c0 - p) / len, (c1 - p) / len, y0 / height, y1 / height)
                                : SIMD4<Float>((q - c1) / len, (q - c0) / len, y0 / height, y1 / height))
                        }
                        if !surf.quads.isEmpty { surfaces.append(surf) }
                    }
                }
            }

            // 家具は外形の箱として影を落とす
            for f in lv.furniture where f.cat != "rug" && f.cat != "plant" {
                let turned = Int((f.rot / 90).rounded()) % 2 != 0
                let hw = m(turned ? f.d : f.w) / 2, hd = m(turned ? f.w : f.d) / 2
                let fh = max(m(f.h), 0.05)
                boxes.append(BakeBox(lo: SIMD3<Float>(m(f.x) - hw, y + 0.03, -m(f.y) - hd), hi: SIMD3<Float>(m(f.x) + hw, y + fh, -m(f.y) + hd),
                                     albedo: SIMD3<Float>(0.55, 0.52, 0.48)))
            }
        }
        if let top = plan.levels.last {
            let ty = m(top.z + top.ceil)
            boxes.append(BakeBox(lo: SIMD3<Float>(bx0 - 0.3, ty + 0.02, -by1 - 0.3), hi: SIMD3<Float>(bx1 + 0.3, ty + 0.45, -by0 + 0.3), albedo: wallA))
        }

        for i in surfaces.indices {
            surfaces[i].nx = min(max(Int((simd_length(surfaces[i].u) * texelsPerMeter).rounded(.up)), 2), 256)
            surfaces[i].ny = min(max(Int((simd_length(surfaces[i].v) * texelsPerMeter).rounded(.up)), 2), 128)
        }
    }

    // MARK: 光線

    private struct Rng {
        var s: UInt32
        mutating func next() -> Float {
            s ^= s << 13; s ^= s >> 17; s ^= s << 5
            return Float(s & 0xFFFFFF) / Float(0x1000000)
        }
    }

    // いちばん近い箱との交点。返り値は（箱の番号, 距離, 面の向き）
    @inline(__always)
    private func hit(_ bx: UnsafeBufferPointer<BakeBox>, _ ro: SIMD3<Float>, _ rd: SIMD3<Float>, _ maxT: Float) -> (Int, Float, SIMD3<Float>) {
        let inv = SIMD3<Float>(1, 1, 1) / rd
        var best = maxT
        var bi = -1
        var bn = SIMD3<Float>(0, 0, 0)
        for i in 0..<bx.count {
            let t1 = (bx[i].lo - ro) * inv
            let t2 = (bx[i].hi - ro) * inv
            let tn = simd_min(t1, t2), tf = simd_max(t1, t2)
            let tmin = max(tn.x, max(tn.y, tn.z)), tmax = min(tf.x, min(tf.y, tf.z))
            if tmax >= tmin && tmin > 1e-4 && tmin < best {
                best = tmin
                bi = i
                if tn.x >= tn.y && tn.x >= tn.z {
                    bn = SIMD3<Float>(rd.x > 0 ? -1 : 1, 0, 0)
                } else if tn.y >= tn.z {
                    bn = SIMD3<Float>(0, rd.y > 0 ? -1 : 1, 0)
                } else {
                    bn = SIMD3<Float>(0, 0, rd.z > 0 ? -1 : 1)
                }
            }
        }
        return (bi, best, bn)
    }

    @inline(__always)
    private func occluded(_ bx: UnsafeBufferPointer<BakeBox>, _ ro: SIMD3<Float>, _ rd: SIMD3<Float>) -> Bool {
        let inv = SIMD3<Float>(1, 1, 1) / rd
        for i in 0..<bx.count {
            let t1 = (bx[i].lo - ro) * inv
            let t2 = (bx[i].hi - ro) * inv
            let tn = simd_min(t1, t2), tf = simd_max(t1, t2)
            let tmin = max(tn.x, max(tn.y, tn.z)), tmax = min(tf.x, min(tf.y, tf.z))
            if tmax >= tmin && tmax > 1e-4 && tmin < 1e6 && tmin > -1e-3 { return true }
        }
        return false
    }

    @inline(__always)
    private func sky(_ d: SIMD3<Float>) -> SIMD3<Float> {
        if d.y < 0 { return SIMD3<Float>(0.40, 0.42, 0.36) }
        let k = min(d.y * 1.4, 1)
        return SIMD3<Float>(1.0, 1.0, 1.0) * (1 - k) + SIMD3<Float>(0.78, 0.88, 1.08) * k
    }

    @inline(__always)
    private func cosine(_ n: SIMD3<Float>, _ rng: inout Rng) -> SIMD3<Float> {
        let r1 = rng.next(), r2 = rng.next()
        let phi = 2 * Float.pi * r1, r = r2.squareRoot()
        let t = abs(n.x) > 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
        let b1 = simd_normalize(simd_cross(n, t)), b2 = simd_cross(n, b1)
        return b1 * (r * cos(phi)) + b2 * (r * sin(phi)) + n * (1 - r2).squareRoot()
    }

    // 点 p（向き n）に太陽から直接届く光
    @inline(__always)
    private func sunAt(_ bx: UnsafeBufferPointer<BakeBox>, _ p: SIMD3<Float>, _ n: SIMD3<Float>, _ rng: inout Rng) -> SIMD3<Float> {
        var total = SIMD3<Float>(0, 0, 0)
        let cosSun = simd_dot(n, toSun)
        if cosSun > 0 {
            // 太陽の向きを少し散らして、影の縁をぼかす
            let jitter = SIMD3<Float>(rng.next() - 0.5, rng.next() - 0.5, rng.next() - 0.5) * 0.035
            if !occluded(bx, p + n * 0.002, simd_normalize(toSun + jitter)) { total += sunI * cosSun }
        }
        // 近くの照明から 1 つを無作為に選んで測る（全部測ると重いので、選んだ分だけ重みを掛ける）
        var near = 0
        var pick = -1
        for i in 0..<lamps.count where simd_length_squared(lamps[i] - p) < 20 {
            near += 1
            if rng.next() * Float(near) < 1 { pick = i }
        }
        if pick >= 0 {
            let to = lamps[pick] - p
            let dist = simd_length(to)
            let d2 = max(dist * dist, 0.6)   // 照明のすぐ近くだけが極端に明るくならないようにする
            let dir = to / dist
            let cosL = simd_dot(n, dir)
            if cosL > 0 {
                let (bi, _, _) = hit(bx, p + n * 0.002, dir, dist - 0.01)
                if bi < 0 { total += lampI * (cosL / d2) * Float(near) }
            }
        }
        return total
    }

    // 点 p（向き n）に、空や他の面から跳ね返って届く光。depth は跳ね返りの回数
    private func bounced(_ bx: UnsafeBufferPointer<BakeBox>, _ p: SIMD3<Float>, _ n: SIMD3<Float>, _ depth: Int, _ rng: inout Rng) -> SIMD3<Float> {
        if depth >= 2 { return SIMD3<Float>(0.10, 0.10, 0.10) }
        let d = cosine(n, &rng)
        let (bi, t, bn) = hit(bx, p + n * 0.002, d, 1e6)
        if bi < 0 { return sky(d) }
        let q = p + n * 0.002 + d * t
        return bx[bi].albedo * (sunAt(bx, q, bn, &rng) + bounced(bx, q, bn, depth + 1, &rng))
    }

    // すべての面を計算する（重い。メインスレッド以外で呼ぶ）
    func bake() {
        let count = surfaces.count
        let results = UnsafeMutablePointer<[SIMD3<Float>]>.allocate(capacity: count)
        results.initialize(repeating: [], count: count)
        let surfs = surfaces
        boxes.withUnsafeBufferPointer { bx in
            DispatchQueue.concurrentPerform(iterations: count) { si in
                let s = surfs[si]
                var rng = Rng(s: UInt32(truncatingIfNeeded: 0x9E3779B9 &* UInt32(si + 1)) | 1)
                let n = simd_normalize(simd_cross(s.u, s.v))
                let lu = simd_length(s.u), lv = simd_length(s.v)
                // 端のマスが隣の壁の中に入らないよう、少し内側で測る
                let mu = min(0.07, lu * 0.25) / lu, mv = min(0.07, lv * 0.25) / lv
                var px = [SIMD3<Float>](repeating: SIMD3<Float>(0, 0, 0), count: s.nx * s.ny)
                var direct = px
                for j in 0..<s.ny {
                    for i in 0..<s.nx {
                        let fu = min(max((Float(i) + 0.5) / Float(s.nx), mu), 1 - mu)
                        let fv = min(max((Float(j) + 0.5) / Float(s.ny), mv), 1 - mv)
                        let p = s.o + s.u * fu + s.v * fv
                        var acc = SIMD3<Float>(0, 0, 0)
                        for _ in 0..<self.samples { acc += self.bounced(bx, p, n, 0, &rng) }
                        px[j * s.nx + i] = acc / Float(self.samples)
                        var sun = SIMD3<Float>(0, 0, 0)
                        for _ in 0..<self.sunSamples { sun += self.sunAt(bx, p, n, &rng) }
                        direct[j * s.nx + i] = sun / Float(self.sunSamples)
                    }
                }
                // 跳ね返りの光はざらつくので、3×3 で 2 回ならす（太陽の直射はならさず、影の縁を保つ）
                var out = px
                for pass in 0..<2 {
                if pass == 1 { px = out }
                for j in 0..<s.ny {
                    for i in 0..<s.nx {
                        var a = SIMD3<Float>(0, 0, 0)
                        var c: Float = 0
                        for dj in -1...1 {
                            for di in -1...1 {
                                let ii = i + di, jj = j + dj
                                if ii >= 0, jj >= 0, ii < s.nx, jj < s.ny {
                                    let wgt: Float = (di == 0 && dj == 0) ? 2 : 1
                                    a += px[jj * s.nx + ii] * wgt
                                    c += wgt
                                }
                            }
                        }
                        out[j * s.nx + i] = a / c
                    }
                }
                }
                // 直射は 1 回だけ軽くならして、影の縁の階段状のギザギザを抑える
                var soft = direct
                for j in 0..<s.ny {
                    for i in 0..<s.nx {
                        var a = SIMD3<Float>(0, 0, 0)
                        var c: Float = 0
                        for dj in -1...1 {
                            for di in -1...1 {
                                let ii = i + di, jj = j + dj
                                if ii >= 0, jj >= 0, ii < s.nx, jj < s.ny {
                                    let wgt: Float = (di == 0 && dj == 0) ? 4 : ((di == 0 || dj == 0) ? 2 : 1)
                                    a += direct[jj * s.nx + ii] * wgt
                                    c += wgt
                                }
                            }
                        }
                        soft[j * s.nx + i] = a / c
                    }
                }
                for k in 0..<out.count { out[k] += soft[k] }
                results[si] = out
            }
        }
        for i in 0..<count { surfaces[i].pixels = results[i] }
        results.deinitialize(count: count)
        results.deallocate()
    }

    // MARK: 画像と面を作る（メインスレッドで呼ぶ）

    // 光の量を画面の明るさに直す（明るいところを飽和させすぎない）
    @inline(__always)
    private func tone(_ x: Float) -> Float {
        let v = max(x, 0) * 4.5
        return pow(min(v / (1 + v) * 1.12, 1), 1 / 2.2)
    }

    private func lightImage(_ s: BakeSurface, tint: SIMD3<Float>) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: s.nx * s.ny * 4)
        for j in 0..<s.ny {
            let row = s.ny - 1 - j   // 画像の上の行が v=1
            for i in 0..<s.nx {
                let p = s.pixels[j * s.nx + i]
                let k = (row * s.nx + i) * 4
                bytes[k] = UInt8(min(max(tone(p.x) * tint.x, 0), 1) * 255)
                bytes[k + 1] = UInt8(min(max(tone(p.y) * tint.y, 0), 1) * 255)
                bytes[k + 2] = UInt8(min(max(tone(p.z) * tint.z, 0), 1) * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGImage(width: s.nx, height: s.ny, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: s.nx * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    // 床は、板やタイルの模様に光の画像を掛け合わせる
    private func floorImage(_ s: BakeSurface, pattern: CGImage, tileMeters: Float) -> CGImage? {
        guard let light = lightImage(s, tint: SIMD3<Float>(1, 1, 1)) else { return nil }
        let lu = simd_length(s.u), lv = simd_length(s.v)
        let ppm: Float = min(170, 1024 / max(lu, lv))
        let w = max(Int(lu * ppm), 8), h = max(Int(lv * ppm), 8)
        return Tex.image(width: w, height: h) { g, cw, ch in
            let tile = CGFloat(tileMeters * ppm)
            g.draw(pattern, in: CGRect(x: 0, y: 0, width: tile, height: tile), byTiling: true)
            g.setBlendMode(.multiply)
            g.interpolationQuality = .high
            g.draw(light, in: CGRect(x: 0, y: 0, width: cw, height: ch))
        }
    }

    // 計算結果を貼った面を作り、階ごと（壁と床）・階ごと（天井）の入れ物に入れて返す
    func buildOverlays() -> (levels: [Entity], ceilings: [Entity]) {
        let levels = levelY.map { y -> Entity in let e = Entity(); e.position.y = -y; return e }
        let ceilings = levelY.map { y -> Entity in let e = Entity(); e.position.y = -y; return e }
        let planks = Tex.planks(base: (0.87, 0.78, 0.65), rows: 10)
        let tiles = Tex.tiles()
        for s in surfaces where !s.pixels.isEmpty {
            var image: CGImage?
            if s.floorKind == 1, let planks {
                image = floorImage(s, pattern: planks, tileMeters: 1.5)
            } else if s.floorKind == 2, let tiles {
                image = floorImage(s, pattern: tiles, tileMeters: 1.2)
            } else {
                // 単色の面は、色を先に掛けておく（表示用の色に直してから）
                let a = s.albedo
                let tint = SIMD3<Float>(pow(a.x, 1 / 2.2), pow(a.y, 1 / 2.2), pow(a.z, 1 / 2.2)) * 1.06
                image = lightImage(s, tint: tint)
            }
            guard let image, let tex = try? TextureResource.generate(from: image, options: .init(semantic: .color)) else { continue }
            var mat = UnlitMaterial()
            mat.color = .init(tint: .white, texture: .init(tex))
            var pos: [SIMD3<Float>] = []
            var uvs: [SIMD2<Float>] = []
            var idx: [UInt32] = []
            for q in (s.quads.isEmpty ? [SIMD4<Float>(0, 1, 0, 1)] : s.quads) {
                let b = UInt32(pos.count)
                for (fu, fv) in [(q.x, q.z), (q.y, q.z), (q.y, q.w), (q.x, q.w)] {
                    pos.append(s.o + s.u * fu + s.v * fv)
                    uvs.append(SIMD2<Float>(fu, fv))
                }
                idx += [b, b + 1, b + 2, b, b + 2, b + 3]
            }
            var d = MeshDescriptor(name: "baked")
            d.positions = MeshBuffers.Positions(pos)
            d.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
            d.primitives = .triangles(idx)
            guard let mesh = try? MeshResource.generate(from: [d]) else { continue }
            let e = ModelEntity(mesh: mesh, materials: [mat])
            (s.isCeiling ? ceilings : levels)[s.level].addChild(e)
        }
        return (levels, ceilings)
    }

    var texelCount: Int { surfaces.reduce(0) { $0 + $1.nx * $1.ny } }
}
