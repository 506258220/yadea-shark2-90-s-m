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
            } else if state == .active {
                ride.becameActive()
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
                HStack(spacing:6) {
                    ForEach(0..<3,id:\.self) { i in
                        Rectangle().fill(i == 2 ? Color.orange : Color(Cluster.colors[ride.theme]))
                            .frame(width:5,height:17).transformEffect(CGAffineTransform(a:1,b:0,c:-0.33,d:1,tx:3,ty:0))
                    }
                    Text("SharkOS").font(.system(size:22,weight:.black)).italic()
                    Spacer()
                    Text("白鲨二代    /    6″").font(.subheadline.bold()).foregroundStyle(.secondary)
                }.padding(.horizontal,23).padding(.vertical,12)
                Image(uiImage: ride.frame).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius:14).stroke(.white.opacity(0.13)))
                    .padding(.horizontal, 12)
                    .onTapGesture { expanded = true }
                List {
                    Section {
                        Picker("仪表配色", selection: $ride.theme) {
                            Text("冰蓝竞速").tag(0)
                            Text("熔岩橙").tag(1)
                            Text("极光绿").tag(2)
                        }.pickerStyle(.segmented)
                        if !ride.recording && !ride.casting && !ride.previewing {
                            Toggle("运动表盘演示",isOn:$ride.demo)
                            if ride.demo {
                                Slider(value:$ride.mockSpeed,in:0...80,step:1)
                                Text("仅本机预览，车速和行程数据均为模拟。").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button(ride.casting ? "停止投屏" : "连接雅迪仪表") {
                            if ride.casting { ride.disconnect() } else { ride.cast() }
                        }.buttonStyle(ConnectButtonStyle())
                        if !ride.recording && !ride.casting {
                            Button(ride.previewing ? "退出演示" : "导航演示 · 38 秒") {
                                if ride.previewing { ride.stopPreview() } else { ride.preview() }
                            }
                        }
                        if !ride.previewing { Text(ride.status).font(.footnote).foregroundStyle(.secondary) }
                    } footer: { Text(ride.previewing ? "离线模拟 · 不联网、不投屏，含偏航与回归路线。" : "先停止其他投屏应用。点表盘可放大。") }
                    MediaPanel(ride:ride)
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
                    }.disabled(ride.previewing)
                    BatteryPanel(battery: ride.battery)
                    Section("联合测试") {
                        ShareLink(item:ride.testReport) { Label("分享测试摘要",systemImage:"square.and.arrow.up") }
                        Text("记录投屏协商、后台时长、定位次数与算路状态，不含坐标、地点、密钥或蓝牙设备名称。").font(.caption)
                    }
                }.scrollContentBackground(.hidden)
            }
            .background(Color(red:0.028,green:0.047,blue:0.075))
            .toolbar(.hidden,for:.navigationBar)
            .fullScreenCover(isPresented: $expanded) {
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: ride.frame).resizable().scaledToFit()
                }.onTapGesture { expanded = false }
            }
        }
    }
}

private struct ConnectButtonStyle: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(.black)
            .frame(maxWidth:.infinity).padding(.vertical,12)
            .background(.tint,in:RoundedRectangle(cornerRadius:12))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct MediaPanel: View {
    @ObservedObject var ride: Ride
    var body: some View {
        Section("地图和声音") {
            Toggle("骑行时显示轨迹",isOn:$ride.showTrace)
            Text("默认使用运动表盘。街道底图和导航优先显示，关闭底图并结束路线可恢复。").font(.caption)
            Toggle("街道底图", isOn:$ride.streets)
            if ride.streets {
                Picker("地图范围",selection:$ride.mapSpan) {
                    Text("近").tag(450.0)
                    Text("中").tag(750.0)
                    Text("远").tag(1200.0)
                }.pickerStyle(.segmented)
                Text(ride.mapStatus.isEmpty ? "GPS 记录时加载系统地图，地图服务会收到附近区域。锁屏或断网时可回退到路线示意。" : ride.mapStatus).font(.caption)
            }
            Toggle("普通话语音提示",isOn:$ride.spoken)
            if ride.spoken { Button("试听导航语音") { ride.testVoice() } }
            if !ride.voiceError.isEmpty { Text(ride.voiceError).font(.footnote) }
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
