// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

struct Geo: Equatable, Codable {
    let lon: Double
    let lat: Double
    init(_ lon: Double, _ lat: Double) { self.lon = lon; self.lat = lat }
    init?(_ pair: String) {
        let p = pair.split(separator: ",")
        guard p.count == 2, let x = Double(p[0]), let y = Double(p[1]),
              (-180...180).contains(x), (-90...90).contains(y) else { return nil }
        self.init(x,y)
    }
    var query: String { String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lon,lat) }
    func offset(_ base: Geo) -> Geo { Geo(lon-base.lon,lat-base.lat) }
    func local(_ origin: Geo) -> CGPoint {
        CGPoint(x: (lon-origin.lon)*111320*cos(origin.lat * .pi/180), y: (origin.lat-lat)*111320)
    }
}

struct Guidance {
    let instruction: String
    var detail: String
    var line: [CGPoint] = []
    var offRoute = false
    var arrived = false
    var leg = 0
    var meters = 0
    var action = ""
}

/// Only fresh, accurate, consecutive fixes count. Hold off after any request,
/// including a failed one, to avoid flooding the route service.
struct ReplanGate {
    private var first: TimeInterval?
    private var last: TimeInterval?
    private var count = 0
    private var attempted: TimeInterval?
    mutating func check(offRoute: Bool, accuracy: Double, now: TimeInterval) -> Bool {
        guard offRoute, (0...25).contains(accuracy) else {
            count = 0
            first = nil
            last = nil
            return false
        }
        if let last, now <= last { return false }
        if first == nil || now - (last ?? now) > 5 {
            first = now
            count = 0
        }
        last = now
        count += 1
        guard count >= 3, now - (first ?? now) >= 4,
              attempted.map({ now - $0 >= 45 }) ?? true else { return false }
        attempted = now
        count = 0
        first = nil
        return true
    }
}

struct VoiceCues {
    private var sent = Set<String>()
    mutating func next(_ guide: Guidance) -> String? {
        if guide.arrived {
            return sent.insert("arrival").inserted ? "接近目的地，请确认实际位置" : nil
        }
        if guide.offRoute {
            return sent.insert("off").inserted ? "已偏离路线，请留意路况" : nil
        }
        sent.remove("off")
        let leg = String(guide.leg)
        guard guide.meters > 0 else { return nil }
        let first = sent.insert(leg).inserted
        if guide.meters <= 55 && !guide.action.isEmpty {
            guard sent.insert(leg + "-near").inserted else { return nil }
            return "前方约\(guide.meters)米，\(guide.action)"
        }
        return first ? guide.instruction : nil
    }
}

struct BikeRoute {
    struct Leg {
        let message: String
        let points: [Geo]
        var action = ""
    }
    private struct Segment {
        let a, b: CGPoint
        let start, length: CGFloat
        let leg: Int
    }
    let origin: Geo
    private var segments: [Segment] = []
    private var ends: [CGFloat] = []
    private var messages: [String] = []
    private var actions: [String] = []
    private var progress: CGFloat?
    private var total: CGFloat = 0

    init(legs: [Leg], origin: Geo) throws {
        self.origin = origin
        for leg in legs {
            let points = leg.points.map { $0.local(origin) }
            for (a,b) in zip(points,points.dropFirst()) {
                let length = hypot(b.x-a.x,b.y-a.y)
                guard length > 0.01 else { continue }
                segments.append(Segment(a: a, b: b, start: total, length: length, leg: messages.count))
                total += length
            }
            ends.append(total)
            messages.append(leg.message)
            actions.append(leg.action)
        }
        guard !segments.isEmpty else { throw RouteError("未获得有效路线") }
    }

    mutating func guidance(at position: Geo) -> Guidance {
        let p = position.local(origin)
        var best = CGFloat.infinity, along: CGFloat = 0
        var lateralDistance = CGFloat.infinity
        var index = 0
        for (i,s) in segments.enumerated() {
            let dx = s.b.x-s.a.x, dy = s.b.y-s.a.y
            let fraction = min(1,max(0,((p.x-s.a.x)*dx+(p.y-s.a.y)*dy)/(s.length*s.length)))
            let distance = hypot(p.x-s.a.x-fraction*dx,p.y-s.a.y-fraction*dy)
            let candidate = s.start+fraction*s.length
            let penalty = progress.map { min(30,abs($0-candidate)*0.07) } ?? 0
            if distance+penalty < best {
                best = distance+penalty
                lateralDistance = distance
                along = candidate
                index = i
            }
        }
        let leg = segments[index].leg
        if lateralDistance > 52 {
            return Guidance(instruction:"已偏离路线", detail:"请停车后重新规划", offRoute:true)
        }
        progress = along
        if total-along < 12 && lateralDistance < 20 {
            return Guidance(instruction:"接近目的地", detail:"请确认实际位置",arrived:true)
        }
        let left = Int((ends[leg]-along).rounded())
        let toEnd = String(format: "%.1f km", (total-along)/1000)
        var line = [segments[index].a]
        for s in segments[index...] {
            line.append(s.b)
            if s.start+s.length-along > 400 { break }
        }
        return Guidance(instruction:messages[leg], detail:"本段余 \(left) m · 全程余 \(toEnd)",
                        line:line.map { CGPoint(x:$0.x-p.x,y:$0.y-p.y) },
                        leg:leg,meters:left,action:actions[leg])
    }
}

struct RouteError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Place: Identifiable, Codable {
    let id: String
    let title: String
    let address: String
    let location: Geo
    var district: String?
}

struct AMap {
    typealias Object = [String:Any]
    let key: String

    private func get(_ path: String, _ parameters: [String:String]) async throws -> Object {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "restapi.amap.com"
        url.path = path
        url.queryItems = (parameters.merging(["key":key]) { _,v in v }).map { URLQueryItem(name:$0.key,value:$0.value) }
        guard let endpoint = url.url else { throw RouteError("地址无效") }
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data,response) = try await session.data(for:URLRequest(url:endpoint,timeoutInterval:15))
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with:data) as? Object else { throw RouteError("高德服务不可用") }
        guard "\(obj["status"] ?? "")" == "1" else {
            let code = obj["infocode"] as? String ?? "未知"
            throw RouteError("高德错误 \(code)，请检查 Web 服务 Key、权限和配额")
        }
        return obj
    }

    func search(_ text: String) async throws -> [Place] {
        let result = try await get("/v3/place/text", ["keywords":text,"offset":"6","extensions":"base"])
        return (result["pois"] as? [Object] ?? []).compactMap { poi in
            guard let name = poi["name"] as? String, let raw = poi["location"] as? String,
                  let point = Geo(raw) else { return nil }
            let address = ["cityname","adname","address"].compactMap { poi[$0] as? String }.joined()
            return Place(id:poi["id"] as? String ?? raw,title:name,address:address,location:point,
                         district:poi["adcode"] as? String)
        }
    }

    func weather(in district: String) async throws -> String {
        let response = try await get("/v3/weather/weatherInfo",["city":district,"extensions":"base"])
        guard let live = (response["lives"] as? [Object])?.first,
              let temp = live["temperature"] as? String, let weather = live["weather"] as? String else {
            throw RouteError("当地暂无天气数据")
        }
        return "\(weather) \(temp)°"
    }

    private func convert(_ points: [Geo]) async throws -> [Geo] {
        let result = try await get("/v3/assistant/coordinate/convert",
                                   ["locations":points.map(\.query).joined(separator:"|"),"coordsys":"gps"])
        let converted = (result["locations"] as? String ?? "").components(separatedBy:";").compactMap { Geo($0) }
        guard converted.count == points.count else { throw RouteError("坐标转换失败") }
        return converted
    }

    static func parse(_ obj: Object) throws -> [BikeRoute.Leg] {
        guard let route = obj["route"] as? Object, let paths = route["paths"] as? [Object],
              let steps = paths.first?["steps"] as? [Object], !steps.isEmpty else { throw RouteError("未找到电动车路线") }
        return try steps.map { step in
            let points = (step["polyline"] as? String ?? "").components(separatedBy:";").compactMap { Geo($0) }
            guard points.count >= 2 else { throw RouteError("路线缺少分段坐标，无法引导") }
            let navi = step["navi"] as? Object
            let action = navi?["action"] as? String ?? ""
            let message = step["instruction"] as? String ?? ""
            return BikeRoute.Leg(message:message.isEmpty ? "沿路线骑行" : message,points:points,
                                 action:action == "无" ? "" : action)
        }
    }

    func plan(from gps: Geo, to place: Place) async throws -> BikeRoute {
        let start = try await convert([gps])[0]
        let result = try await get("/v5/direction/electrobike",[
            "origin":start.query,"destination":place.location.query,"show_fields":"polyline,navi"])
        let legs = try Self.parse(result)
        // Estimate offsets once per plan. Rerouting uses a new start fix.
        let delta = start.offset(gps)
        var anchors = [start]
        for point in legs.flatMap(\.points) {
            let d = point.local(anchors.last!)
            if hypot(d.x,d.y) > 600 { anchors.append(point) }
        }
        var offsets = [delta]
        for i in stride(from:1,to:anchors.count,by:30) {
            try Task.checkCancellation()
            let estimated = anchors[i..<min(i+30,anchors.count)].map { $0.offset(delta) }
            let mapped = try await convert(estimated)
            offsets += zip(mapped,estimated).map { $0.0.offset($0.1) }
        }
        var index = 0
        let corrected = legs.map { leg in
            BikeRoute.Leg(message:leg.message,points:leg.points.map { point in
                if index+1 < anchors.count && point == anchors[index+1] { index += 1 }
                return point.offset(offsets[index])
            },action:leg.action)
        }
        return try BikeRoute(legs:corrected,origin:gps)
    }
}
