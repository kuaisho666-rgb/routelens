import SwiftUI
import MapKit

/// MapKit 在国内走的是高德数据，坐标系同为 GCJ-02，
/// 所以高德 API 返回的 polyline 可以直接画，不用转换。
struct MapPreview: UIViewRepresentable {
    let coords: [Coord]

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.pointOfInterestFilter = .excludingAll
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)

        guard coords.count >= 2 else { return }

        var pts = coords.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let line = MKPolyline(coordinates: &pts, count: pts.count)
        map.addOverlay(line)

        let start = MKPointAnnotation()
        start.coordinate = pts.first!
        start.title = "起点"
        map.addAnnotation(start)

        let end = MKPointAnnotation()
        end.coordinate = pts.last!
        end.title = "终点"
        map.addAnnotation(end)

        let rect = line.boundingMapRect
        map.setVisibleMapRect(rect,
                              edgePadding: UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30),
                              animated: false)
    }
}
