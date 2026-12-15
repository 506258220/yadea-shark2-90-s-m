// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit

/// Socket work stays on one queue. Only the newest rendered frame is retained.
final class Projection {
    private let queue = DispatchQueue(label: "shark.projection", qos: .userInitiated)
    private let connection = YadeaConnection(log: { _ in })
    private let lock = NSLock()
    private var stopped = false
    private var latest: UIImage?

    func offer(_ frame: UIImage) {
        lock.withLock { latest = frame }
    }

    func stop() {
        lock.withLock { stopped = true }
        connection.requestStop()
    }

    func start(ready: @escaping (YadeaDisplay) -> Void, failed: @escaping (String) -> Void) {
        queue.async { [self] in
            defer { connection.finish() }
            do {
                let display = try connection.start(local: "0.0.0.0", target: YadeaProtocol.defaultAddress)
                guard display.negotiated, display.width <= 1280, display.height <= 720 else {
                    DispatchQueue.main.async { failed("未获得支持的仪表尺寸，请检查投屏模式") }
                    return
                }
                DispatchQueue.main.async { ready(display) }
                let interval = 1.0 / Double(min(10, display.fps))
                var cached: Data?
                while !lock.withLock({ stopped }) {
                    let tick = ProcessInfo.processInfo.systemUptime
                    try connection.checkHealth()
                    let image = lock.withLock { () -> UIImage? in
                        defer { latest = nil }
                        return latest
                    }
                    if let image {
                        cached = autoreleasepool {
                            for quality in [0.90, 0.75, 0.55, 0.35] {
                                if let data = image.jpegData(compressionQuality: CGFloat(quality)),
                                   data.count <= YadeaProtocol.imageHardLimit { return data }
                            }
                            return nil
                        }
                        if cached == nil {
                            DispatchQueue.main.async { failed("画面超过仪表容量，请重试") }
                            return
                        }
                    }
                    if let cached { try connection.sendJPEG(cached) }
                    Thread.sleep(forTimeInterval: max(0, interval - (ProcessInfo.processInfo.systemUptime - tick)))
                }
            } catch {
                DispatchQueue.main.async { failed("投屏中断，请检查仪表热点和本地网络权限。\n" + error.localizedDescription) }
            }
        }
    }
}
