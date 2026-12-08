import SwiftUI
import RealityKit
import UIKit
import Combine

// 歩く視点の入力（左下のスティック）。x=右、y=前
final class WalkInput: ObservableObject {
    var vec = SIMD2<Float>(0, 0)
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
                    view.environment.lighting.intensityExponent = 0.6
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

        init(plan: Plan3D, walk: WalkInput) {
            scene = SceneBuilder.build(plan)
            self.walk = walk
        }

        // 毎フレーム、スティックの向きに歩く（壁の当たり判定はまだない）
        private func tick(_ dt: Float) {
            guard current == .walk else { return }
            let v = walk.vec
            guard simd_length(v) > 0.02 else { return }
            let f = SIMD3<Float>(sin(yaw), 0, cos(yaw))
            let r = SIMD3<Float>(-f.z, 0, f.x)
            eye += (f * v.y + r * v.x) * 1.6 * dt
            updateCamera()
        }

        func attach(_ view: ARView) {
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
            updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
                self?.tick(Float(e.deltaTime))
            }
            view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(onPan(_:))))
            view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:))))
        }

        func apply(_ mode: ViewMode) {
            guard mode != current else { return }
            current = mode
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
                camera.camera.fieldOfViewInDegrees = 62
            case .walk:
                orbit = false; eye = scene.walkEye
                yaw = scene.walkYaw; pitch = -0.05
                camera.camera.fieldOfViewInDegrees = 66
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
