import SwiftUI
import MapKit
import UIKit

struct DetailView: View {
    let option: RouteOption
    @EnvironmentObject var store: Store

    var body: some View {
        List {
            Section {
                MapPreview(coords: option.path.polyline)
                    .frame(height: 220)
                    .listRowInsets(EdgeInsets())
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            Section("这组数") {
                MetricRow(label: "总里程", value: "\(String(format: "%.1f", option.path.km)) km")
                MetricRow(label: "耗时", value: formatMinutes(option.path.minutes))
                MetricRow(label: "过路费", value: "\(String(format: "%.0f", option.path.tolls)) 元")
                MetricRow(label: "收费里程", value: "\(String(format: "%.0f", option.path.tollKm)) km")
                MetricRow(label: "费率", value: option.path.rate > 0 ? "\(String(format: "%.2f", option.path.rate)) 元/km" : "—")
                MetricRow(label: "红绿灯", value: "\(option.path.trafficLights) 个")
                MetricRow(label: "来源", value: option.title)
            }

            Section("途经城市") {
                Text(option.path.corridorText).font(.callout)
            }

            Section {
                Button {
                    Task { await store.findWaypoints(for: option) }
                } label: {
                    HStack {
                        Text("沿主线找途经点候选")
                        Spacer()
                        if store.loading && store.waypointOptionID == option.id {
                            ProgressView()
                        }
                    }
                }
                .disabled(store.loading)

                if store.waypointOptionID == option.id {
                    if let v = store.verifyText {
                        Text(v).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.waypointCandidates) { poi in
                        Button {
                            Task { await store.verify(waypoint: poi, for: option) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(poi.name).font(.subheadline)
                                    Text("距主线 \(String(format: "%.0f", poi.distanceToLine)) m")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if store.chosenWaypoint?.id == poi.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                } else {
                                    Image(systemName: "circle").foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("途经点")
            } footer: {
                Text("点一个候选会立刻用 waypoints 重算验证：里程和收费两个数都对上，才算这条路线真的钉住了，选中后可直接带去高德。")
                    .font(.caption2)
            }

            Section {
                Button {
                    AppLink.open(origin: store.resolvedOrigin?.coord,
                                 dest: store.resolvedDest?.coord,
                                 destName: store.resolvedDest?.name ?? "",
                                 via: store.chosenWaypoint?.coord)
                } label: {
                    Label(store.chosenWaypoint == nil ? "在高德打开（起终点）" : "在高德打开（带途经点）",
                          systemImage: "arrow.up.forward.app")
                }

                if let wp = store.chosenWaypoint {
                    Button {
                        UIPasteboard.general.string = wp.coord.param
                    } label: {
                        Label("复制途经点坐标 \(wp.coord.param)", systemImage: "doc.on.doc")
                    }
                    Text("高德有时会忽略 via 自己重算。到 App 里核对总里程 \(String(format: "%.0f", option.path.km)) km / 收费 \(String(format: "%.0f", option.path.tolls)) 元，对不上就手动搜「\(wp.name)」加上。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("落地到高德")
            } footer: {
                Text("高德不会把备选路线主动摆出来。要它走这条，只能靠途经点钉住。")
                    .font(.caption2)
            }
        }
        .navigationTitle(option.isCheapest ? "最便宜这条" : option.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MetricRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }
}
