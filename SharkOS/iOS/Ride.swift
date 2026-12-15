// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit
import CoreLocation
import Combine

final class Ride: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var frame = Cluster().render()
    @Published var status = "先加入仪表热点，再开启投屏"
    @Published var gps = "未开始记录"
    private var awaitingPermission = false
    @Published var recording = false
    @Published var background = false
    @Published var navigation = ""
    @Published var guiding = false
    private var current: Geo?
    private var route: BikeRoute?
    private var planning: Task<Void,Never>?
    private var planID = UUID()
    @Published var casting = false
    @Published var file: URL?
    @Published var theme = 0 { didSet { refresh() } }
    @Published var grid = false { didSet { refresh() } }
    @Published var scale = 1.0 { didSet { refresh() } }
    @Published var shift = 0.0 { didSet { refresh() } }
    @Published var demo = false { didSet { refresh() } }
    @Published var mockSpeed = 42.0 { didSet { refresh() } }
    let battery = Battery()
    private let location = CLLocationManager()
    private var cluster = Cluster()
    private var projection: Projection?
    private var connected = false
    private var previous: CLLocation?
    private var lastFix: Date?
    private var origin: CLLocation?
    private var startTime: TimeInterval = 0
    private var csv = ""
    private var clock: Timer?
    private var observer: AnyCancellable?

    override init() {
        super.init()
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-route-preview") {
            cluster.guidance = Guidance(instruction:"模拟路线 · 前方右转进入示例路",detail:"本段余 90 m · 全程余 1.8 km",
                line:[CGPoint(x:0,y:110), .zero, CGPoint(x:0,y:-90), CGPoint(x:150,y:-90)])
        }
        #endif
        observer = battery.$value.sink { [weak self] n in
            self?.cluster.battery = n
            self?.refresh()
        }
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.recording {
                self.cluster.seconds = Int(ProcessInfo.processInfo.systemUptime - self.startTime)
                if let t = self.lastFix, Date().timeIntervalSince(t) > 5 {
                    self.loseFix()
                }
            }
            if self.recording || Calendar.current.component(.second, from: Date()) == 0 { self.refresh() }
        }
    }

    private func refresh() {
        var snapshot = cluster
        snapshot.theme = theme
        snapshot.grid = grid
        snapshot.scale = scale
        snapshot.shift = shift
        if demo && !casting && !recording {
            snapshot.demo = true
            snapshot.speed = mockSpeed
        }
        frame = snapshot.render()
        if connected { projection?.offer(frame) }
    }

    func cast() {
        guard !casting else { return }
        demo = false
        casting = true
        UIApplication.shared.isIdleTimerDisabled = true
        status = "正在连接雅迪仪表…"
        let session = Projection()
        projection = session
        session.start(ready: { [weak self, weak session] display in
            guard let self, let session, self.projection === session else { return }
            self.cluster.width = display.width
            self.cluster.height = display.height
            self.connected = true
            self.status = "投屏中 · \(display.width)×\(display.height) · 上限 \(min(display.fps,10)) FPS"
            self.refresh()
        }, failed: { [weak self, weak session] message in
            guard let self, let session, self.projection === session else { return }
            self.disconnect()
            self.status = message
        })
    }

    func disconnect() {
        projection?.stop()
        projection = nil
        connected = false
        casting = false
        status = "已停止投屏"
        UIApplication.shared.isIdleTimerDisabled = recording
    }

    func begin() {
        guard !recording else { return }
        if location.authorizationStatus == .notDetermined {
            awaitingPermission = true
            gps = "等待定位授权"
            location.requestWhenInUseAuthorization()
            return
        }
        guard [.authorizedAlways, .authorizedWhenInUse].contains(location.authorizationStatus) else {
            gps = "请在设置中允许使用期间定位"
            return
        }
        demo = false
        cluster.trace = []
        cluster.peak = 0
        cluster.distance = 0
        cluster.seconds = 0
        previous = nil
        origin = nil
        lastFix = nil
        current = nil
        csv = "unix_time,latitude,longitude,accuracy_m,speed_kmh,distance_m\n"
        startTime = ProcessInfo.processInfo.systemUptime
        recording = true
        gps = "等待 GPS 定位"
        UIApplication.shared.isIdleTimerDisabled = true
        location.allowsBackgroundLocationUpdates = background
        location.showsBackgroundLocationIndicator = background
        location.pausesLocationUpdatesAutomatically = !background
        location.startUpdatingLocation()
        refresh()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if recording && [.denied,.restricted].contains(manager.authorizationStatus) {
            finish()
            gps = "定位权限已关闭，记录已停止"
        }
        guard awaitingPermission, manager.authorizationStatus != .notDetermined else { return }
        awaitingPermission = false
        begin()
    }

    func finish() {
        awaitingPermission = false
        guard recording else { return }
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        endRoute()
        recording = false
        UIApplication.shared.isIdleTimerDisabled = casting
        cluster.speed = nil
        gps = "本次没有有效定位"
        if lastFix != nil {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("SharkOS-\(Int(Date().timeIntervalSince1970)).csv")
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                file = url
                gps = "记录结束，请及时导出最近一次轨迹"
            } catch { gps = "轨迹保存失败" }
        }
        refresh()
    }

    func enteredBackground() {
        guard !background || !recording else { return }
        disconnect()
        finish()
        battery.stop()
    }

    func endRoute() {
        planID = UUID()
        planning?.cancel()
        planning = nil
        route = nil
        navigation = ""
        guiding = false
        cluster.guidance = nil
        refresh()
    }

    func plan(_ place: Place, key: String) {
        guard recording, let current, let lastFix, abs(lastFix.timeIntervalSinceNow) < 5 else {
            navigation = "请先开始 GPS 记录，等待有效定位"
            return
        }
        endRoute()
        let id = planID
        navigation = "正在规划电动车路线…"
        guiding = true
        planning = Task { @MainActor [weak self] in
            do {
                let result = try await AMap(key:key).plan(from:current,to:place)
                guard let self, self.planID == id else { return }
                self.route = result
                self.navigation = "前往 " + place.title
                self.updateGuide()
                self.refresh()
            } catch {
                guard let self, self.planID == id else { return }
                self.guiding = false
                self.navigation = (error as? RouteError)?.message ?? "规划失败，请检查网络后重试"
            }
        }
    }

    private func updateGuide() {
        guard route != nil else { return }
        if let current, let lastFix, abs(lastFix.timeIntervalSinceNow) < 5 {
            cluster.guidance = route?.guidance(at:current)
        } else {
            cluster.guidance = Guidance(instruction:"等待有效定位",detail:"引导已暂停")
        }
    }

    private func loseFix() {
        current = nil
        cluster.speed = nil
        gps = "定位暂时失效"
        updateGuide()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if recording { loseFix(); refresh() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard recording else { return }
        for fix in locations where (0...35).contains(fix.horizontalAccuracy) && abs(fix.timestamp.timeIntervalSinceNow) < 5 {
            if let lastFix, fix.timestamp <= lastFix { continue }
            let dt = previous.map { fix.timestamp.timeIntervalSince($0.timestamp) } ?? 0
            let d = previous.map { fix.distance(from: $0) } ?? 0
            if dt > 0 && dt < 15 && d/dt > 50 { continue }
            lastFix = fix.timestamp
            current = Geo(fix.coordinate.longitude,fix.coordinate.latitude)
            updateGuide()
            gps = "GPS 精度 ±\(Int(fix.horizontalAccuracy)) m"
            cluster.speed = (0...50).contains(fix.speed) ? fix.speed*3.6 : nil
            cluster.peak = max(cluster.peak, cluster.speed ?? 0)
            if previous == nil || dt >= 15 || d > max(4, fix.horizontalAccuracy*0.7) {
                if dt >= 15 { cluster.trace.append(CGPoint(x: CGFloat.nan, y: 0)) }
                else { cluster.distance += d }
                previous = fix
                if origin == nil { origin = fix }
                let base = origin?.coordinate ?? fix.coordinate
                let x = (fix.coordinate.longitude-base.longitude)*cos(base.latitude * .pi/180)
                cluster.trace.append(CGPoint(x: x*111320, y: (base.latitude-fix.coordinate.latitude)*111320))
                if cluster.trace.count > 3000 { cluster.trace.removeFirst(500) }
            }
            let speed = cluster.speed.map { String(format: "%.2f", $0) } ?? ""
            csv += "\(fix.timestamp.timeIntervalSince1970),\(fix.coordinate.latitude),\(fix.coordinate.longitude),\(fix.horizontalAccuracy),\(speed),\(cluster.distance)\n"
        }
        refresh()
    }
}
