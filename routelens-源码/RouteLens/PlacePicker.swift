import SwiftUI
import CoreLocation

// MARK: - 当前位置

final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {

    private let manager = CLLocationManager()
    @Published var denied = false
    @Published var working = false

    private var handler: ((Coord) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request(_ completion: @escaping (Coord) -> Void) {
        handler = completion
        working = true

        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            working = false
            denied = true
        default:
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let c = Coord(lon: loc.coordinate.longitude, lat: loc.coordinate.latitude)
        DispatchQueue.main.async {
            self.working = false
            self.handler?(c)
            self.handler = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.working = false }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.working = false
                self.denied = true
            }
        default:
            break
        }
    }
}

// MARK: - 搜索选点

struct PlaceSearchView: View {
    let title: String
    let onPick: (ResolvedPlace) -> Void

    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var results: [POI] = []
    @State private var searching = false
    @State private var hint = "输个地名、小区或车站"
    @State private var debounce: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索地点", text: $keyword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if searching { ProgressView() }
                        if !keyword.isEmpty {
                            Button {
                                keyword = ""
                                results = []
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if results.isEmpty {
                    Section {
                        Text(hint).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(results) { poi in
                            Button {
                                let place = ResolvedPlace(query: poi.name,
                                                          name: poi.name,
                                                          coord: poi.coord,
                                                          level: "兴趣点",
                                                          address: poi.address)
                                onPick(place)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(poi.name).font(.subheadline)
                                        if !poi.address.isEmpty {
                                            Text(poi.address).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
            .onChange(of: keyword) { value in
                debounce?.cancel()
                let q = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard q.count >= 2 else {
                    results = []
                    hint = "至少打两个字"
                    return
                }
                debounce = Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if Task.isCancelled { return }
                    await search(q)
                }
            }
        }
    }

    private func search(_ q: String) async {
        guard !store.apiKey.isEmpty else {
            hint = "先去设置里填高德 Key"
            return
        }
        await MainActor.run { searching = true }
        let client = AmapClient(key: store.apiKey)
        let list = (try? await client.searchPlace(q)) ?? []
        await MainActor.run {
            results = list
            searching = false
            hint = list.isEmpty ? "没搜到，换个说法试试" : ""
        }
    }
}
