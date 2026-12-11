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
                                Image(systemName: "checkmark.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("途经点（在 App 里钉住这条路）")
            } footer: {
                Text("只认分歧段上的点；走廊中段的服务区首选 —— 必然在主线上、零绕行。验证标准是里程与收费两个数都对上。别人的卡点不能照抄，每次自己跑一遍。")
                    .font(.caption2)
            }

            Section("落地到高德") {
                Button {
                    AppLink.openInAmap(origin: store.resolvedOrigin?.coord,
                                       dest: store.resolvedDest?.coord,
                                       destName: store.resolvedDest?.name ?? "")
                } label: {
                    Label("在高德地图里打开这条路线", systemImage: "map")
                }

                if let poi = store.waypointCandidates.first {
                    Button {
                        UIPasteboard.general.string = poi.coord.param
                    } label: {
                        Label("复制首个候选途经点坐标", systemImage: "doc.on.doc")
                    }
                }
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
