// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

struct CarPlayPanel: View {
    @ObservedObject var ride: Ride
    @Environment(\.openURL) private var openURL
    @State private var ready = false
    @State private var picker = false
    @State private var remove = false
    @State private var showReceiver = false
    @State private var feedback = ""
    @State private var pending: Destination?
    private enum Destination { case external, embedded, stopExternal }

    var body: some View {
        List {
            Section {
                Button { request(.external) } label: {
                    Label("启动 CarWithin", systemImage:"arrow.up.forward.app.fill")
                }
                Button("停止 CarWithin 投屏") { request(.stopExternal) }
            } header: { Text("使用已安装的 CarWithin") }
            footer: { Text("跳转到 CarWithin，沿用它的认证和预设。请先让 iPhone 加入仪表热点。") }

            Section {
                Button { request(.embedded) } label: {
                    Label(ready ? "打开内置 CarPlay" : "查看接收器设置", systemImage:"car.fill")
                }
                LabeledContent("MFi 身份", value:ready ? "已载入" : "未导入")
                if ready {
                    Button("移除本机身份", role:.destructive) { remove = true }
                } else {
                    Button("导入已授权的身份文件夹") { picker = true }
                }
            } header: { Text("在 SharkOS 内使用") }
            footer: {
                Text("预设为白鲨二代 6 寸 · 960×368。首次使用需单独导入授权身份并在接收器中配置 Wi-Fi。身份存入本机钥匙串，源文件保留。")
            }
            if !feedback.isEmpty {
                Text(feedback).foregroundStyle(.orange).font(.subheadline)
            }
        }
        .navigationTitle("CarPlay")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            reload()
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-receiver-preview") {
                request(.embedded)
            }
            #endif
        }
        .fileImporter(isPresented:$picker, allowedContentTypes:[.folder]) { result in
            do {
                let url = try result.get()
                guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
                defer { url.stopAccessingSecurityScopedResource() }
                _ = try AccessoryIdentityStore.importAuthorizedFolder(url)
                feedback = ""
            } catch {
                feedback = "未能导入。请检查文件夹权限和授权材料是否完整、匹配。"
            }
            reload()
        }
        .confirmationDialog("从 SharkOS 钥匙串移除身份？", isPresented:$remove, titleVisibility:.visible) {
            Button("移除身份",role:.destructive) {
                AccessoryIdentityStore.deleteStoredIdentity()
                reload()
                feedback = ready ? "移除失败，请重试。" : ""
            }
        }
        .alert("切换投屏应用？", isPresented:Binding(
            get:{ pending != nil }, set:{ if !$0 { pending = nil } }
        ), presenting:pending) { destination in
            Button("确认切换") { activate(destination) }
            Button("取消",role:.cancel) {}
        } message: { _ in
            Text(pending != .embedded && ride.recording && !ride.background ?
                 "未开启后台骑行。切换将保存并结束记录，停止当前投屏和蓝牙读取。" :
                 "切换会停止自定义投屏和路线引导。当前 GPS 骑行可继续，锁屏时需提前开启后台骑行。")
        }
        .fullScreenCover(isPresented:$showReceiver,onDismiss:{
            ride.receiverOpen = false
            ride.becameActive()
        }) {
            ReceiverHost { showReceiver = false }.ignoresSafeArea().interactiveDismissDisabled()
        }
    }

    private func reload() { ready = (try? AccessoryIdentityStore.load()) != nil }

    private func request(_ destination: Destination) {
        if destination != .embedded, let url = URL(string:"carwithin://start"),
           !UIApplication.shared.canOpenURL(url) {
            feedback = "未找到 CarWithin，请先安装或选择内置接收器。"
            return
        }
        if ride.recording || ride.casting || ride.battery.active { pending = destination }
        else { activate(destination) }
    }

    private func activate(_ destination: Destination) {
        feedback = ""
        if destination == .embedded {
            do {
                let url = Bundle.main.url(forResource:"Shark2",withExtension:"cwprofile")
                guard let url else { throw CocoaError(.fileNoSuchFile) }
                let preset = try VehiclePreset.decode(Data(contentsOf:url))
                let store = VehiclePresetStore()
                if try !store.load().contains(where: { $0.id == preset.id }) {
                    try store.install(preset,source:nil)
                }
                UserDefaults.standard.set(preset.id,forKey:"importedVehiclePresetID")
            } catch {
                feedback = "白鲨预设加载失败，请检查安装包。"
                return
            }
        }
        ride.stopPreview()
        ride.demo = false
        if ride.casting { ride.disconnect() }
        if ride.recording && (destination == .embedded || ride.background) {
            ride.endRoute()
        } else {
            ride.finish()
            ride.battery.stop()
        }
        if destination == .embedded { ride.receiverOpen = true; showReceiver = true }
        else { send(destination == .stopExternal ? "stop" : "start") }
    }

    private func send(_ command: String) {
        guard let url = URL(string:"carwithin://\(command)") else { return }
        openURL(url) { accepted in
            feedback = accepted ? "" : "无法打开 CarWithin，请检查是否已安装且签名有效。"
        }
    }
}

private struct ReceiverHost: UIViewControllerRepresentable {
    let close: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let receiver = ReceiverViewController()
        let navigation = UINavigationController(rootViewController:receiver)
        receiver.loadViewIfNeeded()
        receiver.title = "CarPlay"
        receiver.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem:.close,
            primaryAction:UIAction { [weak receiver] _ in
                receiver?.handleProjectionCommand(.stop)
                close()
            })
        return navigation
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}
