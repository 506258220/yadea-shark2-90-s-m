// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct NavigationPanel: View {
    @ObservedObject var ride: Ride
    @Binding var key: String
    @Binding var keyword: String
    @Binding var places: [Place]
    @State private var feedback = ""
    @State private var searchTask: Task<Void,Never>?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle("持续偏航时自动重算",isOn:$ride.autoPlan)
            Text("开启后，偏航时会向高德重新提交当前位置、目的地和路线采样点。重算至少间隔 45 秒，可能消耗接口配额。").font(.caption)
            TextField("城市 + 目的地名称", text:$keyword)
                .onChange(of:keyword) { _ in resetSearch() }
            Button("在高德 App 搜索（手机端）") {
                var url = URLComponents()
                url.scheme = "iosamap"
                url.host = "poi"
                url.queryItems = [URLQueryItem(name:"sourceApplication",value:"SharkOS"),
                                  URLQueryItem(name:"name",value:keyword)]
                if let target = url.url {
                    openURL(target) { success in
                        if !success { feedback = "无法打开，请先安装高德地图" }
                    }
                }
            }.disabled(keyword.isEmpty || ((ride.recording || ride.casting) && !(ride.recording && ride.background)))
            SecureField("高德 Web 服务 Key",text:$key)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onChange(of:key) { _ in resetSearch() }
            HStack {
                Button("存入钥匙串") {
                    key = key.trimmingCharacters(in:.whitespacesAndNewlines)
                    feedback = SharkKey.save(key) ? "已保存在本机钥匙串" : "未能保存"
                }.disabled(key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Spacer()
                Button("清除密钥",role:.destructive) {
                    if SharkKey.save("") { key = ""; ride.endRoute() }
                    else { feedback = "无法清除，请重试" }
                }
            }.buttonStyle(.borderless)
            Button("搜索仪表导航目的地") { search() }
                .disabled(keyword.isEmpty || key.isEmpty || searchTask != nil)
            if !feedback.isEmpty { Text(feedback).font(.footnote) }
            ForEach(places) { place in
                HStack {
                Button {
                    ride.quickRoute(place)
                } label: {
                    VStack(alignment:.leading) {
                        Text(place.title)
                        Text(place.address).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Menu {
                    ForEach(["家","公司"],id:\.self) { name in
                        Button("设为" + name) { ride.changeRider { $0.saved[name] = place } }
                    }
                } label: { Image(systemName:"star.circle").font(.title2) }
                }.buttonStyle(.borderless)
            }
            if !ride.navigation.isEmpty { Text(ride.navigation) }
            if !ride.forecast.isEmpty { Text(ride.forecast).font(.footnote) }
            if ride.guiding { Button("结束路线引导") { ride.endRoute() } }
        } header: { Text("高德电动车导航 · 实验") }
        footer: {
            Text("手机搜索会切到高德，不投送高德画面。输入 Key 搜索，点地点会开始 GPS 记录并算路。搜索词、算路起终点、路线采样点和目的地区划会发送至高德。关闭自动重算后可停车重新选择目的地。")
        }
        .onDisappear { searchTask?.cancel(); searchTask = nil }
    }

    private func resetSearch() {
        searchTask?.cancel()
        searchTask = nil
        feedback = ""
        places = []
    }

    private func search() {
        resetSearch()
        feedback = "搜索中…"
        searchTask = Task { @MainActor in
            defer { if !Task.isCancelled { searchTask = nil } }
            do {
                let client = AMap(key:key.trimmingCharacters(in:.whitespacesAndNewlines))
                let results = try await client.search(keyword)
                guard !Task.isCancelled else { return }
                places = results
                feedback = results.isEmpty ? "未找到地点，请补充城市或详细地址" : "选择地点开始算路"
            } catch {
                guard !Task.isCancelled else { return }
                feedback = (error as? RouteError)?.message ?? "搜索失败，请检查网络"
            }
        }
    }
}
