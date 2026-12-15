// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import CoreBluetooth

@main
struct SharkApp: App {
    @StateObject private var ride = Ride()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-receiver-preview") ||
                    ProcessInfo.processInfo.arguments.contains("-panel-preview") {
                    NavigationStack { CarPlayPanel(ride:ride) }
                } else if ProcessInfo.processInfo.arguments.contains("-dial-preview") {
                    NavigationStack { FaceSettings(ride:ride) }
                } else {
                    Dashboard(ride:ride)
                }
                #else
                Dashboard(ride:ride)
                #endif
            }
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
    private var accent: Color { Color(Cluster.colors[ride.theme]) }
    private var surface: Color { Color(red:0.066,green:0.096,blue:0.14) }
    private var simulating: Bool { ride.previewing || ride.demo }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:18) {
                    header
                    instrument
                    rideControl
                    HStack(spacing:14) {
                        NavigationLink {
                            List {
                                NavigationPanel(ride:ride, key:$ride.searchKey,
                                                keyword:$ride.searchText, places:$ride.results)
                                MediaPanel(ride:ride)
                            }.navigationTitle("导航").navigationBarTitleDisplayMode(.inline)
                        } label: {
                            tile("导航",ride.guiding ? "路线引导中" : "搜索目的地","location.north.fill",accent)
                        }
                        NavigationLink { CarPlayPanel(ride:ride) } label: {
                            tile("CarPlay","选择接收器","car.fill",Color(red:0.38,green:0.91,blue:0.75))
                        }
                    }
                    NavigationLink { FaceSettings(ride:ride) } label: {
                        HStack(spacing:12) {
                            Image(systemName:"gauge.with.needle").foregroundStyle(accent)
                            Text("表盘与演示").font(.subheadline.bold())
                            Spacer()
                            Text(ride.design.title).font(.footnote.bold()).foregroundStyle(accent)
                            Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.padding(.horizontal,18).frame(minHeight:56)
                            .background(surface,in:RoundedRectangle(cornerRadius:18))
                    }
                    if ride.guiding { Text(ride.navigation).font(.callout.bold()) }
                    if !ride.forecast.isEmpty { Text(ride.forecast).font(.footnote) }
                }.buttonStyle(.plain).padding(.horizontal,18).padding(.vertical,14)
                    .frame(maxWidth:620).frame(maxWidth:.infinity)
            }
            .background(LinearGradient(colors:[Color(red:0.042,green:0.087,blue:0.14),
                Color(red:0.018,green:0.03,blue:0.055)],startPoint:.top,endPoint:.center).ignoresSafeArea())
            .toolbar(.hidden,for:.navigationBar)
            .fullScreenCover(isPresented:$expanded) {
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage:ride.frame).resizable().scaledToFit()
                }.contentShape(Rectangle()).onTapGesture { expanded = false }
            }
        }
    }

    private var header: some View {
        HStack(spacing:5) {
            ForEach(0..<3,id:\.self) { i in
                Rectangle().fill(i == 2 ? Color.orange : accent)
                    .frame(width:5,height:21).transformEffect(CGAffineTransform(a:1,b:0,c:-0.33,d:1,tx:3,ty:0))
            }
            Text("SharkOS").font(.system(size:26,weight:.black)).italic().padding(.leading,5)
            Spacer()
            NavigationLink { RideSettings(ride:ride) } label: {
                Image(systemName:"gearshape").font(.title3).frame(width:44,height:44)
                    .background(.white.opacity(0.07),in:Circle())
            }.accessibilityLabel("设置")
        }.padding(.horizontal,3)
    }

    private var instrument: some View {
        VStack(spacing:14) {
            HStack {
                Text("白鲨二代  ·  6 寸").font(.subheadline.bold())
                Spacer()
                if simulating {
                    Button("退出演示") { ride.stopPreview(); ride.demo = false }.foregroundStyle(.orange)
                } else {
                    Button { expanded = true } label: {
                        Label("放大",systemImage:"arrow.up.left.and.arrow.down.right")
                    }.foregroundStyle(.secondary)
                }
            }.font(.footnote.weight(.medium)).padding(.horizontal,6)
            Button { expanded = true } label: {
                Image(uiImage:ride.frame).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius:13))
            }.accessibilityLabel("放大仪表")
            HStack(spacing:8) {
                Circle().fill(simulating ? .orange : ride.casting ? accent : .gray).frame(width:7,height:7)
                Text(simulating ? "本机演示 · 模拟数据" : ride.status)
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
            }.padding(.horizontal,6)
            Button {
                if ride.casting { ride.disconnect() } else { ride.cast() }
            } label: {
                Label(ride.casting ? "停止投屏" : "连接仪表投屏",
                      systemImage:ride.casting ? "stop.fill" : "airplayvideo")
                    .font(.headline).frame(maxWidth:.infinity).padding(.vertical,15)
                    .foregroundStyle(.black)
                    .background(ride.casting ? Color.orange : accent,in:RoundedRectangle(cornerRadius:14))
            }
        }.padding(13).background(surface,in:RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).stroke(accent.opacity(0.16)))
    }

    private var rideControl: some View {
        Button {
            if ride.recording { ride.finish() } else { ride.begin() }
        } label: {
            HStack(spacing:14) {
                Image(systemName:ride.recording ? "stop.fill" : "play.fill")
                    .foregroundStyle(.orange).font(.title3)
                    .frame(width:46,height:46).background(.orange.opacity(0.13),in:Circle())
                VStack(alignment:.leading,spacing:5) {
                    Text(ride.recording ? "结束骑行" : "开始骑行").font(.headline)
                    Text(ride.gps == "未开始记录" ? "GPS 测速与轨迹记录" : ride.gps)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName:"waveform.path.ecg").font(.title2).foregroundStyle(.orange)
            }.padding(17).background(surface,in:RoundedRectangle(cornerRadius:20))
        }
    }

    private func tile(_ title:String,_ detail:String,_ icon:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Image(systemName:icon).foregroundStyle(color).font(.title2)
                Spacer()
                Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }.padding(.bottom,12)
            Text(title).font(.headline)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
            .background(LinearGradient(colors:[color.opacity(0.10),.clear],
                startPoint:.topLeading,endPoint:.bottomTrailing))
            .background(surface).clipShape(RoundedRectangle(cornerRadius:20))
    }
}

private struct FaceSettings: View {
    @ObservedObject var ride: Ride
    @State private var thumbnails: [SharkDial:UIImage] = [:]

    private func reload() {
        thumbnails = Dictionary(uniqueKeysWithValues:SharkDial.allCases.map {
            ($0,$0.example(theme:ride.theme).render())
        })
    }

    private var gallery: some View {
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:13) {
            ForEach(SharkDial.allCases) { design in
                let active = design == ride.design
                Button {
                    ride.design = design
                } label: {
                    VStack(spacing:7) {
                        if let preview = thumbnails[design] {
                            Image(uiImage:preview).resizable().scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius:8))
                        }
                        HStack {
                            Text(design.title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.78)
                            Spacer()
                            Image(systemName:active ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(active ? Color(Cluster.colors[ride.theme]) : .secondary)
                        }.padding(.horizontal,4)
                    }.padding(6)
                    .background(.white.opacity(active ? 0.09 : 0.035),in:RoundedRectangle(cornerRadius:13))
                    .overlay(RoundedRectangle(cornerRadius:13)
                        .stroke(active ? Color(Cluster.colors[ride.theme]) : .clear,lineWidth:1.5))
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .onAppear { reload() }
        .onChange(of:ride.theme) { _ in reload() }
    }
    var body: some View {
        VStack(spacing:0) {
            Image(uiImage:ride.frame).resizable().scaledToFit().frame(maxHeight:180).padding(.horizontal)
            List {
                Section {
                    gallery
                } header: { Text("表盘库 · 7 款") } footer: { Text("缩略图使用模拟数据。选择自动保存，导航和校准时优先显示对应画面。") }
                Section("强调色") {
                    Picker("强调色",selection:$ride.theme) {
                        Text(ride.design == .sport || ride.design == .apex ? "冰蓝竞速" : "原生配色").tag(0)
                        Text("熔岩橙").tag(1)
                        Text("极光绿").tag(2)
                    }.pickerStyle(.segmented)
                }
                Section {
                    Toggle("车速演示",isOn:$ride.demo).disabled(ride.previewing)
                    if ride.demo {
                        Slider(value:$ride.mockSpeed,in:0...80,step:1)
                    }
                    Button(ride.previewing ? "退出导航演示" : "预览导航 · 38 秒") {
                        if ride.previewing { ride.stopPreview() } else { ride.preview() }
                    }
                } footer: {
                    Text("演示使用模拟数据，仅在未骑行、未投屏时可用。")
                }.disabled(ride.recording || ride.casting)
                Section("画面校准") {
                    Toggle("边界测试图",isOn:$ride.grid)
                    Text("缩放 \(Int((ride.scale*100).rounded()))%")
                    Slider(value:$ride.scale,in:0.7...1.25,step:0.01)
                    Text("上下偏移 \(Int(ride.shift)) px")
                    Slider(value:$ride.shift,in:-60...60,step:1)
                    Button("恢复默认") { ride.scale = 1; ride.shift = 0; ride.grid = false }
                }.disabled(ride.previewing)
            }
        }.navigationTitle("表盘与演示").navigationBarTitleDisplayMode(.inline)
    }
}

private struct RideSettings: View {
    @ObservedObject var ride: Ride
    var body: some View {
        List {
            Section {
                Toggle("锁屏后继续骑行和投屏",isOn:$ride.background).disabled(ride.recording)
                if let url = ride.file, !ride.recording {
                    ShareLink(item:url) { Text("导出最近轨迹 CSV（含经纬度）") }
                }
            } header: { Text("GPS 骑行") }
            footer: { Text("记录前开启，后台定位会增加耗电，系统可能暂停。关闭时进入后台将结束记录和投屏。") }
            NavigationLink("蓝牙与电量") {
                List { BatteryPanel(battery:ride.battery) }.navigationTitle("蓝牙与电量")
            }
            NavigationLink("地图与声音") {
                List { MediaPanel(ride:ride) }.navigationTitle("地图与声音")
            }
            Section {
                ShareLink(item:ride.testReport) { Label("分享测试摘要",systemImage:"square.and.arrow.up") }
            } footer: { Text("包含投屏协商、后台时长、定位次数与算路状态，不含坐标、地点、密钥或蓝牙设备名称。") }
        }.navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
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
