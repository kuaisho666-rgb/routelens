import Foundation

/// 高德 Web 服务客户端。
/// 纪律：所有请求串行，每次间隔 350ms（个人 key 并发 3 QPS）。
final class AmapClient {

    let key: String
    private let session: URLSession

    init(key: String) {
        self.key = key
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 40
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - 基础

    private static func esc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private func get(_ urlString: String) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw AmapError.badURL }
        let (data, _) = try await session.data(from: url)
        let raw = try JSONSerialization.jsonObject(with: data)
        guard let obj = raw as? [String: Any] else { throw AmapError.decode }
        if J.str(obj["status"]) != "1" {
            throw AmapError.api(code: J.str(obj["infocode"]), info: J.str(obj["info"]))
        }
        return obj
    }

    // MARK: - 地理编码

    func geocode(_ address: String) async throws -> ResolvedPlace {
        let url = "https://restapi.amap.com/v3/geocode/geo?key=\(key)&address=\(Self.esc(address))"
        let obj = try await get(url)
        let list = J.list(obj["geocodes"])
        guard let first = list.first else { throw AmapError.notFound }
        guard let coord = Self.parseLocation(J.str(first["location"])) else { throw AmapError.notFound }
        return ResolvedPlace(
            query: address,
            name: J.str(first["formatted_address"]),
            coord: coord,
            level: J.str(first["level"]),
            address: J.str(first["formatted_address"])
        )
    }

    /// 硬约束 1：level=道路 说明只定位到路中线，补 POI 搜索取真实坐标
    func refine(_ place: ResolvedPlace, city: String) async throws -> ResolvedPlace {
        let url = "https://restapi.amap.com/v3/place/text?key=\(key)&keywords=\(Self.esc(place.query))"
            + "&city=\(Self.esc(city))&citylimit=true&offset=5&page=1"
        let obj = try await get(url)
        let list = J.list(obj["pois"])
        guard let first = list.first,
              let coord = Self.parseLocation(J.str(first["location"])) else {
            return place
        }
        var refined = place
        refined.name = J.str(first["name"])
        refined.coord = coord
        refined.level = "兴趣点"
        return refined
    }

    /// 定位：先 geocode，level 为「道路」时自动补一次 POI
    func resolve(_ address: String) async throws -> ResolvedPlace {
        let base = try await geocode(address)
        guard base.needsRefine else { return base }

        // 从地址里抠个城市名当 city 参数
        let city = Self.guessCity(from: address)
        try? await Task.sleep(nanoseconds: 350_000_000)
        // 补 POI 失败就退回原坐标，不因为一次搜索失败整条流程挂掉
        return (try? await refine(base, city: city)) ?? base
    }

    private static func guessCity(from address: String) -> String {
        let markers = ["省", "市", "自治区", "特别行政区"]
        for m in markers {
            if let r = address.range(of: m) {
                let head = String(address[address.startIndex..<r.upperBound])
                if head.count >= 2 { return head }
            }
        }
        return ""
    }

    // MARK: - 驾车路径规划 v5

    /// 硬约束 2：paths 是数组，全部返回
    func driving(origin: Coord,
                 destination: Coord,
                 strategy: Int,
                 waypoints: [Coord] = []) async throws -> [RoutePath] {

        var url = "https://restapi.amap.com/v5/direction/driving"
            + "?key=\(key)"
            + "&origin=\(origin.param)"
            + "&destination=\(destination.param)"
            + "&strategy=\(strategy)"
            + "&cartype=0"
            + "&show_fields=cost,cities,polyline"

        // 硬约束 12：分隔符是分号，不是竖线
        if !waypoints.isEmpty {
            url += "&waypoints=" + waypoints.map { $0.param }.joined(separator: ";")
        }

        let obj = try await get(url)
        let route = J.dict(obj["route"])
        let paths = J.list(route["paths"])
        return paths.map { Self.parsePath($0) }
    }

    /// 硬约束 13：空 paths 先怀疑限频，隔 1~2 秒重试同一策略，不许跳过
    func drivingWithRetry(origin: Coord,
                          destination: Coord,
                          strategy: Int,
                          waypoints: [Coord] = [],
                          attempts: Int = 3) async throws -> [RoutePath] {

        var lastError: Error?
        for attempt in 0..<attempts {
            do {
                let paths = try await driving(origin: origin,
                                              destination: destination,
                                              strategy: strategy,
                                              waypoints: waypoints)
                if !paths.isEmpty || attempt == attempts - 1 { return paths }
                // 空但没报错：可能是限频静默返回空，等一下再试
                try await Task.sleep(nanoseconds: 1_500_000_000)
            } catch let AmapError.api(code, _) where code == "10021" || code == "10004" || code == "20003" {
                lastError = AmapError.api(code: code, info: "")
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        if let e = lastError { throw e }
        return []
    }

    private static func parsePath(_ d: [String: Any]) -> RoutePath {
        let cost = J.dict(d["cost"])
        var steps: [RouteStep] = []
        var corridor: [CityInfo] = []
        var seen = Set<String>()
        var all: [Coord] = []

        for s in J.list(d["steps"]) {
            let sc = J.dict(s["cost"])
            var cities: [CityInfo] = []
            for c in J.list(s["cities"]) {
                let name = J.str(c["city"])
                guard !name.isEmpty else { continue }
                let info = CityInfo(name: name, adcode: J.str(c["adcode"]))
                cities.append(info)
                if seen.insert(name).inserted { corridor.append(info) }
            }
            let pts = parsePolyline(J.str(s["polyline"]))
            all.append(contentsOf: pts)
            steps.append(RouteStep(
                instruction: J.str(s["instruction"]),
                roadName: J.str(s["road_name"]),
                distance: J.dbl(s["step_distance"]),
                tolls: J.dbl(sc["tolls"]),
                cities: cities,
                polyline: pts
            ))
        }

        return RoutePath(
            distance: J.dbl(d["distance"]),
            duration: J.dbl(cost["duration"]),
            tolls: J.dbl(cost["tolls"]),
            tollDistance: J.dbl(cost["toll_distance"]),
            trafficLights: J.int(cost["traffic_lights"]),
            steps: steps,
            corridor: corridor,
            polyline: all
        )
    }

    static func parseLocation(_ s: String) -> Coord? {
        let parts = s.split(separator: ",")
        guard parts.count == 2,
              let lon = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let lat = Double(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return Coord(lon: lon, lat: lat)
    }

    private static func parsePolyline(_ s: String) -> [Coord] {
        guard !s.isEmpty else { return [] }
        return s.split(separator: ";").compactMap { parseLocation(String($0)) }
    }

    // MARK: - 周边搜索（途经点候选）

    func around(center: Coord, keywords: String, radius: Int = 3000) async throws -> [POI] {
        let url = "https://restapi.amap.com/v3/place/around"
            + "?key=\(key)"
            + "&location=\(center.param)"
            + "&keywords=\(Self.esc(keywords))"
            + "&radius=\(radius)"
            + "&offset=20&page=1&sortrule=weight&extensions=base"
        let obj = try await get(url)
        return J.list(obj["pois"]).compactMap { p in
            guard let c = Self.parseLocation(J.str(p["location"])) else { return nil }
            return POI(name: J.str(p["name"]), coord: c, address: J.str(p["address"]))
        }
    }

    // MARK: - 关键字搜索（选点用）

    func searchPlace(_ keyword: String, city: String = "") async throws -> [POI] {
        var url = "https://restapi.amap.com/v3/place/text"
            + "?key=\(key)"
            + "&keywords=\(Self.esc(keyword))"
            + "&offset=20&page=1&extensions=base"
        if !city.isEmpty { url += "&city=\(Self.esc(city))" }
        let obj = try await get(url)
        return J.list(obj["pois"]).compactMap { p in
            guard let c = Self.parseLocation(J.str(p["location"])) else { return nil }
            let name = J.str(p["name"])
            guard !name.isEmpty else { return nil }
            return POI(name: name, coord: c, address: J.str(p["address"]))
        }
    }

    /// 逆地理：把坐标换成一个能看懂的地址（定位当前位置用）
    func regeoPlace(_ coord: Coord) async throws -> ResolvedPlace {
        let url = "https://restapi.amap.com/v3/geocode/regeo?key=\(key)&location=\(coord.param)&extensions=base"
        let obj = try await get(url)
        let re = J.dict(obj["regeocode"])
        let name = J.str(re["formatted_address"])
        guard !name.isEmpty else { throw AmapError.notFound }
        return ResolvedPlace(query: name, name: name, coord: coord, level: "坐标", address: name)
    }

    // MARK: - 逆地理编码（补终点区县）

    func regeoDistrict(_ coord: Coord) async throws -> CityInfo {
        let url = "https://restapi.amap.com/v3/geocode/regeo?key=\(key)&location=\(coord.param)&extensions=base"
        let obj = try await get(url)
        let re = J.dict(obj["regeocode"])
        let ac = J.dict(re["addressComponent"])
        let code = J.str(ac["adcode"])
        guard !code.isEmpty else { throw AmapError.notFound }
        return CityInfo(name: J.str(ac["district"]), adcode: code)
    }

}
