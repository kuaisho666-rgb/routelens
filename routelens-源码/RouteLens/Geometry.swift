import Foundation

/// 点到折线的距离，用于筛「不在主线上的 POI」和定位分歧段
enum Geo {

    /// 点到线段的近似平面距离（米）
    static func distance(from p: Coord, toSegment a: Coord, _ b: Coord) -> Double {
        let latAvg = (a.lat + b.lat) / 2 * .pi / 180
        let kx = 111_320 * cos(latAvg)
        let ky = 110_540.0

        let px = p.lon * kx, py = p.lat * ky
        let ax = a.lon * kx, ay = a.lat * ky
        let bx = b.lon * kx, by = b.lat * ky

        let vx = bx - ax, vy = by - ay
        let wx = px - ax, wy = py - ay
        let len2 = vx * vx + vy * vy

        if len2 == 0 { return sqrt(wx * wx + wy * wy) }

        var t = (wx * vx + wy * vy) / len2
        t = max(0, min(1, t))
        let cx = ax + t * vx, cy = ay + t * vy
        return sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy))
    }

    /// 点到整条折线的最近距离（米）。折线点太多时按步长抽样，个人使用够快。
    static func distance(from p: Coord, toPolyline line: [Coord], stepSize: Int = 3) -> Double {
        guard line.count >= 2 else {
            return line.first.map { $0.meters(to: p) } ?? .infinity
        }
        var best = Double.infinity
        var i = 0
        let step = max(1, stepSize)
        while i < line.count - 1 {
            let d = distance(from: p, toSegment: line[i], line[i + 1])
            if d < best { best = d }
            i += step
        }
        return best
    }

    /// 沿折线每隔约 stepMeters 取一个采样点（用来搜沿线 POI）
    static func sample(_ line: [Coord], every stepMeters: Double) -> [Coord] {
        guard line.count >= 2 else { return line }
        var out: [Coord] = [line[0]]
        var acc = 0.0
        for i in 1..<line.count {
            acc += line[i - 1].meters(to: line[i])
            if acc >= stepMeters {
                out.append(line[i])
                acc = 0
            }
        }
        if let last = line.last, out.last != last { out.append(last) }
        return out
    }

    /// 折线总长（米）
    static func length(_ line: [Coord]) -> Double {
        guard line.count >= 2 else { return 0 }
        var sum = 0.0
        for i in 1..<line.count { sum += line[i - 1].meters(to: line[i]) }
        return sum
    }
}
