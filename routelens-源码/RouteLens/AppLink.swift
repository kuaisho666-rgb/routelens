import UIKit

/// 高德 iOS URI。
/// 硬约束 7：`via` 不可靠，所以这里只负责「把起终点送进 App」，
/// 路线靠用户在 App 里手动加途经点钉住。
enum AppLink {

    private static func esc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func amapURL(origin: Coord, dest: Coord, destName: String) -> URL? {
        let s = "iosamap://path?sourceApplication=RouteLens"
            + "&slat=\(origin.lat)&slon=\(origin.lon)&sname=\(esc("起点"))"
            + "&dlat=\(dest.lat)&dlon=\(dest.lon)&dname=\(esc(destName.isEmpty ? "终点" : destName))"
            + "&dev=0&t=0"
        return URL(string: s)
    }

    static func webURL(origin: Coord, dest: Coord) -> URL? {
        let s = "https://uri.amap.com/navigation"
            + "?from=\(origin.lon),\(origin.lat)&to=\(dest.lon),\(dest.lat)"
            + "&mode=car&policy=0&src=RouteLens&callnative=1&coordinate=gaode"
        return URL(string: s)
    }

    static func openInAmap(origin: Coord?, dest: Coord?, destName: String) {
        guard let o = origin, let d = dest else { return }
        if let url = amapURL(origin: o, dest: d, destName: destName),
           UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }
        if let web = webURL(origin: o, dest: d) {
            UIApplication.shared.open(web)
        }
    }
}
