// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit

struct Cluster {
    var speed: Double?
    var peak = 0.0
    var distance = 0.0
    var seconds = 0
    var battery: Int?
    var trace: [CGPoint] = []
    var theme = 0
    var grid = false
    var scale = 1.0
    var shift = 0.0
    var demo = false
    var width = 960
    var height = 368

    static let colors = [UIColor.systemMint, .systemOrange, .systemBlue]
    var tint: UIColor { Self.colors[theme] }

    func render() -> UIImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            let c = output.cgContext
            UIColor.black.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            let k = min(size.width / 960, size.height / 368) * CGFloat(scale)
            c.translateBy(x: (size.width - 960*k)/2, y: (size.height - 368*k)/2 + CGFloat(shift))
            c.scaleBy(x: k, y: k)
            draw(c)
        }
    }

    private func draw(_ c: CGContext) {
        let muted = UIColor(white: 0.72, alpha: 1)
        let panel = UIColor(red: 0.06, green: 0.11, blue: 0.15, alpha: 1)
        func label(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                   _ color: UIColor = .white, center: Bool = false) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .bold),
                .foregroundColor: color
            ]
            let text = s as NSString
            let dx = center ? text.size(withAttributes: attrs).width / 2 : 0
            text.draw(at: CGPoint(x: x-dx, y: y), withAttributes: attrs)
        }
        if grid {
            for n in [1, 8, 16, 32] {
                c.setStrokeColor((n == 1 ? UIColor.orange : tint).cgColor)
                c.stroke(CGRect(x: n, y: n, width: 960-2*n, height: 368-2*n), width: 2)
            }
            c.strokeEllipse(in: CGRect(x: 356, y: 60, width: 248, height: 248))
            label("\(width) × \(height)", 480, 139, 32, center: true)
            label("1 / 8 / 16 / 32 px", 480, 193, 21, tint, center: true)
            return
        }
        panel.setFill()
        UIBezierPath(roundedRect: CGRect(x: 400, y: 20, width: 540, height: 328), cornerRadius: 24).fill()
        for i in 0...80 {
            let angle = CGFloat(i - 40) * .pi / 60
            func radial(_ r: CGFloat) -> CGPoint {
                CGPoint(x: 202 + r*sin(angle), y: 190 - r*cos(angle))
            }
            c.setLineWidth(5)
            c.setLineCap(.round)
            c.setStrokeColor((Double(i) <= (speed ?? -1) ? tint : panel).cgColor)
            c.move(to: radial(i % 10 == 0 ? 138 : 149))
            c.addLine(to: radial(159))
            c.strokePath()
            if i % 10 == 0 {
                let point = radial(117)
                label("\(i)", point.x, point.y-10, 17, muted, center: true)
            }
        }
        label(demo ? "模拟预览" : speed == nil ? "等待定位" : "GPS", 202, 105, 20, tint, center: true)
        label(speed.map { String(format: "%.0f", $0) } ?? "–", 202, 122, 104, center: true)
        label("km/h", 202, 237, 22, muted, center: true)
        label("SHARK  /  Ⅱ", 202, 300, 26, tint, center: true)
        label("骑行轨迹", 425, 40, 22, tint)
        label(Date().formatted(date: .omitted, time: .shortened), 850, 40, 22, center: true)
        if trace.count < 2 {
            label(demo ? "模拟车速 · 仅手机预览" : "移动后显示 GPS 轨迹", 670, 138, 24, muted, center: true)
        } else {
            drawTrace(c)
        }
        let elapsed = String(format: "%02d:%02d", seconds/60, seconds%60)
        let values = [("里程 km", String(format: "%.2f", distance/1000)),
                      ("时长", elapsed), ("最高 km/h", String(format: "%.0f", peak)),
                      ("蓝牙电量", battery.map { "\($0)%" } ?? "–")]
        for (i, item) in values.enumerated() {
            let x = CGFloat(472 + i * 132)
            label(item.0, x, 255, 17, muted, center: true)
            label(item.1, x, 282, 30, i == 3 ? tint : .white, center: true)
        }
    }

    private func drawTrace(_ c: CGContext) {
        let points = trace.filter { $0.x.isFinite }
        guard let first = points.first else { return }
        let bounds = points.reduce(CGRect(origin: first, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }
        let k = min(460/max(1,bounds.width), 144/max(1,bounds.height))
        c.setStrokeColor(tint.cgColor)
        c.setLineWidth(5)
        c.setLineJoin(.round)
        var start = true
        var last = CGPoint.zero
        for p in trace {
            guard p.x.isFinite else { start = true; continue }
            last = CGPoint(x: 670+(p.x-bounds.midX)*k, y: 157+(p.y-bounds.midY)*k)
            if start { c.move(to: last) } else { c.addLine(to: last) }
            start = false
        }
        c.strokePath()
        UIColor.white.setFill()
        c.fillEllipse(in: CGRect(x: last.x-7, y: last.y-7, width: 14, height: 14))
    }
}
