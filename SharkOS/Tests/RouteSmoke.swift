import Foundation

@main
struct RouteSmoke {
    static func main() throws {
        let origin = Geo(104,30)
        precondition(origin.query == "104.000000,30.000000")
        precondition(Geo("1,nan") == nil)
        let mock: AMap.Object = ["route":["paths":[["steps":[
            ["instruction":"前行后右转","polyline":"104,30;104,30.001"],
            ["instruction":"直行","polyline":"104,30.001;104.001,30.001"]
        ]]]]]
        let legs = try AMap.parse(mock)
        var trip = try BikeRoute(legs:legs,origin:origin)
        let first = trip.guidance(at:Geo(104,30.0002))
        precondition(first.instruction == "前行后右转" && first.detail.contains("89 m"))
        precondition(!first.line.isEmpty)
        let next = trip.guidance(at:Geo(104.0004,30.001))
        precondition(next.instruction == "直行")
        precondition(trip.guidance(at:Geo(104.002,30.003)).offRoute)
        precondition(trip.guidance(at:Geo(104.001,30.001)).instruction == "接近目的地")
        let longLeg = BikeRoute.Leg(message:"直行",points:[origin,Geo(104,30.02)])
        var resumed = try BikeRoute(legs:[longLeg],origin:origin)
        _ = resumed.guidance(at:origin)
        precondition(!resumed.guidance(at:Geo(104.0003,30.01)).offRoute)
        precondition((try? AMap.parse([:])) == nil)
        var gate = ReplanGate()
        for t in [0,1,2,3] {
            precondition(!gate.check(offRoute:true,accuracy:8,now:Double(t)))
        }
        precondition(!gate.check(offRoute:true,accuracy:40,now:4))
        for t in 5...60 {
            let shouldRequest = gate.check(offRoute:true,accuracy:8,now:Double(t))
            precondition(shouldRequest == (t == 9 || t == 54))
        }
        var jitter = ReplanGate()
        for t in 0...20 {
            precondition(!jitter.check(offRoute:t%4 != 0,accuracy:10,now:Double(t)))
        }
        var cues = VoiceCues()
        var prompt = Guidance(instruction:"直行",detail:"",meters:120,action:"右转")
        precondition(cues.next(prompt) == "直行")
        precondition(cues.next(prompt) == nil)
        prompt.meters = 45
        precondition(cues.next(prompt)?.contains("右转") == true)
        precondition(cues.next(prompt) == nil)
        prompt.offRoute = true
        precondition(cues.next(prompt) != nil)
        precondition(cues.next(prompt) == nil)
        prompt.offRoute = false
        prompt.arrived = true
        precondition(cues.next(prompt) != nil)
        precondition(cues.next(prompt) == nil)
        print("Route parsing, progress, turn, deviation, arrival, voice, reroute cooldown and malformed data passed")
    }
}
