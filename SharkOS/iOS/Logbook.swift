// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

struct SharkTrip: Codable, Identifiable {
    var id = UUID()
    var start = Date()
    var seconds = 0
    var meters = 0.0
    var peak = 0.0
    var initialSOC: Int?
    var finalSOC: Int?
    var finished = false
    var average: Double { seconds > 0 ? meters * 3.6 / Double(seconds) : 0 }
    var km: String { String(format:"%.2f", meters / 1000) }

    static func estimate(_ history:[Self], soc:Int?) -> Double? {
        guard let soc, (0...100).contains(soc) else { return nil }
        var meters = 0.0, consumed = 0
        for trip in history.prefix(30) where trip.finished && trip.meters >= 1000 {
            guard let a = trip.initialSOC, let b = trip.finalSOC, a-b >= 2 else { continue }
            meters += trip.meters
            consumed += a-b
        }
        guard consumed >= 5 else { return nil }
        return meters * Double(soc) / Double(consumed) / 1000
    }
}

struct SharkCharge: Codable, Identifiable {
    var id = UUID()
    var start = Date()
    var from: Int
    var end: Date?
    var to: Int?
}

struct SharkParking: Codable {
    let point: Geo
    let date: Date
    let accuracy: Double
}

struct RiderData: Codable {
    var parking: SharkParking?
    var saved: [String:Place] = [:]
    var charges: [SharkCharge] = []
    var cycles: Double {
        Double(charges.reduce(0) { $0 + max(0, ($1.to ?? $1.from) - $1.from) })/100
    }
}

/// CSV rows are appended. Each small, atomic metadata file doubles as a recovery checkpoint.
struct RideFiles {
    let root: URL
    static let header = "unix_time,latitude,longitude,accuracy_m,speed_kmh,distance_m\n"

    init(root: URL = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("SharkRides",isDirectory:true)) {
        self.root = root
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        var folder = root
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
    }

    var info: URL { root.appendingPathComponent("rider.json") }
    func csv(_ trip:SharkTrip) -> URL { root.appendingPathComponent(trip.id.uuidString+".csv") }
    func meta(_ trip:SharkTrip) -> URL { root.appendingPathComponent(trip.id.uuidString+".trip") }

    func load() throws -> RiderData {
        guard FileManager.default.fileExists(atPath:info.path) else { return RiderData() }
        return try JSONDecoder().decode(RiderData.self,from:Data(contentsOf:info))
    }

    func save(_ data:RiderData) throws {
        try JSONEncoder().encode(data).write(to:info,options:.atomic)
    }

    func history() throws -> [SharkTrip] {
        let files = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
        return files.filter { $0.pathExtension == "trip" }.compactMap {
            try? JSONDecoder().decode(SharkTrip.self,from:Data(contentsOf:$0))
        }.sorted { $0.start > $1.start }
    }

    func checkpoint(_ trip:SharkTrip, pending:inout String) throws {
        let url = csv(trip)
        if !FileManager.default.fileExists(atPath:url.path) {
            try Data(Self.header.utf8).write(to:url,options:.atomic)
        }
        if !pending.isEmpty {
            let file = try FileHandle(forWritingTo:url)
            defer { try? file.close() }
            let offset = try file.seekToEnd()
            do { try file.write(contentsOf:Data(pending.utf8)) }
            catch {
                try? file.truncate(atOffset:offset)
                throw error
            }
            pending = ""
        }
        try JSONEncoder().encode(trip).write(to:meta(trip),options:.atomic)
    }

    func remove(_ trip:SharkTrip) throws {
        for url in [csv(trip),meta(trip)] where FileManager.default.fileExists(atPath:url.path) {
            try FileManager.default.removeItem(at:url)
        }
    }
}

enum SharkAddress {
    static func endpoint(local:String?, manual:String) -> String? {
        func subnet(_ ip:String) -> String? {
            let parts = ip.split(separator:".",omittingEmptySubsequences:false).compactMap { UInt8($0) }
            guard parts.count == 4, parts.map(String.init).joined(separator:".") == ip,
                  parts[3] > 0, parts[3] < 255,
                  parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1])) ||
                  (parts[0] == 192 && parts[1] == 168) else { return nil }
            return parts.prefix(3).map(String.init).joined(separator:".")
        }
        guard let local, let prefix = subnet(local) else { return nil }
        let candidate = manual.isEmpty ? prefix+".1" : manual
        guard candidate != local, subnet(candidate) == prefix else { return nil }
        return candidate
    }
}
