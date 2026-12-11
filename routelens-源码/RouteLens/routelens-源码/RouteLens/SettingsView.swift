import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var reveal = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        if reveal {
                            TextField("高德 Key", text: $draft)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.footnote, design: .monospaced))
                        } else {
                            SecureField("高德 Key", text: $draft)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            reveal.toggle()
                        } label: {
                            Image(systemName: reveal ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("高德 Web 服务 Key")
                } footer: {
                    Text("去 lbs.amap.com 建应用 → 添加 Key → 服务平台必须选「Web 服务」。选成 JS API / Android / iOS 会报 INVALID_USER_KEY。\nKey 只存在本机 UserDefaults，不上传任何地方。")
                        .font(.caption2)
                }

                Section {
                    Text("额度（个人 Key 实测）：驾车路径规划不限量；地理编码 15 万/月；天气预报 5000/月。所以路线可以放开枚举，天气一次抓完别重复查。")
                        .font(.caption)
                }

                Section {
                    Button("保存") {
                        store.saveKey(draft)
                        dismiss()
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if !store.apiKey.isEmpty {
                        Button("清空", role: .destructive) {
                            store.saveKey("")
                            draft = ""
                        }
                    }
                }

                Section {
                    Text("版本 1.0 · 自己用")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear { draft = store.apiKey }
        }
    }
}
