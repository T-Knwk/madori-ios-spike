import Foundation

// madori-studio の自動補完結果を書き出したもの。単位は mm、x=東、y=北。
struct Plan3D: Decodable {
    let title: String
    let levels: [Level]

    static func loadSample() -> Plan3D {
        guard let url = Bundle.main.url(forResource: "sample_plan3d", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let plan = try? JSONDecoder().decode(Plan3D.self, from: data) else {
            fatalError("sample_plan3d.json を読み込めません")
        }
        return plan
    }
}

struct Level: Decodable {
    let level: Int
    let z: Double
    let ceil: Double
    let story: Double
    let rooms: [Room]
    let walls: [Wall]
    let furniture: [Furn]
    let stairs: [Stair]
}

struct Room: Decodable {
    let id: String
    let name: String
    let type: String
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

struct Wall: Decodable {
    let o: String
    let c: Double
    let a: Double
    let b: Double
    let t: Double
    let ext: Bool
    let spans: [Span]
}

struct Span: Decodable {
    let s0: Double
    let s1: Double
    let kind: String
    let sill: Double?
    let head: Double?
}

struct Furn: Decodable {
    let id: String
    let cat: String?
    let x: Double
    let y: Double
    let rot: Double
    let w: Double
    let d: Double
    let h: Double
}

struct Stair: Decodable {
    let room: String
    let steps: Int?
}
