// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit

struct Cluster {
    var speed: Double?
    var peak = 0.0
    var distance = 0.0
    var seconds = 0
    var battery: Int?
    var guidance: Guidance?
    var street: StreetFrame?
    var weather: String?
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
        if let street {
            let rect = CGRect(origin:CGPoint(x:332,y:0),size:StreetMap.size)
            c.saveGState()
            c.clip(to:rect)
            street.image.draw(in:rect)
            c.translateBy(x:rect.minX,y:0)
            if street.path.count > 1 {
                c.setLineJoin(.round)
                c.setLineCap(.round)
                for (color,weight) in [(UIColor.black,CGFloat(12)),(tint,CGFloat(7))] {
                    c.setStrokeColor(color.cgColor)
                    c.setLineWidth(weight)
                    c.addLines(between:street.path)
                    c.strokePath()
                }
            }
            for (color,r) in [(UIColor.white,CGFloat(13)),(UIColor.systemBlue,CGFloat(9))] {
                c.setFillColor(color.cgColor)
                c.fillEllipse(in:CGRect(x:street.point.x-r,y:street.point.y-r,width:2*r,height:2*r))
            }
            c.restoreGState()
            label(demo ? "模拟导航" : "SHARK  Ⅱ",22,19,21,tint)
            label(Date().formatted(date:.omitted,time:.shortened),245,20,19,muted,center:true)
            label(speed.map { String(format:"%.0f",$0) } ?? "–",20,44,72)
            label("km/h",166,89,19,muted)
            let text = guidance?.instruction ?? "自由骑行 · 北向上"
            let attrs: [NSAttributedString.Key:Any] = [
                .font:UIFont.boldSystemFont(ofSize:24),
                .foregroundColor:guidance?.offRoute == true ? UIColor.orange : UIColor.white
            ]
            (text as NSString).draw(with:CGRect(x:21,y:137,width:292,height:93),
                options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:attrs,context:nil)
            label(guidance?.detail ?? "正在记录 GPS 轨迹",21,237,18,tint)
            label(String(format:"%.2f km    %02d:%02d",distance/1000,seconds/60,seconds%60),21,278,21)
            label("电量 " + (battery.map { "\($0)%" } ?? "–"),21,319,17,muted)
            if let weather { label("目的地 " + String(weather.prefix(9)),128,319,16,muted) }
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
        label(guidance == nil ? "骑行轨迹" : "高德 · 路线示意", 425, 40, 22, tint)
        label(Date().formatted(date: .omitted, time: .shortened), 850, 40, 22, center: true)
        if let guide = guidance {
            let attrs: [NSAttributedString.Key:Any] = [
                .font:UIFont.boldSystemFont(ofSize:23),
                .foregroundColor:guide.offRoute ? UIColor.orange : UIColor.white
            ]
            let w = guide.line.isEmpty ? 480 : 315
            (guide.instruction as NSString).draw(
                with:CGRect(x:425,y:83,width:w,height:96),
                options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine], attributes:attrs,context:nil)
            label(guide.detail,425,194,19,tint)
            if !guide.line.isEmpty {
                c.saveGState()
                let rect = CGRect(x:753,y:80,width:166,height:151)
                c.clip(to:rect)
                c.setFillColor(UIColor.black.cgColor)
                c.fill(rect)
                c.setStrokeColor(tint.cgColor)
                c.setLineWidth(5)
                c.beginPath()
                for (i,q) in guide.line.enumerated() {
                    let point = CGPoint(x:836+q.x*0.48,y:156+q.y*0.48)
                    if i == 0 { c.move(to:point) } else { c.addLine(to:point) }
                }
                c.strokePath()
                UIColor.white.setFill()
                c.fillEllipse(in:CGRect(x:829,y:149,width:14,height:14))
                label("北 ↑",760,85,14)
                c.restoreGState()
            }
        } else if trace.count < 2 {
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
