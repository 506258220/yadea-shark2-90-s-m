// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

@main
struct LogbookSmoke {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let files = RideFiles(root:root)
        try files.prepare()
        var entry = SharkTrip(seconds:360,meters:2000,peak:28,initialSOC:88,finalSOC:83)
        var rows = "1,1,2,3,4,5\n"
        try files.checkpoint(entry,pending:&rows)
        let recovered = try files.history()
        precondition(rows.isEmpty && recovered.count == 1 && !recovered[0].finished)
        precondition(SharkTrip.estimate(recovered,soc:60) == nil)
        rows = "2,1,2,3,4,5\n"
        entry.finished = true
        try files.checkpoint(entry,pending:&rows)
        let result = try files.history()
        precondition(result.count == 1 && result[0].average == 20)
        precondition(SharkTrip.estimate(result,soc:60) == 24)
        let csv = try String(contentsOf:files.csv(entry),encoding:.utf8)
        precondition(csv.split(separator:"\n").count == 3)
        var data = RiderData()
        data.charges = [SharkCharge(from:15,end:Date(),to:75),SharkCharge(from:10)]
        data.parking = SharkParking(point:Geo(1,2),date:Date(),accuracy:4)
        data.saved["家"] = Place(id:"demo",title:"A",address:"B",location:Geo(1,2))
        try files.save(data)
        let copy = try files.load()
        precondition(copy.cycles == 0.6 && copy.saved["家"]?.title == "A" && copy.parking?.accuracy == 4)
        try files.remove(entry)
        let empty = try files.history()
        precondition(empty.isEmpty && !FileManager.default.fileExists(atPath:files.csv(entry).path))
        let ip = "192.168.7.22"
        precondition(SharkAddress.endpoint(local:ip,manual:"") == "192.168.7.1")
        precondition(SharkAddress.endpoint(local:ip,manual:"192.168.7.5") == "192.168.7.5")
        for bad in ["1.1.1.1","192.168.7.256","192.168.4.1",ip,"192.168.7.0","192.168.7.255"] {
            precondition(SharkAddress.endpoint(local:ip,manual:bad) == nil)
        }
        print("Ride history, recovery, range, charging, parking and endpoint checks passed")
    }
}
