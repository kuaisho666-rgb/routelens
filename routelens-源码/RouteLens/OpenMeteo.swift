import Foundation

/// Open-Meteo：免 key，补逐小时/降水量/能见度（高德那半只有 4 天、无逐小时）
enum OpenMeteo {

    struct Day {
        var code: Int
        var precip: Double
        var tmin: Double
        var tmax: Double
    }

    private static func get(_ urlString: String) async throws -> Any {
        guard let url = URL(string: urlString) else { throw AmapError.badURL }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONSerialization.jsonObject(with: data)
    }

    /// 多坐标一次查完，返回顺序与入参一致
    static func daily(coords: [Coord], date: String) async throws -> [Day] {
        guard !coords.isEmpty else { return [] }
        let lats = coords.map { String(format: "%.4f", $0.lat) }.joined(separator: ",")
        let lons = coords.map { String(format: "%.4f", $0.lon) }.joined(separator: ",")
        let url = "https://api.open-meteo.com/v1/forecast"
            + "?latitude=\(lats)&longitude=\(lons)"
            + "&daily=weather_code,precipitation_sum,temperature_2m_min,temperature_2m_max"
            + "&timezone=Asia%2FShanghai"
            + "&start_date=\(date)&end_date=\(date)"

        let raw = try await get(url)
        let blocks: [[String: Any]]
        if let arr = raw as? [[String: Any]] {
            blocks = arr
        } else if let one = raw as? [String: Any] {
            blocks = [one]
        } else {
            return []
        }

        return blocks.map { block in
            let daily = J.dict(block["daily"])
            let codeArr = daily["weather_code"] as? [Any] ?? []
            let precipArr = daily["precipitation_sum"] as? [Any] ?? []
            let tminArr = daily["temperature_2m_min"] as? [Any] ?? []
            let tmaxArr = daily["temperature_2m_max"] as? [Any] ?? []
            return Day(
                code: codeArr.isEmpty ? -1 : J.int(codeArr[0]),
                precip: precipArr.isEmpty ? 0 : J.dbl(precipArr[0]),
                tmin: tminArr.isEmpty ? 0 : J.dbl(tminArr[0]),
                tmax: tmaxArr.isEmpty ? 0 : J.dbl(tmaxArr[0])
            )
        }
    }

    /// 是否下雪（含阵雪），用于和官方相态比对
    static func isSnow(_ code: Int) -> Bool {
        [71, 73, 75, 77, 85, 86].contains(code)
    }
}
