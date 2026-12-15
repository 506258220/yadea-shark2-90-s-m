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
        print("Route parsing, progress, turn, deviation, arrival and malformed data passed")
    }
}
