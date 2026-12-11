import Foundation

// MARK: - 坐标

struct Coord: Hashable {
    var lon: Double
    var lat: Double

    /// 高德要求的 `经度,纬度` 串
    var param: String { String(format: "%.6f,%.6f", lon, lat) }

    /// 近似平面距离（米），只用于短距离比较，够用
    func meters(to other: Coord) -> Double {
        let latAvg = (lat + other.lat) / 2 * .pi / 180
        let dx = (other.lon - lon) * 111_320 * cos(latAvg)
        let dy = (other.lat - lat) * 110_540
        return sqrt(dx * dx + dy * dy)
    }
}

// MARK: - 高德返回的宽松取值
// 高德 API 的坑：数字常常是字符串；没有值的字段返回空数组 `[]` 或空串。
// 所以一律走这套宽松解析，避免一棵树因为一个字段类型不对整段崩掉。

enum J {
    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    static func dbl(_ v: Any?) -> Double {
        if let n = v as? NSNumber { return n.doubleValue }
        return Double(str(v)) ?? 0
    }

    static func int(_ v: Any?) -> Int { Int(dbl(v)) }

    static func dict(_ v: Any?) -> [String: Any] { (v as? [String: Any]) ?? [:] }

    static func list(_ v: Any?) -> [[String: Any]] { (v as? [[String: Any]]) ?? [] }
}

// MARK: - 路线

struct CityInfo: Hashable {
    var name: String
    var adcode: String
}

struct RouteStep {
    var instruction: String
    var roadName: String
    var distance: Double
    var tolls: Double
    var cities: [CityInfo]
    var polyline: [Coord]
}

struct RoutePath {
    var distance: Double        // 米
    var duration: Double        // 秒
    var tolls: Double           // 元
    var tollDistance: Double    // 米
    var trafficLights: Int
    var steps: [RouteStep]
    var corridor: [CityInfo]    // 途经城市，保序去重
    var polyline: [Coord]

    var km: Double { distance / 1000 }
    var minutes: Double { duration / 60 }
    var tollKm: Double { tollDistance / 1000 }

    /// 每公里收费（只算收费里程）
    var rate: Double { tollKm > 0 ? tolls / tollKm : 0 }

    var corridorText: String {
        corridor.isEmpty ? "—" : corridor.map { $0.name }.joined(separator: " → ")
    }

    /// 硬约束 5：分段累加自校验
    var tollsSumOfSteps: Double { steps.reduce(0) { $0 + $1.tolls } }

    var tollsMatch: Bool { abs(tollsSumOfSteps - tolls) < 2 }
}

struct RouteOption: Identifiable {
    let id = UUID()
    var strategy: Int
    var indexInStrategy: Int
    var path: RoutePath
    var isCheapest: Bool = false
    var isFastest: Bool = false

    var strategyName: String {
        switch strategy {
        case 32: return "高德推荐"
        case 1:  return "费用优先"
        case 35: return "不走高速"
        case 36: return "少收费"
        case 2:  return "常规最快"
        default: return "策略 \(strategy)"
        }
    }

    var title: String { "\(strategyName) · 第 \(indexInStrategy + 1) 条" }
}

// MARK: - 地点

struct ResolvedPlace {
    var query: String
    var name: String
    var coord: Coord
    var level: String
    var address: String

    /// 硬约束 1：只有 `道路` 级不可用，必须补 POI 精确化
    var needsRefine: Bool { level == "道路" }
}

struct POI: Identifiable {
    let id = UUID()
    var name: String
    var coord: Coord
    var address: String
    var distanceToLine: Double = 0
}

// MARK: - 天气

struct WeatherRow: Identifiable {
    let id = UUID()
    var city: String
    var adcode: String
    var day: String
    var night: String
    var tmin: Int
    var tmax: Int
    var wind: String
    var omCode: Int?
    var omPrecip: Double?
    var omTmin: Double?
    var omTmax: Double?
    var conflict: Bool = false

    var tempText: String { "\(tmin)~\(tmax)℃" }
}

// MARK: - 错误

enum AmapError: LocalizedError {
    case badURL
    case decode
    case api(code: String, info: String)
    case notFound
    case empty

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "URL 拼错了"
        case .decode:
            return "返回解析失败"
        case .api(let code, let info):
            switch code {
            case "10001": return "Key 无效（\(code)）。服务平台要选「Web 服务」。"
            case "10003", "10044": return "今日额度用完了（\(code)），明天再跑。"
            case "10004", "10021": return "并发超限（\(code)），稍后重试。"
            case "10009": return "Key 平台不匹配（\(code)），要 Web 服务类型。"
            default: return "高德返回 \(code)：\(info)"
            }
        case .notFound:
            return "没找到这个地址，写详细点（带城市/区/路名）"
        case .empty:
            return "四档策略都没返回路线"
        }
    }
}
