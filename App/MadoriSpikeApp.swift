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

    var body: some View {
        VStack(spacing: 0) {
            ViewerView(plan: plan, mode: mode)
                .ignoresSafeArea(edges: .top)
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
