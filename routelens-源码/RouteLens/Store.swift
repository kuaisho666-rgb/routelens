import Foundation
import SwiftUI
import Combine

@MainActor
final class Store: ObservableObject {

    // 设置
    @Published var apiKey: String = ""

    // 输入
    @Published var originText: String = ""
    @Published var destText: String = ""
    /// 选中的策略，默认跑这四档
    @Published var selected: Set<Int> = [32, 33, 1, 36]

    // 输出
    @Published var resolvedOrigin: ResolvedPlace?
    @Published var resolvedDest: ResolvedPlace?
    @Published var options: [RouteOption] = []

    /// 从搜索/定位选中的点，跑的时候直接用，不再去 geocode
    @Published var originPick: ResolvedPlace?
    @Published var destPick: ResolvedPlace?

    // 途经点
    @Published var waypointCandidates: [POI] = []
    @Published var waypointOptionID: UUID?
    @Published var verifyText: String?
    @Published var chosenWaypoint: POI?

    // 状态
    @Published var loading: Bool = false
    @Published var statusText: String = ""
    @Published var errorMessage: String?
    @Published var lastRunAt: Date?

    init() {
        self.apiKey = UserDefaults.standard.string(forKey: "amapKey") ?? ""
    }

    /// Key 只存本机 UserDefaults，不上传任何地方
    func saveKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = trimmed
        UserDefaults.standard.set(trimmed, forKey: "amapKey")
    }

    // MARK: - 选点

    func pick(_ place: ResolvedPlace, asOrigin: Bool) {
        if asOrigin {
            originText = place.name
            originPick = place
        } else {
            destText = place.name
            destPick = place
        }
    }

    /// 定位当前位置 → 逆地理换成看得懂的地址
    func useCurrentLocation(_ coord: Coord, asOrigin: Bool) async {
        guard !apiKey.isEmpty else {
            errorMessage = "先填高德 Key"
            return
        }
        let client = AmapClient(key: apiKey)
        if let place = try? await client.regeoPlace(coord) {
            pick(place, asOrigin: asOrigin)
        } else {
            let raw = ResolvedPlace(query: coord.param, name: coord.param, coord: coord, level: "坐标", address: "")
            pick(raw, asOrigin: asOrigin)
        }
    }

    var cheapest: RouteOption? { options.first { $0.isCheapest } }
    var fastest: RouteOption? { options.first { $0.isFastest } }

    /// 最快的耗时（分钟），用于算「每小时省多少」
    var baselineMinutes: Double { fastest?.path.minutes ?? 0 }

    var updatedText: String {
        guard let d = lastRunAt else { return "" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    // MARK: - 主流程（可反复调用 = 实时刷新）

    func run() async {
        errorMessage = nil
        guard !apiKey.isEmpty else {
            errorMessage = "先去「设置」填高德 Web 服务 Key"
            return
        }
        guard !originText.trimmingCharacters(in: .whitespaces).isEmpty,
              !destText.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "起点和终点都要填"
            return
        }
        guard !selected.isEmpty else {
            errorMessage = "至少选一个策略"
            return
        }

        loading = true
        options = []
        waypointCandidates = []
        verifyText = nil
        chosenWaypoint = nil

        do {
            let client = AmapClient(key: apiKey)

            statusText = "定位起点…"
            let o: ResolvedPlace
            if let p = originPick, p.query == originText {
                o = p
            } else {
                o = try await client.resolve(originText)
            }
            resolvedOrigin = o
            try? await Task.sleep(nanoseconds: 350_000_000)

            statusText = "定位终点…"
            let d: ResolvedPlace
            if let p = destPick, p.query == destText {
                d = p
            } else {
                d = try await client.resolve(destText)
            }
            resolvedDest = d
            try? await Task.sleep(nanoseconds: 350_000_000)

            var all: [RouteOption] = []
            // 32 推荐 / 33 躲避拥堵 / 1 费用优先 / 36 少收费 / 35 不走高速
            for s in selected.sorted() {
                statusText = "枚举 \(strategyLabel(s))…"
                let paths = try await client.drivingWithRetry(origin: o.coord, destination: d.coord, strategy: s)
                for (i, p) in paths.enumerated() {
                    all.append(RouteOption(strategy: s, indexInStrategy: i, path: p))
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }

            guard !all.isEmpty else { throw AmapError.empty }

            mark(&all)
            options = all.sorted { lhs, rhs in
                if lhs.path.tolls != rhs.path.tolls { return lhs.path.tolls < rhs.path.tolls }
                return lhs.path.duration < rhs.path.duration
            }
            lastRunAt = Date()
            statusText = ""
        } catch {
            if let le = error as? LocalizedError, let desc = le.errorDescription {
                errorMessage = desc
            } else {
                errorMessage = error.localizedDescription
            }
        }

        loading = false
    }

    func strategyLabel(_ s: Int) -> String {
        switch s {
        case 32: return "高德推荐"
        case 33: return "躲避拥堵"
        case 1:  return "费用优先"
        case 36: return "少收费"
        case 35: return "不走高速"
        case 2:  return "常规最快"
        default: return "策略\(s)"
        }
    }

    /// 标出最快 / 最便宜。
    /// 「最便宜」只在耗时不超过最快 1.5 倍的方案里选 —— 否则 0 元的十小时国道会被当成最便宜，
    /// 那是坑，不是省钱。
    private func mark(_ list: inout [RouteOption]) {
        guard !list.isEmpty else { return }

        var fastIdx = 0
        for i in 1..<list.count where list[i].path.duration < list[fastIdx].path.duration {
            fastIdx = i
        }
        list[fastIdx].isFastest = true

        let minDur = list[fastIdx].path.duration
        var cheapIdx: Int? = nil
        for i in list.indices where list[i].path.duration <= minDur * 1.5 {
            if cheapIdx == nil || list[i].path.tolls < list[cheapIdx!].path.tolls {
                cheapIdx = i
            }
        }
        if let c = cheapIdx { list[c].isCheapest = true }
    }

    // MARK: - 途经点候选

    /// 沿目标方案的折线搜服务区，筛「距主线 <2km」
    func findWaypoints(for option: RouteOption) async {
        guard !apiKey.isEmpty else { return }
        loading = true
        statusText = "沿主线搜服务区…"
        waypointCandidates = []
        verifyText = nil
        chosenWaypoint = nil
        waypointOptionID = option.id

        let client = AmapClient(key: apiKey)
        let line = option.path.polyline
        let samples = Geo.sample(line, every: 60_000)

        var found: [POI] = []
        var seen = Set<String>()
        for (i, s) in samples.enumerated() {
            if i > 0 { try? await Task.sleep(nanoseconds: 400_000_000) }
            guard let list = try? await client.around(center: s, keywords: "服务区", radius: 5000) else { continue }
            for p in list {
                guard !seen.contains(p.name) else { continue }
                let d = Geo.distance(from: p.coord, toPolyline: line)
                guard d < 2000 else { continue }
                seen.insert(p.name)
                var poi = p
                poi.distanceToLine = d
                found.append(poi)
            }
        }

        waypointCandidates = found.sorted { $0.distanceToLine < $1.distanceToLine }
        statusText = found.isEmpty ? "没搜到主线上的服务区" : ""
        loading = false
    }

    /// 加途经点重算，里程与收费两数都对上才算复现
    func verify(waypoint: POI, for option: RouteOption) async {
        guard !apiKey.isEmpty, let o = resolvedOrigin, let d = resolvedDest else { return }
        loading = true
        statusText = "验证途经点…"
        defer { loading = false }

        let client = AmapClient(key: apiKey)
        guard let paths = try? await client.driving(origin: o.coord,
                                                     destination: d.coord,
                                                     strategy: 32,
                                                     waypoints: [waypoint.coord]),
              let p = paths.first else {
            verifyText = "验证失败：没返回路线"
            return
        }

        let dKm = p.km - option.path.km
        let dToll = p.tolls - option.path.tolls
        let ok = abs(dKm) <= 5 && abs(dToll) <= 10
        if ok { chosenWaypoint = waypoint }

        let sign = { (v: Double) -> String in v >= 0 ? "+\(String(format: "%.1f", v))" : String(format: "%.1f", v) }
        verifyText = """
        \(waypoint.name)
        里程 \(String(format: "%.1f", p.km)) km（\(sign(dKm))） 收费 \(String(format: "%.0f", p.tolls)) 元（\(sign(dToll))）
        \(ok ? "✅ 复现成功，已选中，可直接带去高德" : "⚠️ 对不上：可能选错方向侧，或这个点不在引擎期望的走廊上")
        """
    }
}
