import UIKit

/// 唤起高德。
///
/// 两条路，各有用处：
/// 1. `uri.amap.com/navigation` 带 `via` —— 能把途经点一起塞进去，但高德可能按自己的引擎重算、
///    把 via 忽略掉。落地后必须核对「总里程 + 总收费」两个数，对不上就手动加。
/// 2. `iosamap://path` —— 只送起终点，途经点参数不支持，但唤起最稳。
///
/// 所以：有途经点就走 1（试试能不能自动带），没途经点就走 2。
enum AppLink {

    private static func esc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// 网页 URI，支持 via（最多 1 个）
    static func webURL(origin: Coord, dest: Coord, via: Coord?) -> URL? {
        var s = "https://uri.amap.com/navigation"
            + "?from=\(origin.param)"
            + "&to=\(dest.param)"
        if let v = via {
            s += "&via=\(v.param)"
        }
        s += "&mode=car&policy=0&src=RouteLens&callnative=1&coordinate=gaode"
        return URL(string: s)
    }

    /// 原生 scheme，最稳，但不支持 via
    static func nativeURL(origin: Coord, dest: Coord, destName: String) -> URL? {
        let s = "iosamap://path?sourceApplication=RouteLens"
            + "&slat=\(origin.lat)&slon=\(origin.lon)&sname=\(esc("起点"))"
            + "&dlat=\(dest.lat)&dlon=\(dest.lon)&dname=\(esc(destName.isEmpty ? "终点" : destName))"
            + "&dev=0&t=0"
        return URL(string: s)
    }

    /// 有途经点：先试带 via 的网页链接；没途经点或打不开：走原生
    static func open(origin: Coord?, dest: Coord?, destName: String, via: Coord?) {
        guard let o = origin, let d = dest else { return }

        if via != nil, let web = webURL(origin: o, dest: d, via: via) {
            UIApplication.shared.open(web)
            return
        }
        if let native = nativeURL(origin: o, dest: d, destName: destName),
           UIApplication.shared.canOpenURL(native) {
            UIApplication.shared.open(native)
            return
        }
        if let web = webURL(origin: o, dest: d, via: nil) {
            UIApplication.shared.open(web)
        }
    }
}
