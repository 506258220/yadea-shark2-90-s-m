import Foundation

// Compare the unmodified 1.1.3 preset engine with the native Yadea encoder.
@main struct YadeaPresetSmoke {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let package = try VehiclePresetPackage.decode(data)
        let profile = package.profiles[0]
        precondition(profile.controlPort == YadeaProtocol.controlPort && profile.videoPort == YadeaProtocol.videoPort)
        let rules = profile.protocolRules!
        precondition(rules.coalesceStartWrites == true && rules.initialSequence == 1 && !rules.usesH264)
        precondition(rules.heartbeat?.intervalMilliseconds == 1000)
        precondition(rules.frameLimit == YadeaProtocol.imageHardLimit)
        let date = Date(timeIntervalSince1970: 1795752306)
        let beat = try rules.controlBytes(rules.heartbeat!.exchange, counter: 1, now: date)
        let start = try rules.controlBytes(rules.start[0], counter: 0, now: date)
            + rules.controlBytes(rules.start[1], counter: 0, now: date)
        let end = try rules.controlBytes(rules.end!, counter: 1)
        precondition(beat == YadeaProtocol.heartbeat(now: date))
        precondition(start == YadeaProtocol.startup(now: date) && end == YadeaProtocol.end())
        let encoder = try rules.packetizer()
        for size in [1, 1433, 1434, 1435, 2868, 81920] {
            let frame = Data((0..<size).map { UInt8(truncatingIfNeeded: $0) })
            var expected: [Data] = [], actual: [Data] = []
            var serial: UInt32 = 0
            YadeaProtocol.forEachImageDatagram(jpeg: frame, sequence: 23, capturedAtMs: 0xFA123456) {
                expected.append($0)
            }
            try encoder.send(frame, sequence: 23, packetSequence: &serial, timestamp: 0xFA123456, keyframe: false) {
                actual.append($0)
            }
            precondition(!expected.isEmpty && actual == expected)
            print("PASS: \(size) bytes, \(actual.count) identical UDP packets")
        }
        let host = "127.0.0.1"
        let listener = try TailingSocket.listening(localIP: host, port: 0)
        defer { listener.close() }
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            do {
                let peer = try listener.accept(remoteIP: host)
                defer { peer.close() }
                let request = try peer.readExactly(46, timeout: 4)
                precondition(request.suffix(23) == YadeaProtocol.start())
                let other = YadeaProtocol.encode(command: 0x23, payload: Data())
                var response = YadeaProtocol.encode(command: 0x20, payload: Data([4,0,2,88,0,0,246,25]))
                response[2] = 0x4C
                response[20] &+= 0x10
                try peer.write(other + response.prefix(6))
                try peer.write(Data(response.dropFirst(6)))
                let stop = try peer.readExactly(23, timeout: 4)
                precondition(stop == end)
                done.signal()
            } catch { fatalError(String(describing: error)) }
        }
        let connection = try DeclaredJPEGConnection(local: host, target: host, controlPort: listener.localPort,
                                                    videoPort: 8889, rules: rules)
        let display = try connection.start { true }
        precondition(display == .init(width: 1024, height: 600, fps: 25))
        connection.finish()
        precondition(done.wait(timeout: .now() + 5) == .success)
        print("PASS: preset import, startup, heartbeat, TCP loopback negotiation and stop")
    }
}
