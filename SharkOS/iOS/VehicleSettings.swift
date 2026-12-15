// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import CoreBluetooth
import PhotosUI

struct VehicleSettings: View {
    @ObservedObject var ride:Ride
    @ObservedObject var battery:Battery
    @State private var index = 0
    private let names = ["安全守护","灯光音效","感应解锁","骑行控制","智慧充电","智能仪表"]
    var body: some View {
        VStack(spacing:0) {
            ScrollViewReader { reader in
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:24) {
                        ForEach(names.indices,id:\.self) { i in
                            Button {
                                withAnimation { index = i; reader.scrollTo(i,anchor:.center) }
                            } label: {
                                VStack(spacing:7) {
                                    Text(names[i]).font(.headline).foregroundColor(index == i ? .primary : .secondary)
                                    Capsule().fill(index == i ? Color.orange : .clear).frame(width:22,height:3)
                                }
                            }.id(i)
                        }
                    }.padding(.horizontal,20).padding(.vertical,10)
                }
            }
            List {
                Section {
                    Label(battery.sample == nil ? "等待车辆通知" : "已收到车辆状态",systemImage:"scooter")
                        .foregroundStyle(.cyan)
                    Text("SharkOS 设置作用于手机和投屏。车辆数据只读，缺失项显示 —。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                switch index {
                case 0: safety
                case 1: sound
                case 2: access
                case 3: controls
                case 4: charging
                default: display
                }
                Section {
                    NavigationLink { FaceSettings(ride:ride) } label: {
                        Label("实验室 · 演示与校准",systemImage:"flask.fill")
                    }
                    NavigationLink { VehicleDetail(ride:ride,battery:battery) } label: {
                        Label("设备详情",systemImage:"doc.text.fill")
                    }
                }
            }.id(index)
        }.navigationTitle("车辆设置").navigationBarTitleDisplayMode(.inline)
    }
    private var safety: some View {
        Section {
            Toggle("自动保存停车点",isOn:$ride.saveParking)
            Toggle("骑行电子围栏",isOn:$ride.fenceEnabled)
            if ride.fenceEnabled {
                Stepper("离起点 \(ride.fenceMeters) 米",value:$ride.fenceMeters,in:100...5000,step:100)
                Text(ride.fenceStatus).font(.footnote)
            }
            LabeledContent("车辆锁定状态",value:battery.sample?.parkingLabel ?? "—")
            LabeledContent("车辆故障码",value:battery.sample.flatMap { $0.faultCodes.isEmpty ? nil : $0.faultSummary } ?? "—")
        } footer: {
            Text("围栏仅在记录骑行时按手机 GPS 距离提醒。无法监测手机离车后的车辆移动。")
        }
    }
    private var sound: some View {
        Section {
            Picker("投屏日夜模式",selection:$ride.ambient) {
                Text("自动").tag(0)
                Text("日间").tag(1)
                Text("夜间").tag(2)
            }
            Toggle("语音提示",isOn:$ride.spoken)
            if ride.spoken { Button("试听普通话提示") { ride.testVoice() } }
            SharkMusic(ride:ride).buttonStyle(.borderless)
        } footer: { Text("自动模式在当地 19 点至次日 7 点调暗投屏画面。音乐使用系统音乐 App。") }
    }
    private var access: some View {
        Section {
            LabeledContent("车辆锁定状态",value:battery.sample?.parkingLabel ?? "—")
            LabeledContent("边撑状态码",value:battery.sample?.sideBraceStatus.map { String($0) } ?? "—")
            NavigationLink("连接车辆蓝牙") {
                List { BatteryPanel(battery:battery) }.navigationTitle("蓝牙连接")
            }
        } footer: { Text("仅显示车辆上报的状态。蓝牙连接不会执行解锁或开机。") }
    }
    private var controls: some View {
        Section {
            LabeledContent("当前档位",value:battery.sample?.gearLabel ?? "—")
            LabeledContent("车辆车速",value:reading(battery.vehicleSpeed,"km/h"))
            Toggle("优先显示车辆车速",isOn:$ride.useVehicleSpeed).disabled(!ride.syncVehicle)
            Picker("超速提醒",selection:$ride.speedWarning) {
                Text("关闭").tag(0)
                ForEach([15,20,25,30,35,40,45,50,60],id:\.self) { Text("\($0) km/h").tag($0) }
            }
            Toggle("锁屏后继续骑行和投屏",isOn:$ride.background).disabled(ride.recording)
        } footer: { Text("超速时提示，不改变车辆限速。车辆车速超过 3 秒未更新时回到 GPS。锁屏骑行需要先开始记录。") }
    }
    private var charging: some View {
        Section {
            LabeledContent("充电状态",value:battery.sample?.chargingLabel ?? "—")
            LabeledContent("电池温度",value:reading(battery.sample?.batteryTempC,"°C"))
            LabeledContent("距充满",value:battery.sample?.fullChargeRemainingMin.map { "\($0) 分钟" } ?? "—")
            Picker("低电量提醒",selection:$ride.lowLevel) {
                Text("关闭").tag(0)
                ForEach([5,10,15,20,25,30,40],id:\.self) { Text("\($0)%").tag($0) }
            }.disabled(!ride.syncVehicle)
            NavigationLink("充电记录") { ChargeBook(ride:ride,battery:battery) }
        } footer: { Text("提醒依赖车辆电量通知。请先在智能仪表中开启信息同步。") }
    }
    private var display: some View {
        Section {
            NavigationLink("壁纸皮肤设置") { FaceSettings(ride:ride) }
            Text("投屏亮度 \(Int(ride.intensity * 100))%")
            Slider(value:$ride.intensity,in:0.45...1,step:0.05)
            Toggle("显示剩余里程",isOn:$ride.showRange)
            Toggle("车辆信息同步到表盘",isOn:$ride.syncVehicle)
            NavigationLink("投屏设置与诊断") { SharkDiagnostics(ride:ride,battery:battery) }
        } footer: { Text("优先显示车辆续航，缺失时根据历史耗电估算。样本不足时保留最高车速。亮度仅改变投屏图像。") }
    }
}

private func reading(_ n:Double?,_ unit:String) -> String {
    n.map { String(format:"%.1f", $0) + " " + unit } ?? "—"
}

struct VehicleDetail: View {
    @ObservedObject var ride:Ride
    @ObservedObject var battery:Battery
    var body: some View {
        List {
            Section("白鲨二代  ·  6 寸") {
                LabeledContent("目标固件",value:"1.28")
                LabeledContent("GPS 状态",value:ride.gps)
                LabeledContent("数据更新",value:battery.sample?.timestamp.formatted(date:.omitted,time:.standard) ?? "—")
                LabeledContent("车辆车速",value:reading(battery.vehicleSpeed,"km/h"))
                LabeledContent("车辆档位",value:battery.sample?.gearLabel ?? "—")
                LabeledContent("累计里程",value:reading(battery.sample?.odoKm,"km"))
                LabeledContent("小计里程",value:reading(battery.sample?.tripKm,"km"))
            }
            Section {
                LabeledContent("动力电量",value:battery.value.map { "\($0)%" } ?? "—")
                LabeledContent("电池电压",value:reading(battery.sample?.batteryVoltageV,"V"))
                LabeledContent("电池电流",value:reading(battery.sample?.batteryCurrentA,"A"))
                LabeledContent("功率",value:reading(battery.sample?.powerW,"W"))
                LabeledContent("电池温度",value:reading(battery.sample?.batteryTempC,"°C"))
                LabeledContent("车辆续航",value:reading(battery.sample?.remainingMileageKm,"km"))
                LabeledContent("历史估算",value:reading(ride.estimate,"km"))
            } header: { Text("电池与续航") }
            footer: { Text("按最近 30 次行程中至少 1 公里、耗电至少 2% 的有效样本计算。累计耗电达到 5% 才显示估算。") }
            BatteryPanel(battery:battery)
        }.navigationTitle("设备详情").navigationBarTitleDisplayMode(.inline)
    }
}

struct SharkDiagnostics: View {
    @ObservedObject var ride: Ride
    @ObservedObject var battery: Battery
    @State private var external = false
    @State private var identity = false
    @State private var ip: String?
    @Environment(\.scenePhase) private var phase
    private func update() {
        external = UIApplication.shared.canOpenURL(URL(string:"carwithin://start")!)
        identity = (try? AccessoryIdentityStore.load()) != nil
        ip = ride.localIP
    }
    var body: some View {
        List {
            Section {
                LabeledContent("Wi-Fi 地址",value:ip ?? "未取得")
                LabeledContent("投屏目标",value:SharkAddress.endpoint(local:ip,manual:ride.target) ?? "请检查网络或地址")
                TextField("仪表 IP · 留空自动",text:$ride.target).keyboardType(.decimalPad).disabled(ride.casting)
                Toggle("断线自动重连",isOn:$ride.autoRetry).disabled(ride.casting)
                Text(ride.status).font(.footnote)
                Button(ride.casting ? "停止投屏" : "连接仪表投屏") {
                    if ride.casting { ride.disconnect() } else { ride.cast() }
                }
            } header: { Text("自定义仪表") }
            footer: { Text("先加入仪表热点。自动尝试当前网段 .1，手动填写同网段 IP。中断后最多重试五次，手动停止可取消。") }
            Section("CarPlay") {
                LabeledContent("CarWithin",value:external ? "可调用" : "未找到")
                LabeledContent("内置 MFi 身份",value:identity ? "已载入" : "未载入")
                NavigationLink("CarPlay 设置") { CarPlayPanel(ride:ride) }
            }
            Section("连接诊断") {
                Text(ride.gps)
                Text(battery.status)
                Button("重新检查") { update() }
                ShareLink(item:ride.testReport) { Label("分享脱敏测试摘要",systemImage:"square.and.arrow.up") }
            }
        }.navigationTitle("连接诊断").navigationBarTitleDisplayMode(.inline)
            .onAppear { update() }.onChange(of:phase) { if $0 == .active { update() } }
    }
}

struct FaceWallpaper: View {
    @ObservedObject var ride:Ride
    @State private var photo:PhotosPickerItem?
    var body: some View {
        Section("投屏壁纸") {
            PhotosPicker(selection:$photo,matching:.images) { Label("从相册选择",systemImage:"photo") }
                .task(id:photo) {
                    guard let photo else { return }
                    do {
                        guard let data = try await photo.loadTransferable(type:Data.self),
                              let image = UIImage(data:data) else { throw CocoaError(.fileReadCorruptFile) }
                        try Task.checkCancellation()
                        ride.setWallpaper(image)
                    } catch { if !Task.isCancelled { ride.storageError = "无法读取照片" } }
                }
            if ride.wallpaper != nil { Button("移除壁纸",role:.destructive) { ride.setWallpaper(nil) } }
        }
    }
}
