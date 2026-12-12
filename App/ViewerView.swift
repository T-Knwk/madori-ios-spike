import SwiftUI
import RealityKit
import UIKit
import Combine

// 歩く視点の入力（左下のスティック）。x=右、y=前
final class WalkInput: ObservableObject {
    var vec = SIMD2<Float>(0, 0)
    // 階段室の中にいるか、今いる階（0=1階）。階の移動ボタンの表示に使う
    @Published var nearStairs = false
    @Published var level = 0
    var changeLevel: (() -> Void)?
    // 光の計算（焼き込み）の状態と、あり／なしの切替
    @Published var bakeText = "光を計算中…"
    @Published var bakeReady = false
    @Published var bakeOn = true
    var toggleBake: (() -> Void)?
}

enum ViewMode: String, CaseIterable, Identifiable {
    case floor1, floor2, exterior, ldk, walk

    var id: String { rawValue }

    var label: String {
        switch self {
        case .floor1: return "1階"
        case .floor2: return "2階"
        case .exterior: return "外観"
        case .ldk: return "LDK"
        case .walk: return "歩く"
        }
    }
}

struct ViewerView: UIViewRepresentable {
    let plan: Plan3D
    var mode: ViewMode
    let walk: WalkInput

    func makeCoordinator() -> Coordinator { Coordinator(plan: plan, walk: walk) }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(red: 0.87, green: 0.89, blue: 0.89, alpha: 1))
        context.coordinator.attach(view)
        if #available(iOS 18.0, *) {
            // 空の色から環境光を作る（影の中が沈みすぎないように）
            Task { @MainActor in
                if let img = Tex.sky(), let env = try? await EnvironmentResource(equirectangular: img) {
                    view.environment.background = .skybox(env)
                    view.environment.lighting.resource = env
                    view.environment.lighting.intensityExponent = 0.15
                    context.coordinator.ambientLoaded()
                }
            }
        }
        context.coordinator.apply(mode)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.apply(mode)
    }

    final class Coordinator: NSObject {
        private let scene: BuiltScene
        private let camera = PerspectiveCamera()
        private var current: ViewMode?
        private var orbit = true
        private var target = SIMD3<Float>(0, 0, 0)
        private var eye = SIMD3<Float>(0, 0, 0)
        private var distance: Float = 17
        private var yaw: Float = 0
        private var pitch: Float = 0.9
        private var pinchStart: Float = 17
        private let walk: WalkInput
        private var updateSub: Cancellable?

        private let plan: Plan3D
        private var bakedLevels: [Entity] = []
        private var bakedCeilings: [Entity] = []
        private weak var arView: ARView?

        // 焼き込みの面と明るさが揃うよう、焼き込みありのときは環境光を弱める
        private func syncAmbient() {
            arView?.environment.lighting.intensityExponent = bakeShown ? 0.0 : 0.15
        }

        // 俯瞰（1階・2階）では焼き込みを使わない。天井がある前提の陰が、天井を外した絵では不自然に見えるため
        private var bakeShown: Bool {
            walk.bakeReady && walk.bakeOn && current != .floor1 && current != .floor2
        }

        // 焼き込みの面の表示を、今の視点と切替の状態に合わせる。
        // 天井は、元の板と重なるとちらつくので、焼き込みを見せる間は元の板を隠す
        private func syncBake() {
            let on = bakeShown
            for e in bakedLevels + bakedCeilings { e.isEnabled = on }
            for (i, ce) in scene.ceilings.enumerated() {
                for child in ce.children where !(i < bakedCeilings.count && child === bakedCeilings[i]) {
                    child.isEnabled = !(on && i < bakedCeilings.count)
                }
            }
            syncAmbient()
        }

        init(plan: Plan3D, walk: WalkInput) {
            scene = SceneBuilder.build(plan)
            self.walk = walk
            self.plan = plan
        }

        // 光の回り込みを裏で計算し、終わったら床・壁・天井に貼る
        private func startBake() {
            let baker = LightBaker(plan: plan)
            let texels = baker.texelCount
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let t0 = Date()
                baker.bake()
                let sec = Date().timeIntervalSince(t0)
                DispatchQueue.main.async {
                    guard let self else { return }
                    let made = baker.buildOverlays()
                    self.bakedLevels = made.levels
                    self.bakedCeilings = made.ceilings
                    for (i, e) in made.levels.enumerated() where i < self.scene.levels.count { self.scene.levels[i].addChild(e) }
                    for (i, e) in made.ceilings.enumerated() where i < self.scene.ceilings.count { self.scene.ceilings[i].addChild(e) }
                    self.walk.bakeText = String(format: "光の計算 %.1f秒・%d万マス", sec, texels / 10000)
                    self.walk.bakeReady = true
                    self.walk.bakeOn = true
                    self.syncBake()
                }
            }
        }

        func ambientLoaded() { syncAmbient() }

        private func toggleBake() {
            guard walk.bakeReady else { return }
            walk.bakeOn.toggle()
            syncBake()
        }

        private var walkLevel = 0
        private let bodyRadius: Float = 0.22

        // 体（円）が壁に当たるか
        private func blocked(_ x: Float, _ z: Float) -> Bool {
            guard walkLevel < scene.solids.count else { return false }
            for r in scene.solids[walkLevel] {
                let nx = min(max(x, r.x), r.z), nz = min(max(z, r.y), r.w)
                let dx = x - nx, dz = z - nz
                if dx * dx + dz * dz < bodyRadius * bodyRadius { return true }
            }
            return false
        }

        // 毎フレーム: スティックの向きに歩く（壁に当たったら壁沿いに滑る）、階の高さへなめらかに移る
        private func tick(_ dt: Float) {
            guard current == .walk else { return }
            var moved = false
            let v = walk.vec
            if simd_length(v) > 0.02 {
                let f = SIMD3<Float>(sin(yaw), 0, cos(yaw))
                let r = SIMD3<Float>(-f.z, 0, f.x)
                let d = (f * v.y + r * v.x) * 1.8 * dt
                if !blocked(eye.x + d.x, eye.z + d.z) {
                    eye.x += d.x; eye.z += d.z; moved = true
                } else if !blocked(eye.x + d.x, eye.z) {
                    eye.x += d.x; moved = true
                } else if !blocked(eye.x, eye.z + d.z) {
                    eye.z += d.z; moved = true
                }
            }
            let ty = (walkLevel < scene.levelY.count ? scene.levelY[walkLevel] : 0) + 1.5
            if abs(ty - eye.y) > 0.002 {
                eye.y += (ty - eye.y) * min(1, dt * 3.5); moved = true
            }
            if moved { updateCamera() }
            var inStairs = false
            if walkLevel < scene.stairRects.count, let s = scene.stairRects[walkLevel] {
                inStairs = eye.x > s.x - 0.15 && eye.x < s.z + 0.15 && eye.z > s.y - 0.15 && eye.z < s.w + 0.15
            }
            if walk.nearStairs != inStairs { walk.nearStairs = inStairs }
        }

        private func toggleLevel() {
            guard current == .walk, scene.levelY.count > 1 else { return }
            walkLevel = walkLevel == 0 ? 1 : 0
            walk.level = walkLevel
        }

        func attach(_ view: ARView) {
            arView = view
            let anchor = AnchorEntity(world: .zero)
            anchor.addChild(scene.root)
            anchor.addChild(camera)

            let sun = DirectionalLight()
            sun.light.intensity = 4000
            sun.light.color = UIColor(red: 1.0, green: 0.95, blue: 0.88, alpha: 1)
            sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 40, depthBias: 3)
            let c = scene.center
            sun.look(at: c, from: c + SIMD3<Float>(-7, 13, 10), relativeTo: nil)
            anchor.addChild(sun)

            view.scene.addAnchor(anchor)
            walk.changeLevel = { [weak self] in self?.toggleLevel() }
            walk.toggleBake = { [weak self] in self?.toggleBake() }
            startBake()
            updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
                self?.tick(Float(e.deltaTime))
            }
            view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(onPan(_:))))
            view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:))))
        }

        func apply(_ mode: ViewMode) {
            guard mode != current else { return }
            current = mode
            syncBake()
            let c = scene.center
            let showAll = mode != .floor1
            for (i, lv) in scene.levels.enumerated() { lv.isEnabled = showAll || i == 0 }
            let inside = mode == .ldk || mode == .walk
            let withCeiling = mode == .exterior || inside
            for (i, cp) in scene.caps.enumerated() {
                cp.isEnabled = (mode == .floor1 && i == 0) || (mode == .floor2 && i == scene.caps.count - 1)
            }
            for (i, ce) in scene.ceilings.enumerated() {
                ce.isEnabled = withCeiling || (mode == .floor2 && i < scene.ceilings.count - 1)
            }
            scene.roof.isEnabled = mode == .exterior || inside
            scene.interiorLights.isEnabled = inside

            switch mode {
            case .floor1:
                orbit = true; target = c; distance = 17.5; yaw = -0.35; pitch = 0.95
                camera.camera.fieldOfViewInDegrees = 42
            case .floor2:
                orbit = true; target = c + SIMD3<Float>(0, 2.8, 0); distance = 17.5; yaw = -0.35; pitch = 0.95
                camera.camera.fieldOfViewInDegrees = 42
            case .exterior:
                orbit = true; target = c + SIMD3<Float>(0, 2.6, 0); distance = 24; yaw = -0.65; pitch = 0.1
                camera.camera.fieldOfViewInDegrees = 38
            case .ldk:
                orbit = false; eye = scene.ldkEye
                let dir = simd_normalize(scene.ldkLook - scene.ldkEye)
                yaw = atan2(dir.x, dir.z); pitch = asin(dir.y)
                camera.camera.fieldOfViewInDegrees = 80
            case .walk:
                orbit = false; eye = scene.walkEye
                yaw = scene.walkYaw; pitch = -0.05
                walkLevel = 0; walk.level = 0
                camera.camera.fieldOfViewInDegrees = 96
            }
            updateCamera()
        }

        private func direction() -> SIMD3<Float> {
            SIMD3<Float>(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
        }

        private func updateCamera() {
            if orbit {
                camera.look(at: target, from: target + direction() * distance, relativeTo: nil)
            } else {
                camera.look(at: eye + direction(), from: eye, relativeTo: nil)
            }
        }

        @objc private func onPan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            g.setTranslation(.zero, in: g.view)
            let sign: Float = orbit ? -1 : 1
            yaw += sign * Float(t.x) * 0.006
            pitch += (orbit ? 1 : -1) * Float(t.y) * 0.006
            pitch = orbit ? min(max(pitch, 0.05), 1.5) : min(max(pitch, -1.2), 1.2)
            updateCamera()
        }

        @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
            guard orbit else { return }
            if g.state == .began { pinchStart = distance }
            distance = min(max(pinchStart / Float(g.scale), 4), 60)
            updateCamera()
        }
    }
}
