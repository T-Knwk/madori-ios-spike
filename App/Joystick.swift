import SwiftUI

// 歩く視点用のスティック。上に倒すと前へ進む
struct Joystick: View {
    let input: WalkInput
    @State private var knob: CGSize = .zero
    private let reach: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.2)).frame(width: 124, height: 124)
            Circle().fill(Color.white.opacity(0.92)).frame(width: 54, height: 54).offset(knob)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    var x = v.translation.width, y = v.translation.height
                    let len = (x * x + y * y).squareRoot()
                    if len > reach { x *= reach / len; y *= reach / len }
                    knob = CGSize(width: x, height: y)
                    input.vec = SIMD2<Float>(Float(x / reach), Float(-y / reach))
                }
                .onEnded { _ in
                    knob = .zero
                    input.vec = SIMD2<Float>(0, 0)
                }
        )
        .accessibilityLabel("移動")
        .accessibilityHint("倒した向きに歩きます")
    }
}
