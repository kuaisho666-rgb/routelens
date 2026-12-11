import SwiftUI

enum PlaceField: String, Identifiable {
    case origin, dest
    var id: String { rawValue }
    var title: String { self == .origin ? "选起点" : "选终点" }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @StateObject private var locator = LocationProvider()

    @State private var showSettings = false
    @State private var searchField: PlaceField?

    private let allStrategies: [(Int, String)] = [
        (32, "推荐"), (33, "避拥堵"), (1, "费用优先"), (36, "少收费"), (35, "不走高速")
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    endpointRow(label: "起点", text: $store.originText, field: .origin)
                    endpointRow(label: "终点", text: $store.destText, field: .dest)
                } header: {
                    Text("路线")
                } footer: {
                    if let o = store.resolvedOrigin, let d = store.resolvedDest {
                        Text("已定位：\(o.name) → \(d.name)").font(.caption2)
                    } else {
                        Text("可以直接打字，也可以点放大镜搜、点定位针取当前位置").font(.caption2)
                    }
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(allStrategies, id: \.0) { s in
                                StrategyChip(title: s.1, on: store.selected.contains(s.0)) {
                                    if store.selected.contains(s.0) {
                                        store.selected.remove(s.0)
                                    } else {
                                        store.selected.insert(s.0)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                } header: {
                    Text("策略（可多选，越少越快）")
                }

                Section {
                    Button {
                        Task { await store.run() }
                    } label: {
                        HStack {
                            Spacer()
                            if store.loading { ProgressView().padding(.trailing, 6) }
                            Text(store.loading ? (store.statusText.isEmpty ? "跑着…" : store.statusText) : "开始比价")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(store.loading)

                    if !store.updatedText.isEmpty && !store.options.isEmpty {
                        HStack {
                            Text("上次刷新 \(store.updatedText)").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text("下拉可刷新").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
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
                                OptionRow(option: opt, baseline: store.fastest)
                            }
                        }
                    } header: {
                        Text("方案（按过路费排序）")
                    } footer: {
                        Text("「最便宜」只在耗时不超过最快 1.5 倍的方案里选 —— 十小时的免费国道不算省钱。跨走廊按「省下的钱 ÷ 多花的分钟 × 60」折成每小时，低于你时薪就不值得。")
                            .font(.caption2)
                    }
                }
            }
            .navigationTitle("路线比价")
            .refreshable { await store.run() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $searchField) { field in
                PlaceSearchView(title: field.title) { place in
                    store.pick(place, asOrigin: field == .origin)
                }
            }
            .alert("定位被关了", isPresented: $locator.denied) {
                Button("晓得了", role: .cancel) {}
            } message: {
                Text("去 设置 → 隐私 → 定位服务，把本 App 打开")
            }
            .onChange(of: store.originText) { v in
                if store.originPick?.query != v { store.originPick = nil }
            }
            .onChange(of: store.destText) { v in
                if store.destPick?.query != v { store.destPick = nil }
            }
        }
    }

    @ViewBuilder
    private func endpointRow(label: String, text: Binding<String>, field: PlaceField) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
            TextField(field == .origin ? "小区 / 门牌 / POI 名" : "车站 / 地址", text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button {
                searchField = field
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Button {
                locator.request { c in
                    Task { await store.useCurrentLocation(c, asOrigin: field == .origin) }
                }
            } label: {
                if locator.working {
                    ProgressView().scaleEffect(0.7)
                } else {
                    Image(systemName: "location.fill")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.blue)
        }
    }
}

// MARK: - 策略按钮

struct StrategyChip: View {
    let title: String
    let on: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(title)
                .font(.footnote)
                .fontWeight(on ? .semibold : .regular)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(on ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.10))
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 方案行

struct OptionRow: View {
    let option: RouteOption
    let baseline: RouteOption?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(option.title).font(.subheadline).fontWeight(.medium)
                if option.isCheapest { Badge(text: "最便宜", color: .green) }
                if option.isFastest { Badge(text: "最快", color: .blue) }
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

            if let trade = valueLine {
                Text(trade).font(.caption2).foregroundStyle(.secondary)
            }

            if option.path.rate > 0.6 {
                Text("⚠️ 费率 \(String(format: "%.2f", option.path.rate)) 元/km，含桥隧专项加收")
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

    private var valueLine: String? {
        guard let base = baseline, base.id != option.id else { return nil }
        let saved = base.path.tolls - option.path.tolls
        let extra = option.path.minutes - base.path.minutes
        guard saved > 0, extra > 1 else { return nil }
        let perHour = saved / extra * 60
        return "比最快省 \(String(format: "%.0f", saved)) 元，多花 \(String(format: "%.0f", extra)) 分钟 → \(String(format: "%.0f", perHour)) 元/小时"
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
