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
    @Published var searchKey = ""
    @Published var searchText = ""
    @Published var results: [Place] = []
    @Published var guiding = false
    @Published var streets = false {
        didSet { reloadMap() }
    }
    @Published var mapSpan = 750.0 {
        didSet { reloadMap() }
    }
    @Published var autoPlan = false {
        didSet {
            if !autoPlan { cancelRetry() }
            gate = ReplanGate()
        }
    }
    @Published var spoken = true {
        didSet {
            if !spoken { voice.stop() }
            else { cues = VoiceCues() }
        }
    }
    @Published var voiceError = ""
    @Published var mapStatus = ""
    @Published var forecast = ""
    @Published private(set) var previewing = false
    private var previewTick = 0
    private var previewTrip: BikeRoute?
    private let voice = VoicePlayer()
    private let streetMap = StreetMap()
    private var cues = VoiceCues()
    private var gate = ReplanGate()
    private var destination: Place?
    private var client: AMap?
    private var rerouting = false
    private var retryID = UUID()
    private var retryTask: Task<Void,Never>?
    private var weatherTask: Task<Void,Never>?
    private var accuracy = Double.infinity
    private var report: [String] = []
    private var startedBackground: TimeInterval?
    private var bgFixes = 0

    private func note(_ event: String) {
        report.append(Date().formatted(date:.omitted,time:.standard) + "  " + event)
        if report.count > 120 { report.removeFirst() }
    }

    var testReport: String {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        let header = "SharkOS \(version) · iOS \(UIDevice.current.systemVersion) · 仅本次运行"
        return ([header] + report).joined(separator:"\n")
    }
    private var current: Geo?
    private var route: BikeRoute?
    private var planning: Task<Void,Never>?
    private var planID = UUID()
    @Published var casting = false
    @Published var file: URL?
    @Published var design = SharkDial(rawValue:UserDefaults.standard.string(forKey:"shark.dial") ?? "") ?? .apex {
        didSet {
            UserDefaults.standard.set(design.rawValue,forKey:"shark.dial")
            refresh()
        }
    }
    @Published var theme = 0 {
        didSet {
            UserDefaults.standard.set(theme,forKey:"sportsTheme")
            if previewing { playExample() } else { refresh() }
        }
    }
    @Published var showTrace = false { didSet { refresh() } }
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
        theme = max(0,min(Cluster.colors.count-1,UserDefaults.standard.integer(forKey:"sportsTheme")))
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        streetMap.changed = { [weak self] in self?.refresh() }
        voice.problem = { [weak self] error in self?.voiceError = error }
        observer = battery.$value.sink { [weak self] n in
            self?.cluster.battery = n
            self?.refresh()
        }
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.previewing {
                self.previewTick += 1
                self.playExample()
                return
            }
            if self.recording {
                self.cluster.seconds = Int(ProcessInfo.processInfo.systemUptime - self.startTime)
                if let t = self.lastFix, Date().timeIntervalSince(t) > 5 {
                    self.loseFix()
                }
            }
            if self.recording || Calendar.current.component(.second, from: Date()) == 0 { self.refresh() }
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-route-preview") {
            spoken = false
            DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
                self?.captureSamples()
                self?.preview()
            }
        }
        #endif
    }

    #if targetEnvironment(simulator)
    private func captureSamples() {
        let root = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
        let example = SharkDial.sport.example()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let sheet = UIGraphicsImageRenderer(size:CGSize(width:1968,height:1168),format:format).image { ctx in
            UIColor(rgb:0x141b25).setFill()
            ctx.fill(CGRect(x:0,y:0,width:1968,height:1168))
            for (i,dial) in SharkDial.allCases.filter({$0 != .sport}).enumerated() {
                let image = dial.example().render()
                image.draw(at:CGPoint(x:16+(i%2)*976,y:16+(i/2)*384))
                try? image.pngData()?.write(to:root.appendingPathComponent(dial.rawValue+".png"))
            }
        }
        try? sheet.pngData()?.write(to:root.appendingPathComponent("Collection.png"))
        var count = 0
        for dial in SharkDial.allCases {
            for theme in Cluster.colors.indices {
                for state in 0...3 {
                    autoreleasepool {
                        var data = dial.example(theme:theme)
                        if state == 0 { data.speed = nil; data.battery = nil; data.demo = false }
                        if state == 1 { data.speed = 0; data.battery = 5 }
                        if state == 3 { data.speed = 101; data.battery = 100; data.seconds = 37000; data.distance = 126543 }
                        let image = data.render()
                        precondition(image.size == CGSize(width:960,height:368))
                        guard let jpeg = Projection.encode(image), !jpeg.isEmpty, jpeg.count <= 81920 else {
                            fatalError("JPEG limit: \(dial) \(state) \(theme)")
                        }
                        count += 1
                    }
                }
            }
        }
        precondition(count == 84)
        try? Data(String(count).utf8).write(to:root.appendingPathComponent("DialChecks.txt"))
        for (name, image) in [("Sports",example.render()),("Waiting",Cluster().render())] {
            try? image.pngData()?.write(to:root.appendingPathComponent(name+".png"))
            try? Projection.encode(image)?.write(to:root.appendingPathComponent(name+".jpg"))
        }
    }
    #endif

    private func refresh() {
        if previewing { return }
        var snapshot = cluster
        snapshot.theme = theme
        snapshot.design = design
        snapshot.showTrace = showTrace
        snapshot.grid = grid
        snapshot.scale = scale
        snapshot.shift = shift
        if streets, recording, let current {
            streetMap.update(current,span:mapSpan)
            snapshot.street = streetMap.frame(at:current,line:cluster.guidance?.line ?? [])
            let note = snapshot.street == nil && streetMap.status == "街道底图 · 北向上"
                ? "已超出底图范围，使用路线或轨迹" : streetMap.status
            if mapStatus != note { mapStatus = note }
        }
        if demo && !casting && !recording {
            snapshot.demo = true
            snapshot.showTrace = false
            snapshot.speed = mockSpeed
            snapshot.peak = max(52,mockSpeed)
            snapshot.battery = 81
            snapshot.distance = 21600
            snapshot.seconds = 1964
        }
        frame = snapshot.render()
        if connected { projection?.offer(frame) }
    }

    private func reloadMap() {
        streetMap.cancel()
        mapStatus = ""
        refresh()
    }

    func becameActive() {
        if let start = startedBackground {
            let elapsed = Int(ProcessInfo.processInfo.systemUptime-start)
            note("返回前台，后台 \(elapsed) 秒，收到 \(bgFixes) 次定位")
            startedBackground = nil
        }
        if let t = lastFix, recording && Date().timeIntervalSince(t) > 5 { loseFix() }
        if recording { refresh() }
    }

    func testVoice() {
        voiceError = ""
        voice.say("语音测试。前方五十米，右转进入示例路。")
    }

    func preview() {
        guard !recording && !casting else { return }
        demo = false
        grid = false
        previewTick = 0
        previewing = true
        note("开始离线演示")
        cues = VoiceCues()
        let a = Geo(104,30), b = Geo(104,30.0016), c = Geo(104.002,30.0016)
        previewTrip = try? BikeRoute(legs:[
            .init(message:"沿示例公园直行，在演示路右转",points:[a,b],action:"右转进入演示路"),
            .init(message:"沿演示路直行，前往目的地",points:[b,c])
        ],origin:a)
        playExample()
    }

    func stopPreview() {
        guard previewing else { return }
        previewing = false
        note("退出离线演示")
        voice.stop()
        previewTrip = nil
        cues = VoiceCues()
        refresh()
    }

    private func playExample() {
        let t = previewTick
        if t >= 38 { stopPreview(); return }
        let x = min(1,Double(max(0,t-16))/17)
        let y = min(1,Double(t)/16)
        let detour = (21...25).contains(t)
        let here = Geo(104+0.002*x,30+0.0016*y+(detour ? 0.0008 : 0))
        guard var guide = previewTrip?.guidance(at:here) else { return }
        if detour { guide.detail = "模拟偏航 · 即将回到路线" }
        if spoken, let prompt = cues.next(guide) { voice.say(t == 0 ? "模拟导航。"+prompt : prompt) }
        var snapshot = Cluster()
        snapshot.theme = theme
        snapshot.demo = true
        snapshot.seconds = t
        snapshot.speed = guide.arrived ? 0 : 40
        snapshot.distance = 178*y+193*x
        snapshot.guidance = guide
        snapshot.street = StreetMap.example(guide.line,position:CGPoint(x:303+193*x,y:92+178*(1-y)-(detour ? 89 : 0)))
        frame = snapshot.render()
        #if targetEnvironment(simulator)
        if t == 6 {
            let root = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
            try? frame.pngData()?.write(to:root.appendingPathComponent("Navigation.png"))
            try? Projection.encode(frame)?.write(to:root.appendingPathComponent("Navigation.jpg"))
        }
        #endif
    }

    func cast() {
        guard !casting else { return }
        stopPreview()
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
            self.note(self.status)
            self.refresh()
        }, failed: { [weak self, weak session] message in
            guard let self, let session, self.projection === session else { return }
            self.disconnect()
            self.note("仪表连接失败或中断")
            self.status = message
        })
    }

    func disconnect() {
        if casting { note("停止投屏") }
        projection?.stop()
        projection = nil
        connected = false
        casting = false
        status = "已停止投屏"
        UIApplication.shared.isIdleTimerDisabled = recording
    }

    func begin() {
        guard !recording else { return }
        stopPreview()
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
        note(background ? "开始 GPS 记录，允许后台" : "开始 GPS 记录，仅前台")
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
        streetMap.cancel()
        mapStatus = ""
        current = nil
        endRoute()
        recording = false
        note("结束 GPS 记录")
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
        stopPreview()
        streetMap.cancel(clear:false)
        if background && recording {
            startedBackground = ProcessInfo.processInfo.systemUptime
            bgFixes = 0
            note("进入后台骑行")
            return
        }
        disconnect()
        finish()
        battery.stop()
    }

    func endRoute() {
        cancelRetry()
        weatherTask?.cancel()
        weatherTask = nil
        cluster.weather = nil
        forecast = ""
        voice.stop()
        cues = VoiceCues()
        gate = ReplanGate()
        client = nil
        destination = nil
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
                self.note("电动车算路成功")
                self.client = AMap(key:key)
                self.destination = place
                if let district = place.district, !district.isEmpty {
                    self.loadWeather(district,id:id,key:key)
                }
                self.navigation = "前往 " + place.title
                self.updateGuide()
                self.refresh()
            } catch {
                guard let self, self.planID == id else { return }
                self.guiding = false
                self.note("电动车算路失败")
                self.navigation = (error as? RouteError)?.message ?? "规划失败，请检查网络后重试"
            }
        }
    }

    private func loadWeather(_ district: String, id: UUID, key: String) {
        weatherTask = Task { @MainActor [weak self] in
            let result = try? await AMap(key:key).weather(in:district)
            guard let self, self.planID == id else { return }
            self.cluster.weather = result
            self.forecast = result.map { "目的地天气 · " + $0 } ?? "目的地天气暂不可用"
            self.refresh()
        }
    }

    private func cancelRetry() {
        retryID = UUID()
        retryTask?.cancel()
        retryTask = nil
        if rerouting, let destination { navigation = "前往 " + destination.title }
        rerouting = false
    }

    private func retryRoute(from fix: Geo) {
        guard let client, let destination, !rerouting else { return }
        let id = UUID()
        retryID = id
        rerouting = true
        note("偏航触发重算")
        navigation = "正在重新规划…"
        if spoken { voice.say("正在重新规划路线") }
        retryTask = Task { @MainActor [weak self] in
            do {
                let result = try await client.plan(from:fix,to:destination)
                guard let self, id == self.retryID else { return }
                self.rerouting = false
                self.route = result
                self.navigation = "已重算 · " + destination.title
                self.note("重算成功")
                self.cues = VoiceCues()
                self.updateGuide()
                self.refresh()
            } catch {
                guard let self, id == self.retryID else { return }
                self.rerouting = false
                self.navigation = "重算失败，保留原路线，持续偏航时将重试"
                self.note("重算失败")
                if self.spoken { self.voice.say("重算失败，请确认网络和路线") }
                self.updateGuide()
                self.refresh()
            }
        }
    }

    private func updateGuide() {
        guard route != nil else { return }
        if let current, let lastFix, abs(lastFix.timeIntervalSinceNow) < 5 {
            guard var guide = route?.guidance(at:current) else { return }
            if !guide.offRoute && rerouting { cancelRetry() }
            if spoken, let prompt = cues.next(guide) { voice.say(prompt) }
            if autoPlan && !rerouting && gate.check(offRoute:guide.offRoute, accuracy:accuracy,
                                                     now:lastFix.timeIntervalSince1970) {
                retryRoute(from:current)
            }
            if guide.offRoute && autoPlan {
                guide.detail = rerouting ? "正在重新规划…" : "等待精确定位或重试"
            }
            cluster.guidance = guide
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
            if startedBackground != nil { bgFixes += 1 }
            current = Geo(fix.coordinate.longitude,fix.coordinate.latitude)
            accuracy = fix.horizontalAccuracy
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
