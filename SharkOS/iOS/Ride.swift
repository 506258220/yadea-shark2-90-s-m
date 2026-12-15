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
    @Published var background = UserDefaults.standard.object(forKey:"ride.background") as? Bool ?? false { didSet { UserDefaults.standard.set(background,forKey:"ride.background") } }
    @Published var navigation = ""
    @Published var searchKey = ""
    @Published var searchText = ""
    @Published var results: [Place] = []
    @Published var guiding = false
    @Published var streets = UserDefaults.standard.object(forKey:"ride.streets") as? Bool ?? false {
        didSet { UserDefaults.standard.set(streets,forKey:"ride.streets"); reloadMap() }
    }
    @Published var mapSpan = UserDefaults.standard.object(forKey:"ride.mapSpan") as? Double ?? 750.0 {
        didSet { UserDefaults.standard.set(mapSpan,forKey:"ride.mapSpan"); reloadMap() }
    }
    @Published var autoPlan = UserDefaults.standard.object(forKey:"ride.autoPlan") as? Bool ?? false {
        didSet { UserDefaults.standard.set(autoPlan,forKey:"ride.autoPlan")
            if !autoPlan { cancelRetry() }
            gate = ReplanGate()
        }
    }
    @Published var spoken = UserDefaults.standard.object(forKey:"ride.spoken") as? Bool ?? true {
        didSet { UserDefaults.standard.set(spoken,forKey:"ride.spoken")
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
    @Published var theme = 0 {
        didSet {
            UserDefaults.standard.set(theme,forKey:"sportsTheme")
            if previewing { playExample() } else { refresh() }
        }
    }
    @Published var showTrace = UserDefaults.standard.object(forKey:"ride.showTrace") as? Bool ?? false { didSet { UserDefaults.standard.set(showTrace,forKey:"ride.showTrace"); refresh() } }
    @Published var grid = false { didSet { refresh() } }
    @Published var scale = UserDefaults.standard.object(forKey:"ride.scale") as? Double ?? 1.0 { didSet { UserDefaults.standard.set(scale,forKey:"ride.scale"); refresh() } }
    @Published var shift = UserDefaults.standard.object(forKey:"ride.shift") as? Double ?? 0.0 { didSet { UserDefaults.standard.set(shift,forKey:"ride.shift"); refresh() } }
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
    @Published var autoRetry = UserDefaults.standard.object(forKey:"ride.autoRetry") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoRetry,forKey:"ride.autoRetry"); refresh() }
    }
    @Published var target = UserDefaults.standard.object(forKey:"ride.target") as? String ?? "" {
        didSet { UserDefaults.standard.set(target,forKey:"ride.target"); refresh() }
    }
    @Published var saveParking = UserDefaults.standard.object(forKey:"ride.saveParking") as? Bool ?? true {
        didSet { UserDefaults.standard.set(saveParking,forKey:"ride.saveParking"); refresh() }
    }
    @Published var syncVehicle = UserDefaults.standard.object(forKey:"ride.syncVehicle") as? Bool ?? true {
        didSet { UserDefaults.standard.set(syncVehicle,forKey:"ride.syncVehicle"); refresh() }
    }
    @Published var useVehicleSpeed = UserDefaults.standard.object(forKey:"ride.useVehicleSpeed") as? Bool ?? false {
        didSet { UserDefaults.standard.set(useVehicleSpeed,forKey:"ride.useVehicleSpeed"); refresh() }
    }
    @Published var showRange = UserDefaults.standard.object(forKey:"ride.showRange") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showRange,forKey:"ride.showRange"); refresh() }
    }
    @Published var ambient = UserDefaults.standard.object(forKey:"ride.ambient") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(ambient,forKey:"ride.ambient"); refresh() }
    }
    @Published var intensity = UserDefaults.standard.object(forKey:"ride.intensity") as? Double ?? 1.0 {
        didSet { UserDefaults.standard.set(intensity,forKey:"ride.intensity"); refresh() }
    }
    @Published var lowLevel = UserDefaults.standard.object(forKey:"ride.lowLevel") as? Int ?? 20 {
        didSet { UserDefaults.standard.set(lowLevel,forKey:"ride.lowLevel"); refresh() }
    }
    @Published var speedWarning = UserDefaults.standard.object(forKey:"ride.speedWarning") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(speedWarning,forKey:"ride.speedWarning"); refresh() }
    }
    @Published var fenceEnabled = UserDefaults.standard.bool(forKey:"ride.fence") {
        didSet {
            UserDefaults.standard.set(fenceEnabled,forKey:"ride.fence")
            outside = false
            fenceStatus = "等待骑行定位"
        }
    }
    @Published var fenceMeters = UserDefaults.standard.object(forKey:"ride.radius") as? Int ?? 500 {
        didSet { UserDefaults.standard.set(fenceMeters,forKey:"ride.radius") }
    }
    @Published var fenceStatus = "等待骑行定位"
    private var outside = false
    @Published private(set) var wallpaper: UIImage?
    func setWallpaper(_ image:UIImage?) {
        let url = files.root.appendingPathComponent("wall.jpg")
        do {
            if let image, image.size.width > 0, image.size.height > 0 {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                let frame = UIGraphicsImageRenderer(size:CGSize(width:960,height:368),format:format).image { _ in
                    let ratio = max(960/image.size.width,368/image.size.height)
                    let w = image.size.width*ratio, h = image.size.height*ratio
                    image.draw(in:CGRect(x:(960-w)/2,y:(368-h)/2,width:w,height:h))
                }
                guard let jpeg = frame.jpegData(compressionQuality:0.86) else { throw CocoaError(.fileWriteUnknown) }
                try jpeg.write(to:url,options:.atomic)
                wallpaper = frame
            } else {
                try FileManager.default.removeItem(at:url)
                wallpaper = nil
            }
            refresh()
        } catch { storageError = "无法保存壁纸设置" }
    }
    private var observer: AnyCancellable?
    @Published var storageError = ""
    @Published private(set) var trips: [SharkTrip] = []
    @Published private(set) var rider = RiderData()
    @Published var receiverOpen = false
    @Published var nowPlaying = "" { didSet { refresh() } }
    let files = RideFiles()
    private var trip: SharkTrip?
    private var lastWrite = Date.distantPast
    private var retryCast: DispatchWorkItem?
    private var attempt = 0
    private var originalTarget: String?
    private var storageReady = false
    private var lastAlert = Date.distantPast
    private var lowAlerted = false
    var estimate: Double? { SharkTrip.estimate(trips,soc:battery.value) }
    var localIP: String? { YadeaMirrorNetwork.localIPv4Addresses(interface:"en0").first }
    var endpoint: String? { SharkAddress.endpoint(local:localIP,manual:target) }
    var lastParking: SharkParking? { rider.parking }

    func changeRider(_ edit: (inout RiderData) -> Void) {
        guard storageReady else { storageError = "本机记录不可用，请检查储存空间"; return }
        var copy = rider
        edit(&copy)
        do {
            try files.save(copy)
            rider = copy
        } catch { storageError = "保存失败，请检查可用空间" }
    }

    func deleteTrip(_ entry:SharkTrip) {
        do {
            try files.remove(entry)
            trips.removeAll { $0.id == entry.id }
            if file == files.csv(entry) { file = nil }
            refresh()
        } catch { storageError = "行程未能删除" }
    }

    @discardableResult
    private func checkpoint(final: Bool = false) -> Bool {
        guard var item = trip, lastFix != nil else { return false }
        item.seconds = cluster.seconds
        item.meters = cluster.distance
        item.peak = cluster.peak
        item.finalSOC = syncVehicle ? battery.value : nil
        item.finished = final
        do {
            try files.checkpoint(item,pending:&csv)
            lastWrite = Date()
            if final {
                trips.insert(item,at:0)
                file = files.csv(item)
                trip = nil
            }
            return true
        } catch {
            storageError = "轨迹写入失败，请检查储存空间"
            return false
        }
    }

    func quickRoute(_ place:Place) {
        guard !searchKey.isEmpty else { navigation = "请先填写高德 Web 服务 Key"; return }
        if !recording {
            queuedPlace = place
            begin()
            if !recording && !awaitingPermission { queuedPlace = nil; navigation = gps }
            else { navigation = "等待定位后前往 " + place.title }
        } else if current == nil {
            queuedPlace = place
            navigation = "等待定位后前往 " + place.title
        } else { plan(place,key:searchKey) }
    }
    @Published var queuedPlace: Place?

    override init() {
        super.init()
        do {
            try files.prepare()
            wallpaper = UIImage(contentsOfFile:files.root.appendingPathComponent("wall.jpg").path)
            trips = try files.history()
            rider = try files.load()
            storageReady = true
        } catch { storageError = "无法载入部分本机记录" }
        searchKey = SharkKey.load() ?? ""
        theme = max(0,min(Cluster.colors.count-1,UserDefaults.standard.integer(forKey:"sportsTheme")))
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        streetMap.changed = { [weak self] in self?.refresh() }
        voice.problem = { [weak self] error in self?.voiceError = error }
        observer = battery.$value.sink { [weak self] n in
            self?.cluster.battery = n
            DispatchQueue.main.async { [weak self] in self?.refresh() }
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
            if self.recording || self.battery.sample != nil || Calendar.current.component(.second, from: Date()) == 0 { self.refresh() }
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
        var example = Cluster()
        example.speed = 42
        example.demo = true
        example.peak = 52
        example.battery = 81
        example.distance = 21600
        example.seconds = 1964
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
        snapshot.intensity = intensity
        snapshot.ambient = ambient
        snapshot.song = nowPlaying
        snapshot.wallpaper = wallpaper
        if outside && fenceEnabled && recording { snapshot.warning = "超出围栏" }
        snapshot.battery = syncVehicle ? battery.value : nil
        if syncVehicle && showRange {
            snapshot.range = battery.sample?.remainingMileageKm ?? estimate
            snapshot.estimated = battery.sample?.remainingMileageKm == nil
        }
        if syncVehicle && useVehicleSpeed, let speed = battery.vehicleSpeed {
            snapshot.speed = speed
            snapshot.vehicleSpeed = true
        }
        if let level = snapshot.battery, lowLevel > 0 && level <= lowLevel {
            snapshot.warning = "电量偏低"
            if spoken && !lowAlerted && !receiverOpen && !demo {
                voice.say("车辆电量偏低")
                lowAlerted = true
            }
        } else { lowAlerted = false }
        if speedWarning > 0, let speed = snapshot.speed, speed > Double(speedWarning) {
            snapshot.warning = "注意车速"
            if spoken && !receiverOpen && !demo && Date().timeIntervalSince(lastAlert) > 60 {
                lastAlert = Date()
                voice.say("请注意车速")
            }
        }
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
            snapshot.warning = nil
            snapshot.range = nil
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
        if casting && !connected && retryCast != nil && autoRetry {
            retryCast?.cancel()
            startProjection()
        }
        UIApplication.shared.isIdleTimerDisabled = recording || casting || receiverOpen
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
        snapshot.intensity = intensity
        snapshot.ambient = ambient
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
        originalTarget = nil
        attempt = 0
        startProjection()
    }

    private func startProjection() {
        guard casting else { return }
        retryCast = nil
        guard let ip = localIP, let address = endpoint, originalTarget == nil || originalTarget == address else {
            failedProjection("请连接仪表热点，检查地址是否与 Wi-Fi 同网段")
            return
        }
        originalTarget = address
        status = attempt == 0 ? "正在连接雅迪仪表…" : "正在重连 · \(attempt)/5"
        let session = Projection()
        projection = session
        session.start(local:ip,target:address,ready: { [weak self, weak session] display in
            guard let self, let session, self.projection === session else { return }
            self.cluster.width = display.width
            self.cluster.height = display.height
            self.connected = true
            self.attempt = 0
            self.status = "投屏中 · \(display.width)×\(display.height) · 上限 \(min(display.fps,10)) FPS"
            self.note(self.status)
            self.refresh()
        }, failed: { [weak self, weak session] message in
            guard let self, let session, self.projection === session else { return }
            self.failedProjection(message)
        })
    }

    private func failedProjection(_ reason: String) {
        projection = nil
        connected = false
        note("投屏中断或未连接")
        guard autoRetry, casting, attempt < 5 else {
            disconnect()
            status = reason
            return
        }
        let delay = [2,4,8,12,16][attempt]
        attempt += 1
        status = "\(reason) · \(delay) 秒后重试 \(attempt)/5"
        let work = DispatchWorkItem { [weak self] in self?.startProjection() }
        retryCast = work
        DispatchQueue.main.asyncAfter(deadline:.now() + .seconds(delay),execute:work)
    }

    func disconnect() {
        retryCast?.cancel()
        retryCast = nil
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
        grid = false
        cluster.trace = []
        cluster.peak = 0
        cluster.distance = 0
        cluster.seconds = 0
        previous = nil
        origin = nil
        outside = false
        fenceStatus = "等待骑行定位"
        lastFix = nil
        current = nil
        csv = ""
        file = nil
        lastWrite = .distantPast
        trip = SharkTrip(initialSOC:syncVehicle ? battery.value : nil)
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
        queuedPlace = nil
        guard recording else { return }
        if saveParking, let current, let lastFix, abs(lastFix.timeIntervalSinceNow) < 10 {
            changeRider { $0.parking = SharkParking(point:current,date:lastFix,accuracy:accuracy) }
        }
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        streetMap.cancel()
        mapStatus = ""
        current = nil
        endRoute()
        recording = false
        fenceStatus = "等待骑行定位"
        note("结束 GPS 记录")
        UIApplication.shared.isIdleTimerDisabled = casting
        cluster.speed = nil
        gps = "本次没有有效定位"
        if lastFix != nil {
            gps = checkpoint(final:true) ? "已存入骑行历史" : "轨迹保存失败"
        }
        refresh()
    }

    func enteredBackground() {
        stopPreview()
        if recording { checkpoint() }
        if receiverOpen && !recording { return }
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
        queuedPlace = nil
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
            if let place = queuedPlace {
                queuedPlace = nil
                plan(place,key:searchKey)
            }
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
            if fenceEnabled, let origin {
                let radius = fix.distance(from:origin)
                if radius > Double(fenceMeters)+fix.horizontalAccuracy && !outside {
                    outside = true
                    if spoken && !receiverOpen { voice.say("已离开骑行围栏") }
                } else if radius < Double(fenceMeters)-fix.horizontalAccuracy { outside = false }
                fenceStatus = "距起点 \(Int(radius)) 米 · " + (outside ? "围栏外" : "围栏内")
            }
            let speed = cluster.speed.map { String(format: "%.2f", $0) } ?? ""
            csv += "\(fix.timestamp.timeIntervalSince1970),\(fix.coordinate.latitude),\(fix.coordinate.longitude),\(fix.horizontalAccuracy),\(speed),\(cluster.distance)\n"
            if Date().timeIntervalSince(lastWrite) >= 5 { checkpoint() }
        }
        refresh()
    }
}
