import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("起点").foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                        TextField("杭州市西湖区…", text: $store.originText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    HStack {
                        Text("终点").foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                        TextField("成都市武侯区…", text: $store.destText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    DatePicker("出发日", selection: $store.departDate, displayedComponents: .date)
                } header: {
                    Text("路线")
                } footer: {
                    if let o = store.resolvedOrigin, let d = store.resolvedDest {
                        Text("已定位：\(o.name) → \(d.name)")
                            .font(.caption2)
                    }
                }

                Section {
                    Button {
                        Task { await store.run() }
                    } label: {
                        HStack {
                            Spacer()
                            if store.loading {
                                ProgressView().padding(.trailing, 6)
                            }
                            Text(store.loading ? (store.statusText.isEmpty ? "跑着…" : store.statusText) : "开始比价")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(store.loading)
                }

                if let err = store.errorMessage {
                    Section {
                        Text(err).font(.callout).foregroundStyle(.red)
                    }
                }

                if !store.options.isEmpty {
                    Section {
                        ForEach(store.options) { opt in
                            NavigationLink {
                                DetailView(option: opt)
                            } label: {
                                OptionRow(option: opt)
                            }
                        }
                    } header: {
                        Text("方案（按收费排序）")
                    } footer: {
                        Text("同一走廊比费率；跨走廊按「差额 ÷ 多用分钟 × 60」算每小时省多少。标签不作数，只认里程和收费两个数。")
                            .font(.caption2)
                    }
                }

                if store.weatherOutOfWindow {
                    Section {
                        Text("目标日期超出高德 4 天窗口（\(store.weatherWindow.joined(separator: " / "))），天气这块得联网另查。")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                } else if !store.weatherRows.isEmpty {
                    Section("沿线天气（\(store.dateString)）") {
                        ForEach(store.weatherRows) { row in
                            WeatherRowView(row: row)
                        }
                    }
                }
            }
            .navigationTitle("路线比价")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}

// MARK: - 方案行

struct OptionRow: View {
    let option: RouteOption

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(option.title).font(.subheadline).fontWeight(.medium)
                if option.isCheapest {
                    Badge(text: "最便宜", color: .green)
                }
                if option.isFastest {
                    Badge(text: "最快", color: .blue)
                }
                Spacer()
                Text("\(String(format: "%.0f", option.path.tolls)) 元")
                    .font(.title3).fontWeight(.semibold)
                    .foregroundStyle(option.isCheapest ? Color.green : Color.primary)
            }

            HStack(spacing: 12) {
                Label("\(String(format: "%.1f", option.path.km)) km", systemImage: "road.lanes")
                Label(formatMinutes(option.path.minutes), systemImage: "clock")
                if option.path.tollKm > 0 {
                    Label("收费 \(String(format: "%.0f", option.path.tollKm)) km", systemImage: "yensign.circle")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(option.path.corridorText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if option.path.rate > 0.6 {
                Text("⚠️ 费率 \(String(format: "%.2f", option.path.rate)) 元/km，含桥隧专项加收 —— 省钱空间就在这一段")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            if !option.path.tollsMatch {
                Text("⚠️ 分段累加 \(String(format: "%.0f", option.path.tollsSumOfSteps)) 元 与总数对不上，返回可能被截断")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }
}

struct Badge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

func formatMinutes(_ m: Double) -> String {
    let total = Int(m.rounded())
    let h = total / 60
    let mm = total % 60
    return h > 0 ? "\(h)h\(mm)m" : "\(mm)m"
}

// MARK: - 天气行

struct WeatherRowView: View {
    let row: WeatherRow

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(row.city).font(.subheadline).fontWeight(.medium)
                Spacer()
                Text(row.tempText).font(.subheadline).monospacedDigit()
            }
            HStack(spacing: 8) {
                Text("\(row.day)/\(row.night)").font(.caption).foregroundStyle(.secondary)
                Text(row.wind).font(.caption2).foregroundStyle(.secondary)
                if let code = row.omCode {
                    Text("OM \(code)").font(.caption2).foregroundStyle(.secondary)
                }
                if row.conflict {
                    Text("CONFLICT 取保守").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
