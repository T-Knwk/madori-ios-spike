import RealityKit
import UIKit

// 間取りデータから 3D の部品を組み立てる。RealityKit の座標は x=東、y=上、z=南（＝ -北）。
struct BuiltScene {
    let root = Entity()
    var levels: [Entity] = []
    var ceilings: [Entity] = []
    var caps: [Entity] = []
    let roof = Entity()
    let interiorLights = Entity()
    var center = SIMD3<Float>(0, 0, 0)
    var ldkEye = SIMD3<Float>(0, 1.35, 0)
    var ldkLook = SIMD3<Float>(0, 1.0, 0)
    var walkEye = SIMD3<Float>(0, 1.5, 0)
    var walkYaw: Float = 0
    // 歩く視点用: 階ごとの「通れない四角」(minX, minZ, maxX, maxZ)、階段室の四角、床の高さ
    var solids: [[SIMD4<Float>]] = []
    var stairRects: [SIMD4<Float>?] = []
    var levelY: [Float] = []
    var topHeight: Float = 5.2
}

enum SceneBuilder {
    static func m(_ mm: Double) -> Float { Float(mm / 1000.0) }

    static func mat(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, rough: Float = 0.8, metal: Bool = false) -> SimpleMaterial {
        SimpleMaterial(color: UIColor(red: r, green: g, blue: b, alpha: 1),
                       roughness: MaterialScalarParameter(floatLiteral: rough), isMetallic: metal)
    }

    static let wallMat = mat(0.96, 0.95, 0.93, rough: 0.92)
    static let woodFloor = mat(0.84, 0.73, 0.59, rough: 0.55)
    static let tileFloor = mat(0.82, 0.80, 0.77, rough: 0.35)
    static let slab = mat(0.84, 0.83, 0.80, rough: 0.95)
    // 天井は環境光だけだとくすむので、少しだけ自ら光らせて白さを保つ
    static let ceilingMat: Material = {
        var p = PhysicallyBasedMaterial()
        p.baseColor = .init(tint: UIColor(red: 0.95, green: 0.95, blue: 0.94, alpha: 1))
        p.roughness = 0.95
        p.emissiveColor = .init(color: UIColor(red: 1.0, green: 0.99, blue: 0.97, alpha: 1))
        p.emissiveIntensity = 0.6
        return p
    }()
    static let baseboardMat = mat(0.90, 0.89, 0.86, rough: 0.5)
    static let shadowTex = Tex.texture(Tex.softShadow(), raw: true)
    static let oakTex = Tex.texture(Tex.planks(base: (0.80, 0.66, 0.48), rows: 6))
    static let tableTop: Material = textured(oakTex, fallback: UIColor(red: 0.85, green: 0.72, blue: 0.55, alpha: 1), rough: 0.45, repeatU: 1, repeatV: 0.6)

    // 家具の足元の影（縁がぼけた半透明の板）
    static func shadowBlob(w: Float, d: Float) -> Entity? {
        guard let tex = shadowTex else { return nil }
        var u = UnlitMaterial()
        u.color = .init(tint: .black)
        u.blending = .transparent(opacity: .init(scale: 0.5, texture: .init(tex)))
        let e = ModelEntity(mesh: .generatePlane(width: w, depth: d), materials: [u])
        e.position.y = 0.031
        return e
    }

    // 壁のうち、歩いて通れない部分を四角で返す（窓は通れない、ドアや開口は通れる）
    static func solidRects(_ w: Wall) -> [SIMD4<Float>] {
        let t = max(m(w.t), 0.1), c = m(w.c)
        let ext: Float = w.ext ? t / 2 : 0
        var ranges: [(Float, Float)] = []
        var s = m(w.a) - ext
        for sp in w.spans {
            ranges.append((s, m(sp.s0)))
            if sp.kind == "window" { ranges.append((m(sp.s0), m(sp.s1))) }
            s = m(sp.s1)
        }
        ranges.append((s, m(w.b) + ext))
        return ranges.filter { $0.1 - $0.0 > 0.001 }.map { r in
            w.o == "h"
                ? SIMD4<Float>(r.0, -c - t / 2, r.1, -c + t / 2)
                : SIMD4<Float>(c - t / 2, -r.1, c + t / 2, -r.0)
        }
    }
    static let oak = mat(0.85, 0.72, 0.55, rough: 0.6)
    static let walnut = mat(0.48, 0.35, 0.25, rough: 0.55)
    static let white = mat(0.98, 0.98, 0.97, rough: 0.3)
    static let greige = mat(0.72, 0.68, 0.63, rough: 0.5)
    static let capMat = mat(0.42, 0.41, 0.40, rough: 0.9)
    static let plankTex = Tex.texture(Tex.planks(base: (0.87, 0.78, 0.65), rows: 10))
    static let tileTex = Tex.texture(Tex.tiles())
    static let fabricTex = Tex.texture(Tex.speckle(base: (0.80, 0.77, 0.73), spread: 0.10, count: 9000))
    static let rugTex = Tex.texture(Tex.speckle(base: (0.66, 0.62, 0.57), spread: 0.30, count: 60000))

    static func textured(_ tex: TextureResource?, fallback: UIColor, rough: Float, repeatU: Float, repeatV: Float) -> PhysicallyBasedMaterial {
        var p = PhysicallyBasedMaterial()
        if let tex {
            p.baseColor = .init(tint: .white, texture: .init(tex))
            p.textureCoordinateTransform = .init(scale: SIMD2<Float>(repeatU, repeatV))
        } else {
            p.baseColor = .init(tint: fallback)
        }
        p.roughness = .init(floatLiteral: rough)
        return p
    }

    static let fabric: Material = textured(fabricTex, fallback: UIColor(red: 0.79, green: 0.76, blue: 0.72, alpha: 1), rough: 1.0, repeatU: 2, repeatV: 2)
    static let rug: Material = textured(rugTex, fallback: UIColor(red: 0.89, green: 0.87, blue: 0.82, alpha: 1), rough: 1.0, repeatU: 2, repeatV: 2)
    static let sage = mat(0.60, 0.64, 0.60, rough: 0.95)
    static let linen = mat(0.95, 0.94, 0.91, rough: 0.95)
    static let dark = mat(0.16, 0.16, 0.17, rough: 0.4)
    static let steel = mat(0.79, 0.80, 0.81, rough: 0.3, metal: true)
    static let green = mat(0.37, 0.49, 0.31, rough: 0.85)
    static let pot = mat(0.91, 0.89, 0.85, rough: 0.6)
    static let ground = mat(0.72, 0.75, 0.65, rough: 1.0)
    static let roofMat = mat(0.23, 0.23, 0.23, rough: 0.7)

    static var glass: PhysicallyBasedMaterial {
        var g = PhysicallyBasedMaterial()
        g.baseColor = .init(tint: UIColor(red: 0.81, green: 0.89, blue: 0.92, alpha: 1))
        g.roughness = 0.05
        g.blending = .transparent(opacity: 0.25)
        return g
    }

    static func box(_ w: Float, _ h: Float, _ d: Float, _ material: Material, _ x: Float, _ y: Float, _ z: Float) -> ModelEntity {
        let e = ModelEntity(mesh: .generateBox(width: w, height: h, depth: d), materials: [material])
        e.position = SIMD3<Float>(x, y, z)
        return e
    }

    static func rbox(_ w: Float, _ h: Float, _ d: Float, _ r: Float, _ material: Material, _ x: Float, _ y: Float, _ z: Float) -> ModelEntity {
        let e = ModelEntity(mesh: .generateBox(width: w, height: h, depth: d, cornerRadius: min(r, min(w, min(h, d)) / 2 - 0.001)), materials: [material])
        e.position = SIMD3<Float>(x, y, z)
        return e
    }

    static func build(_ plan: Plan3D) -> BuiltScene {
        var scene = BuiltScene()
        let xs = plan.levels.flatMap { $0.rooms.flatMap { [$0.x, $0.x + $0.w] } }
        let ys = plan.levels.flatMap { $0.rooms.flatMap { [$0.y, $0.y + $0.h] } }
        let bx0 = m(xs.min() ?? 0), bx1 = m(xs.max() ?? 0), by0 = m(ys.min() ?? 0), by1 = m(ys.max() ?? 0)
        let cx = (bx0 + bx1) / 2, cz = -(by0 + by1) / 2
        scene.center = SIMD3<Float>(cx, 0, cz)

        for (idx, lv) in plan.levels.enumerated() {
            let root = Entity()
            root.position.y = m(lv.z)
            let ceil = Entity()
            let caps = Entity()
            let h = m(lv.ceil)
            let isTop = idx == plan.levels.count - 1

            for rm in lv.rooms {
                if idx > 0 && rm.type == "stairs" { continue }
                let wet = ["bath", "washroom", "toilet", "entry"].contains(rm.type)
                let rx = m(rm.x + rm.w / 2), rz = -m(rm.y + rm.h / 2)
                let floorMat: Material = wet
                    ? textured(tileTex, fallback: UIColor(red: 0.82, green: 0.80, blue: 0.77, alpha: 1), rough: 0.35, repeatU: m(rm.w) / 1.2, repeatV: m(rm.h) / 1.2)
                    : textured(plankTex, fallback: UIColor(red: 0.84, green: 0.73, blue: 0.59, alpha: 1), rough: 0.5, repeatU: m(rm.w) / 1.5, repeatV: m(rm.h) / 1.5)
                root.addChild(box(m(rm.w), 0.02, m(rm.h), floorMat, rx, 0.01, rz))
                root.addChild(box(m(rm.w), 0.2, m(rm.h), slab, rx, -0.1, rz))
                ceil.addChild(box(m(rm.w), 0.02, m(rm.h), ceilingMat, rx, h + 0.01, rz))
            }
            for w in lv.walls {
                root.addChild(wall(w, height: (w.ext && !isTop) ? m(lv.story) : h, caps: caps))
            }
            for f in lv.furniture {
                let fe = furniture(f)
                if f.cat != "rug", let sh = shadowBlob(w: m(f.w) + 0.3, d: m(f.d) + 0.3) { fe.addChild(sh) }
                root.addChild(fe)
            }
            scene.solids.append(lv.walls.flatMap { solidRects($0) })
            scene.levelY.append(m(lv.z))
            let stairRoom = lv.rooms.first(where: { $0.type == "stairs" }) ?? plan.levels.first?.rooms.first(where: { $0.type == "stairs" })
            scene.stairRects.append(stairRoom.map { SIMD4<Float>(m($0.x), -m($0.y + $0.h), m($0.x + $0.w), -m($0.y)) })
            for st in lv.stairs {
                if let rm = lv.rooms.first(where: { $0.id == st.room }) {
                    root.addChild(stairs(rm, steps: st.steps ?? 14, story: m(lv.story)))
                }
            }
            root.addChild(ceil)
            root.addChild(caps)
            scene.caps.append(caps)
            scene.root.addChild(root)
            scene.levels.append(root)
            scene.ceilings.append(ceil)
        }

        if let top = plan.levels.last {
            let y = m(top.z + top.ceil)
            scene.topHeight = y + 0.5
            // 天井の板と面が重なるとちらつくので、屋根まわりは少し上に離す
            scene.roof.addChild(box(bx1 - bx0 + 0.16, 0.25, by1 - by0 + 0.16, wallMat, cx, y + 0.125 + 0.04, cz))
            scene.roof.addChild(box(bx1 - bx0 + 0.6, 0.18, by1 - by0 + 0.6, roofMat, cx, y + 0.34, cz))
        }
        scene.root.addChild(scene.roof)
        scene.root.addChild(box(60, 0.02, 60, ground, cx, -0.21, cz))

        // 屋外: 南のウッドデッキ、生け垣、木
        let deck = mat(0.62, 0.52, 0.42, rough: 0.85)
        let hedge = mat(0.36, 0.47, 0.30, rough: 0.95)
        let leaf2 = mat(0.47, 0.58, 0.36, rough: 0.95)
        scene.root.addChild(box(bx1 - bx0, 0.04, 1.8, deck, cx, -0.04, -by0 + 0.9 + 0.08))
        scene.root.addChild(box(bx1 - bx0 + 14, 1.1, 0.7, hedge, cx, 0.35, -by0 + 6.5))
        scene.root.addChild(box(0.7, 1.5, by1 - by0 + 12, hedge, bx0 - 6, 0.55, cz))
        scene.root.addChild(box(0.7, 1.5, by1 - by0 + 12, hedge, bx1 + 7, 0.55, cz))
        var rng = Tex.Rng()
        for (tx, tz, ts) in [(bx0 - 5.5, -by0 + 2.0, Float(1.0)), (cx + 0.5, -by0 + 5.2, 1.25), (bx1 + 3.5, -by0 + 4.0, 0.9),
                             (bx0 - 4.5, cz + 1.0, 1.1), (bx1 + 5.0, cz - 1.5, 1.2), (cx - 4.0, -by0 + 9.5, 1.5), (cx + 5.5, -by0 + 10.0, 1.4)] {
            let tree = Entity()
            tree.addChild(box(0.22 * ts, 2.6 * ts, 0.22 * ts, walnut, 0, 1.3 * ts - 0.2, 0))
            for i in 0..<6 {
                let ball = ModelEntity(mesh: .generateSphere(radius: (0.9 + Float(rng.next()) * 0.6) * ts), materials: [i % 2 == 0 ? green : leaf2])
                ball.position = SIMD3<Float>((Float(rng.next()) - 0.5) * 1.8 * ts, (2.8 + Float(rng.next()) * 1.6) * ts, (Float(rng.next()) - 0.5) * 1.8 * ts)
                tree.addChild(ball)
            }
            tree.position = SIMD3<Float>(tx, 0, tz)
            scene.root.addChild(tree)
        }

        if let lv = plan.levels.first, let ldk = lv.rooms.first(where: { $0.type == "ldk" }) {
            let kit = lv.rooms.first(where: { $0.type == "kitchen" }) ?? ldk
            scene.ldkEye = SIMD3<Float>(m(ldk.x + ldk.w * 0.22), 1.4, -m(ldk.y + ldk.h - 350))
            scene.ldkLook = SIMD3<Float>(m(ldk.x + ldk.w * 0.57), 0.9, -m(ldk.y + ldk.h * 0.18))
            // 歩く視点は玄関から。玄関がなければ LDK の中央
            let start = lv.rooms.first(where: { $0.type == "entry" }) ?? ldk
            scene.walkEye = SIMD3<Float>(m(start.x + start.w / 2), 1.5, -m(start.y + start.h / 2))
            // 最初はホール（なければ LDK）のほうを向く
            let ahead = lv.rooms.first(where: { $0.type == "hall" }) ?? ldk
            let toward = SIMD3<Float>(m(ahead.x + ahead.w / 2), 1.5, -m(ahead.y + ahead.h / 2)) - scene.walkEye
            scene.walkYaw = atan2(toward.x, toward.z)
            _ = kit
            let warm = UIColor(red: 1.0, green: 0.91, blue: 0.80, alpha: 1)
            for rm in [ldk, kit] {
                // 天井のダウンライト（下向き）と、天井にむらを作らない低い位置の補助光
                let nx = max(1, Int((rm.w / 2500).rounded())), ny = max(1, Int((rm.h / 2500).rounded()))
                for i in 0..<nx {
                    for j in 0..<ny {
                        let px = m(rm.x + rm.w * (Double(i) + 0.5) / Double(nx)), pz = -m(rm.y + rm.h * (Double(j) + 0.5) / Double(ny))
                        let sp = SpotLight()
                        sp.light.intensity = 6000
                        sp.light.innerAngleInDegrees = 50
                        sp.light.outerAngleInDegrees = 85
                        sp.light.attenuationRadius = 6
                        sp.light.color = warm
                        let from = SIMD3<Float>(px, m(lv.ceil) - 0.05, pz)
                        sp.look(at: SIMD3<Float>(px, 0, pz + 0.001), from: from, relativeTo: nil)
                        scene.interiorLights.addChild(sp)
                    }
                }
                let fill = PointLight()
                fill.light.intensity = 2500
                fill.light.attenuationRadius = 8
                fill.light.color = warm
                fill.position = SIMD3<Float>(m(rm.x + rm.w / 2), 1.5, -m(rm.y + rm.h / 2))
                scene.interiorLights.addChild(fill)
            }
        }
        scene.root.addChild(scene.interiorLights)
        return scene
    }

    // 壁。建具の開口を抜き、窓にはガラスと枠を入れる
    static func wall(_ w: Wall, height: Float, caps: Entity) -> Entity {
        let g = Entity()
        let t = m(w.t)
        let ext: Float = w.ext ? t / 2 : 0
        let c = m(w.c)
        let horizontal = w.o == "h"

        func piece(_ s0: Float, _ s1: Float, _ y0: Float, _ y1: Float, _ material: Material, thick: Float) {
            guard s1 - s0 > 0.001, y1 - y0 > 0.001 else { return }
            let len = s1 - s0, mid = (s0 + s1) / 2, cy = (y0 + y1) / 2
            if horizontal {
                g.addChild(box(len, y1 - y0, thick, material, mid, cy, -c))
            } else {
                g.addChild(box(thick, y1 - y0, len, material, c, cy, -mid))
            }
            // 巾木（壁の足元の細い帯）
            if thick > 0.05, y0 < 0.001, y1 > 0.5 {
                if horizontal {
                    g.addChild(box(len, 0.06, thick + 0.016, baseboardMat, mid, 0.05, -c))
                } else {
                    g.addChild(box(thick + 0.016, 0.06, len, baseboardMat, c, 0.05, -mid))
                }
            }
            // 俯瞰で壁の切り口が分かるよう、壁の上端に濃い色のふたを置く
            if thick > 0.05, abs(y1 - height) < 0.001 {
                if horizontal {
                    caps.addChild(box(len, 0.012, thick, capMat, mid, y1 + 0.006, -c))
                } else {
                    caps.addChild(box(thick, 0.012, len, capMat, c, y1 + 0.006, -mid))
                }
            }
        }

        var s = m(w.a) - ext
        let end = m(w.b) + ext
        for sp in w.spans {
            let a = m(sp.s0), b = m(sp.s1)
            piece(s, a, 0, height, wallMat, thick: t)
            if sp.kind == "window" {
                let sill = m(sp.sill ?? 900), head = min(m(sp.head ?? 2000), height)
                piece(a, b, 0, sill, wallMat, thick: t)
                piece(a, b, head, height, wallMat, thick: t)
                piece(a, b, sill, head, glass, thick: 0.01)
                piece(a, b, sill, sill + 0.035, dark, thick: 0.07)
                piece(a, b, head - 0.035, head, dark, thick: 0.07)
                piece(a, a + 0.035, sill, head, dark, thick: 0.07)
                piece(b - 0.035, b, sill, head, dark, thick: 0.07)
                piece((a + b) / 2 - 0.015, (a + b) / 2 + 0.015, sill, head, dark, thick: 0.07)
            } else if sp.kind != "open" {
                piece(a, b, min(2.0, height), height, wallMat, thick: t)
            }
            s = b
        }
        piece(s, end, 0, height, wallMat, thick: t)
        return g
    }

    // 実物に近い家具モデル（USDZ）。読み込めなければ nil を返し、呼び出し側は簡略な形で代用する
    static var modelCache: [String: Entity] = [:]
    static func model(_ name: String, fitWidth: Float? = nil, fitHeight: Float? = nil) -> Entity? {
        if modelCache[name] == nil {
            guard let url = Bundle.main.url(forResource: name, withExtension: "usdz"),
                  let loaded = try? Entity.load(contentsOf: url) else {
                print("model \(name): 読み込めません")
                return nil
            }
            modelCache[name] = loaded
        }
        guard let e = modelCache[name]?.clone(recursive: true) else { return nil }
        let b = e.visualBounds(relativeTo: nil)
        guard b.extents.x > 0.001, b.extents.y > 0.001 else { return nil }
        let k: Float = fitWidth.map { $0 / b.extents.x } ?? fitHeight.map { $0 / b.extents.y } ?? 1
        e.scale = e.scale * k
        e.position = SIMD3<Float>(-b.center.x * k, -b.min.y * k, -b.center.z * k)
        let holder = Entity()
        holder.addChild(e)
        print("model \(name): size \(b.extents) scale \(k)")
        return holder
    }

    // 置き場所（幅 w × 奥行 d）に収まるよう、向きと大きさを合わせる
    static func modelFit(_ name: String, w: Float, d: Float) -> Entity? {
        guard let base = model(name) else { return nil }
        let b = base.visualBounds(relativeTo: nil)
        var ex = b.extents.x, ez = b.extents.z
        guard ex > 0.001, ez > 0.001 else { return nil }
        if (ex < ez) != (w < d) {
            base.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 1, 0))
            swap(&ex, &ez)
        }
        let k = min(w / ex, d / ez)
        base.scale = SIMD3<Float>(repeating: k)
        let outer = Entity()
        outer.addChild(base)
        return outer
    }

    // 家具（簡略な形）。ローカル座標: 正面は -y（three.js 版と同じ）
    static func furniture(_ f: Furn) -> Entity {
        let g = Entity()
        let w = m(f.w), d = m(f.d), h = m(f.h)
        func add(_ bw: Float, _ bh: Float, _ bd: Float, _ material: Material, _ lx: Float, _ ly: Float, _ lz: Float) {
            g.addChild(box(bw, bh, bd, material, lx, ly + bh / 2, -lz))
        }
        func radd(_ bw: Float, _ bh: Float, _ bd: Float, _ r: Float, _ material: Material, _ lx: Float, _ ly: Float, _ lz: Float) {
            g.addChild(rbox(bw, bh, bd, r, material, lx, ly + bh / 2, -lz))
        }
        switch f.cat ?? "" {
        case "sofa":
            if let sofa = model("GlamVelvetSofa", fitWidth: w) {
                g.addChild(sofa)
                break
            }
            radd(w, 0.26, d, 0.05, fabric, 0, 0.1, 0)
            radd(w, 0.42, 0.2, 0.07, fabric, 0, 0.34, d / 2 - 0.1)
            radd(0.18, 0.24, d, 0.07, fabric, -w / 2 + 0.09, 0.34, 0)
            radd(0.18, 0.24, d, 0.07, fabric, w / 2 - 0.09, 0.34, 0)
            let cw = (w - 0.4) / 2
            for sx: Float in [-1, 1] { radd(cw - 0.02, 0.14, d - 0.26, 0.05, fabric, sx * cw / 2, 0.34, -0.1) }
            for sx: Float in [-1, 1] { for sz: Float in [-1, 1] { add(0.03, 0.1, 0.03, walnut, sx * (w / 2 - 0.08), 0, sz * (d / 2 - 0.08)) } }
        case "table":
            if let t = modelFit("modern_coffee_table_01", w: w, d: d) {
                g.addChild(t)
                break
            }
            add(w, 0.04, d, oak, 0, h - 0.04, 0)
            for a: Float in [-1, 1] { for b: Float in [-1, 1] { add(0.04, h - 0.04, 0.04, oak, a * (w / 2 - 0.06), 0, b * (d / 2 - 0.06)) } }
        case "rug":
            add(w, 0.012, d, rug, 0, 0, 0)
        case "dining":
            let tw = min(w, 1.5), td: Float = 0.85
            add(tw, 0.035, td, tableTop, 0, 0.685, 0)
            for a: Float in [-1, 1] { for b: Float in [-1, 1] { add(0.05, 0.685, 0.05, oak, a * (tw / 2 - 0.08), 0, b * (td / 2 - 0.08)) } }
            for b: Float in [-1, 1] { for a: Float in [-1, 1] {
                let cx = a * tw / 4, cy = b * (td / 2 + 0.28)
                if let chair = model("dining_chair_02") {
                    chair.position = SIMD3<Float>(cx, 0, -(cy - b * 0.06))
                    if b < 0 { chair.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0)) }
                    g.addChild(chair)
                    continue
                }
                add(0.44, 0.04, 0.42, walnut, cx, 0.42, cy)
                add(0.44, 0.34, 0.035, walnut, cx, 0.46, cy + b * 0.2)
                for p: Float in [-1, 1] { for q: Float in [-1, 1] { add(0.03, 0.42, 0.03, walnut, cx + p * 0.19, 0, cy + q * 0.18) } }
            } }
        case "kitchen":
            add(w, 0.77, d, greige, 0, 0.05, 0)
            add(w + 0.01, 0.05, d + 0.01, white, 0, 0.82, 0)
            add(w - 0.04, 0.05, d - 0.08, dark, 0, 0, 0)
            add(0.5, 0.01, 0.4, dark, -w / 4, 0.87, 0)
            add(0.6, 0.02, 0.42, steel, w / 5, 0.86, 0)
        case "fridge":
            add(w, h, d, steel, 0, 0, 0)
        case "tv":
            if let cab = modelFit("modern_wooden_cabinet", w: w, d: d) {
                g.addChild(cab)
                let top = cab.visualBounds(relativeTo: nil).max.y
                add(min(1.25, w), 0.72, 0.04, dark, 0, top + 0.03, 0.05)
                break
            }
            add(w, 0.4, d, oak, 0, 0, 0)
            add(min(1.25, w), 0.72, 0.04, dark, 0, 0.45, 0.05)
        case "plant":
            if let plant = model("potted_plant_01", fitWidth: max(w, d) * 1.1) {
                g.addChild(plant)
                break
            }
            add(0.32, 0.36, 0.32, pot, 0, 0, 0)
            let leaves = ModelEntity(mesh: .generateSphere(radius: 0.33), materials: [green])
            leaves.position = SIMD3<Float>(0, 0.95, 0)
            leaves.scale = SIMD3<Float>(1, 1.5, 1)
            g.addChild(leaves)
        case "side_table":
            if let t = modelFit("side_table_01", w: w, d: d) {
                g.addChild(t)
                break
            }
            add(w, max(h, 0.02), d, oak, 0, 0, 0)
        case "bath":
            add(w, 0.02, d, white, 0, 0, 0)
            add(w - 0.04, 0.55, 0.78, white, 0, 0, d / 2 - 0.41)
        case "toilet":
            add(0.38, 0.38, 0.55, white, 0, 0, 0.05)
            add(0.42, 0.4, 0.2, white, 0, 0.38, d / 2 - 0.12)
        case "vanity":
            add(w, 0.8, d, oak, 0, 0, 0)
            add(w, 0.05, d, white, 0, 0.8, 0)
            add(w, 0.9, 0.03, steel, 0, 0.9, d / 2 - 0.02)
        case "washer":
            add(w, h, d, white, 0, 0, 0)
        case "bed":
            add(w, 0.28, d, oak, 0, 0, 0)
            radd(w - 0.04, 0.2, d - 0.06, 0.06, white, 0, 0.28, -0.02)
            radd(w - 0.02, 0.08, d * 0.6, 0.035, sage, 0, 0.46, -d * 0.18)
            for sx: Float in (w > 1.2 ? [-1, 1] : [0]) { radd(0.5, 0.1, 0.32, 0.045, linen, sx * w / 4, 0.48, d / 2 - 0.25) }
            add(w, 0.5, 0.05, oak, 0, 0.28, d / 2 - 0.025)
        case "desk":
            add(w, 0.03, d * 0.6, oak, 0, 0.69, 0)
            for a: Float in [-1, 1] { add(0.03, 0.69, d * 0.6, oak, a * (w / 2 - 0.02), 0, 0) }
        default:
            add(w, max(h, 0.02), d, oak, 0, 0, 0)
        }
        g.position = SIMD3<Float>(m(f.x), 0, -m(f.y))
        g.orientation = simd_quatf(angle: Float(f.rot) * .pi / 180, axis: SIMD3<Float>(0, 1, 0))
        return g
    }

    // U 型の階段（簡略形）
    static func stairs(_ rm: Room, steps: Int, story: Float) -> Entity {
        let g = Entity()
        let x0 = m(rm.x), y0 = m(rm.y), w = m(rm.w), d = m(rm.h)
        let rise = story / Float(steps), hw = w / 2
        let land: Float = 0.9, run = (d - land) / 6
        var k: Float = 0
        for i in 0..<6 {
            let hh = rise * (k + 1)
            g.addChild(box(hw - 0.02, hh, run, oak, x0 + hw / 2, hh / 2, -(y0 + run * Float(i) + run / 2)))
            k += 1
        }
        let lh = rise * (k + 2)
        g.addChild(box(w - 0.02, lh, land, oak, x0 + w / 2, lh / 2, -(y0 + d - land / 2)))
        k += 2
        for i in 0..<6 {
            let hh = rise * (k + 1)
            g.addChild(box(hw - 0.02, hh, run, oak, x0 + hw + hw / 2, hh / 2, -(y0 + d - land - run * Float(i) - run / 2)))
            k += 1
        }
        return g
    }
}
