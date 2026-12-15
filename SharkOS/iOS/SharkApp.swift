// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import CoreBluetooth

@main
struct SharkApp: App {
    @StateObject private var ride = Ride()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Dashboard(ride: ride)
                .preferredColorScheme(.dark)
                .tint(Color(Cluster.colors[ride.theme]))
        }
        .onChange(of: phase) { state in
            if state == .background {
                ride.enteredBackground()
            }
        }
    }
}

struct Dashboard: View {
    @ObservedObject var ride: Ride
    @State private var expanded = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Image(uiImage: ride.frame).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 15))
                    .padding(.horizontal, 12)
                    .onTapGesture { expanded = true }
                List {
                    Section {
                        Picker("仪表配色", selection: $ride.theme) {
                            Text("极光绿").tag(0)
                            Text("熔岩橙").tag(1)
                            Text("冰川蓝").tag(2)
                        }.pickerStyle(.segmented)
                        Button(ride.casting ? "停止投屏" : "连接雅迪仪表") {
                            if ride.casting { ride.disconnect() } else { ride.cast() }
                        }.buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
                        Text(ride.status).font(.footnote)
                    } header: { Text("白鲨二代   /   6 寸 · 1.28") }
                    footer: { Text("先停止其他投屏应用。点表盘可放大。") }
                    Section("GPS 骑行") {
                        Toggle("锁屏后继续骑行和投屏", isOn:$ride.background)
                            .disabled(ride.recording)
                        Text("记录前开启，在前台开始定位后生效。后台定位会增加耗电，系统可能暂停。关闭时进入后台将结束记录和投屏。").font(.caption)
                        Button(ride.recording ? "结束记录" : "开始记录并显示车速") {
                            if ride.recording { ride.finish() } else { ride.begin() }
                        }
                        Text(ride.gps).font(.footnote)
                        if let url = ride.file, !ride.recording {
                            ShareLink(item: url) { Text("导出最近轨迹 CSV（含经纬度）") }
                        }
                    }
                    NavigationPanel(ride:ride)
                    Section("画面校准") {
                        Toggle("边界测试图", isOn: $ride.grid)
                        Text("缩放 \(Int((ride.scale*100).rounded()))%")
                        Slider(value: $ride.scale, in: 0.7...1.25, step: 0.01)
                        Text("上下偏移 \(Int(ride.shift)) px")
                        Slider(value: $ride.shift, in: -60...60, step: 1)
                        Button("恢复默认") { ride.scale = 1; ride.shift = 0; ride.grid = false }
                    }
                    if !ride.recording && !ride.casting {
                        Section("仅手机预览") {
                            Toggle("模拟车速", isOn: $ride.demo)
                            if ride.demo { Slider(value: $ride.mockSpeed, in: 0...80, step: 1) }
                        }
                    }
                    BatteryPanel(battery: ride.battery)
                }
            }
            .navigationTitle("SharkOS")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $expanded) {
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: ride.frame).resizable().scaledToFit()
                }.onTapGesture { expanded = false }
            }
        }
    }
}

struct BatteryPanel: View {
    @ObservedObject var battery: Battery
    var body: some View {
        Section("蓝牙只读测试") {
            Text(battery.status).font(.footnote)
            Button("扫描雅迪车辆（仅订阅通知）") { battery.scan(vehicle:true) }
            Button("扫描标准电量服务") { battery.scan(vehicle:false) }
            ForEach(battery.devices, id: \.identifier) { device in
                Button(device.name ?? String(device.identifier.uuidString.prefix(8))) { battery.read(device) }
            }
            Button("停止并清除读数") { battery.stop() }
        }
    }
}
