import SwiftUI

@main
struct MadoriSpikeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var mode: ViewMode = ContentView.initialMode()
    private let plan = Plan3D.loadSample()
    @StateObject private var walk = WalkInput()

    var body: some View {
        VStack(spacing: 0) {
            ViewerView(plan: plan, mode: mode, walk: walk)
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .bottomLeading) {
                    if mode == .walk {
                        Joystick(input: walk).padding(24)
                    }
                }
                .overlay(alignment: .topLeading) {
                    Button { walk.toggleBake?() } label: {
                        Text(walk.bakeReady ? (walk.bakeOn ? walk.bakeText + "（あり）" : "光の計算（なし）") : walk.bakeText)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Color.black.opacity(0.6))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .padding(.leading, 16)
                    .padding(.top, 8)
                    .accessibilityHint("押すと、光の計算のあり・なしを切り替えます")
                }
                .overlay(alignment: .bottomTrailing) {
                    if mode == .walk && walk.nearStairs {
                        Button(walk.level == 0 ? "2階へ上がる" : "1階へ下りる") { walk.changeLevel?() }
                            .font(.system(size: 17, weight: .semibold))
                            .padding(.horizontal, 20)
                            .frame(minHeight: 52)
                            .background(Color.black.opacity(0.78))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .padding(24)
                    }
                }
            Picker("視点", selection: $mode) {
                ForEach(ViewMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding()
        }
    }

    // 起動引数 `-view exterior` で最初の視点を選べる（CI の撮影用）
    static func initialMode() -> ViewMode {
        if let s = UserDefaults.standard.string(forKey: "view"), let m = ViewMode(rawValue: s) {
            return m
        }
        return .floor1
    }
}
