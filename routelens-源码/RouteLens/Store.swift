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
    @Published var departDate: Date = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()

    // 输出
    @Published var resolvedOrigin: ResolvedPlace?
    @Published var resolvedDest: ResolvedPlace?
    @Published var options: [RouteOption] = []
    @Published var weatherRows: [WeatherRow] = []
    @Published var weatherOutOfWindow: Bool = false
    @Published var weatherWindow: [String] = []

    // 途经点
    @Published var waypointCandidates: [POI] = []
    @Published var waypointOptionID: UUID?
    @Published var verifyText: String?

    // 状态
    @Published var loading: Bool = false
    @Published var statusText: String = ""
    @Published var errorMessage: String?

    init() {
        self.apiKey = UserDefaults.standard.string(forKey: "amapKey") ?? ""
    }

    /// Key 只存本机 UserDefaults，不上传任何地方
    func saveKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = trimmed
        UserDefaults.standard.set(trimmed, forKey: "amapKey")
    }

    var dateString: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: departDate)
    }

    var cheapest: RouteOption? { options.first { $0.isCheapest } }

    // MARK: - 主流程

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

        loading = true
        options = []
        weatherRows = []
        waypointCandidates = []
        verifyText = nil

        do {
            let client = AmapClient(key: apiKey)

            statusText = "定位起点…"
            let o = try await client.resolve(originText)
            resolvedOrigin = o
            try? await Task.sleep(nanoseconds: 350_000_000)

            statusText = "定位终点…"
            let d = try await client.resolve(destText)
            resolvedDest = d
            try? await Task.sleep(nanoseconds: 350_000_000)

            var all: [RouteOption] = []
            for s in [32, 1, 35, 36] {
                statusText = "枚举 strategy=\(s)…"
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

            statusText = "查沿线天气…"
            await loadWeather(client: client, option: cheapest)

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

    /// 标出最便宜 / 最快
    private func mark(_ list: inout [RouteOption]) {
        guard !list.isEmpty else { return }
        var cheapIdx = 0
        var fastIdx = 0
        for i in 1..<list.count {
            if list[i].path.tolls < list[cheapIdx].path.tolls { cheapIdx = i }
            if list[i].path.duration < list[fastIdx].path.duration { fastIdx = i }
        }
        list[cheapIdx].isCheapest = true
        list[fastIdx].isFastest = true
    }

    // MARK: - 天气

    func loadWeather(client: AmapClient, option: RouteOption?) async {
        weatherRows = []
        weatherOutOfWindow = false
        weatherWindow = []

        guard let opt = option else { return }

        // 沿线城市（含终点区县，route 只到地市）
        var cities = opt.path.corridor
        if let d = resolvedDest,
           let extra = try? await client.regeoDistrict(d.coord),
           !cities.contains(where: { $0.adcode == extra.adcode }) {
            cities.append(extra)
        }
        guard !cities.isEmpty else { return }

        // 先查第一个，校验 4 天窗口
        guard let firstCasts = try? await client.forecast(adcode: cities[0].adcode),
              !firstCasts.isEmpty else { return }

        weatherWindow = firstCasts.map { J.str($0["date"]) }
        guard weatherWindow.contains(dateString) else {
            weatherOutOfWindow = true
            return
        }

        var rows: [WeatherRow] = []
        for (i, c) in cities.enumerated() {
            if i > 0 { try? await Task.sleep(nanoseconds: 350_000_000) }
            let casts: [[String: Any]]
            if i == 0 {
                casts = firstCasts
            } else {
                casts = (try? await client.forecast(adcode: c.adcode)) ?? []
            }
            guard let day = casts.first(where: { J.str($0["date"]) == dateString }) else { continue }
            rows.append(WeatherRow(
                city: c.name,
                adcode: c.adcode,
                day: J.str(day["dayweather"]),
                night: J.str(day["nightweather"]),
                tmin: J.int(day["nighttemp"]),
                tmax: J.int(day["daytemp"]),
                wind: J.str(day["daywind"]) + J.str(day["daypower"]) + "级"
            ))
        }

        // Open-Meteo 交叉核验：给每个城市找坐标，查到的才参与比对
        var coordMap: [String: Coord] = [:]
        for (i, r) in rows.enumerated() {
            if i > 0 { try? await Task.sleep(nanoseconds: 350_000_000) }
            if let g = try? await client.geocode(r.city + "市政府") {
                coordMap[r.city] = g.coord
            } else if let g = try? await client.geocode(r.city) {
                coordMap[r.city] = g.coord
            }
        }

        let order = rows.map { $0.city }.filter { coordMap[$0] != nil }
        let coords = order.compactMap { coordMap[$0] }

        if !coords.isEmpty,
           let days = try? await OpenMeteo.daily(coords: coords, date: dateString),
           days.count == order.count {
            for (i, city) in order.enumerated() {
                guard let ri = rows.firstIndex(where: { $0.city == city }) else { continue }
                rows[ri].omCode = days[i].code
                rows[ri].omPrecip = days[i].precip
                rows[ri].omTmin = days[i].tmin
                rows[ri].omTmax = days[i].tmax
                let amapSnow = (rows[ri].day + rows[ri].night).contains("雪")
                let omSnow = OpenMeteo.isSnow(days[i].code)
                rows[ri].conflict = (amapSnow != omSnow)
            }
        }

        weatherRows = rows
    }

    // MARK: - 途经点候选

    /// 沿目标方案的折线搜服务区，筛「距主线 <2km」
    func findWaypoints(for option: RouteOption) async {
        guard !apiKey.isEmpty else { return }
        loading = true
        statusText = "沿主线搜服务区…"
        waypointCandidates = []
        verifyText = nil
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

    /// 硬约束 8：加途经点重算，里程与收费两数都对上才算复现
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

        let sign = { (v: Double) -> String in v >= 0 ? "+\(String(format: "%.1f", v))" : String(format: "%.1f", v) }
        verifyText = """
        \(waypoint.name)
        里程 \(String(format: "%.1f", p.km)) km（\(sign(dKm))） 收费 \(String(format: "%.0f", p.tolls)) 元（\(sign(dToll))）
        \(ok ? "✅ 复现成功，就在高德里手动加这个点" : "⚠️ 对不上：可能选错方向侧，或这个点不在引擎期望的走廊上")
        """
    }
}
