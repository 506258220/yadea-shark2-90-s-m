// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit

/// All geometry is in the 960 × 368 design space shared by preview and JPEG output.
struct SportsFace {
    let cluster: Cluster
    let c: CGContext
    private var ice: UIColor { cluster.tint }
    private var hot: UIColor { cluster.theme == 1 ? Cluster.colors[0] : UIColor(rgb:0xff772f) }
    private var blue: UIColor { [UIColor(rgb:0x167bff), UIColor(rgb:0xd64917), UIColor(rgb:0x00a19a)][cluster.theme] }
    private let sub = UIColor(rgb:0xabc1d4)
    private let rule = UIColor(rgb:0x26405a)
    private let ink = UIColor(rgb:0x030810)
    private let white = UIColor(rgb:0xf6fbff)
    private var km: String { String(format:"%.2f",cluster.distance/1000) }
    private var time: String {
        let t = cluster.seconds
        return t < 3600 ? String(format:"%02d:%02d",t/60,t%60) : String(format:"%d:%02d:%02d",t/3600,t/60%60,t%60)
    }
    private var clock: String {
        let parts = Calendar.current.dateComponents([.hour,.minute], from:Date())
        return String(format:"%02d:%02d",parts.hour ?? 0,parts.minute ?? 0)
    }

    private enum Align { case left, middle, right }

    /// Use an optical centre for numbers, with a fixed maximum width for long trips.
    private func type(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                      _ color: UIColor, _ weight: UIFont.Weight = .bold, _ align: Align = .left,
                      slant: Bool = false, limit: CGFloat = 940, tracking: CGFloat = 0) {
        let font = UIFont.monospacedDigitSystemFont(ofSize:size,weight:weight)
        let attrs: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color,.kern:tracking]
        let str = s as NSString
        let bounds = str.size(withAttributes:attrs)
        let k = min(1,limit/max(bounds.width,1))
        let dx: CGFloat = align == .left ? 0 : align == .middle ? -bounds.width/2 : -bounds.width
        let dy = s.utf8.allSatisfy { $0 < 128 } ? font.capHeight/2-font.ascender : -bounds.height/2
        c.saveGState()
        c.translateBy(x:x,y:y)
        c.scaleBy(x:k,y:1)
        if slant { c.concatenate(CGAffineTransform(a:1,b:0,c:-0.145,d:1,tx:0,ty:0)) }
        str.draw(at:CGPoint(x:dx,y:dy),withAttributes:attrs)
        c.restoreGState()
    }

    private func stroke(_ points: [CGPoint], _ color: UIColor, _ width: CGFloat = 1) {
        guard points.count > 1 else { return }
        c.setLineWidth(width)
        c.setStrokeColor(color.cgColor)
        c.beginPath()
        c.addLines(between:points)
        c.strokePath()
    }

    private func polygon(_ points: [CGPoint], _ color: UIColor) {
        c.beginPath()
        c.addLines(between:points)
        c.closePath()
        c.setFillColor(color.cgColor)
        c.fillPath()
    }

    private func fade(_ first: UIColor, _ last: UIColor, _ a: CGPoint, _ b: CGPoint, radius: CGFloat? = nil) {
        guard let g = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
                                 colors:[first.cgColor,last.cgColor] as CFArray,locations:nil) else { return }
        if let radius {
            c.drawRadialGradient(g,startCenter:a,startRadius:0,endCenter:b,endRadius:radius,options:[])
        } else {
            c.drawLinearGradient(g,start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        }
    }

    private func glyph(_ name: String, _ x: CGFloat, _ y: CGFloat, _ color: UIColor, size: CGFloat = 22) {
        let config = UIImage.SymbolConfiguration(pointSize:size,weight:.semibold)
        guard let icon = UIImage(systemName:name,withConfiguration:config)?.withTintColor(color,renderingMode:.alwaysOriginal) else { return }
        let k = size / max(icon.size.width,icon.size.height)
        let w = icon.size.width*k, h = icon.size.height*k
        icon.draw(in:CGRect(x:x-w/2,y:y-h/2,width:w,height:h))
    }

    private func dial(x: CGFloat, y: CGFloat, radius r: CGFloat, compact: Bool) {
        let center = CGPoint(x:x,y:y)
        func point(_ value: CGFloat, _ radius: CGFloat) -> CGPoint {
            let a = (value-40) * (compact ? 2.7 : 2.85) * .pi / 180
            return CGPoint(x:x+sin(a)*radius,y:y-cos(a)*radius)
        }
        func band(_ from: CGFloat, _ to: CGFloat, _ radius: CGFloat, _ width: CGFloat, _ color: UIColor) {
            guard to > from else { return }
            let count = max(2,Int(ceil(to-from))*3)
            let p = (0...count).map { point(from+(to-from)*CGFloat($0)/CGFloat(count),radius) }
            stroke(p,color,width)
        }
        fade(blue.withAlphaComponent(0.24),blue.withAlphaComponent(0),center,center,radius:r*1.19)
        let v = CGFloat(max(0,min(80,cluster.speed ?? 0)))
        band(0,80,r,1.5,rule)
        band(0,80,r-6,compact ? 5 : 7,rule.withAlphaComponent(0.62))
        band(0,80,r-36,1,rule)
        band(68,80,r,3,hot)
        if v > 0 {
            c.saveGState()
            c.setShadow(offset:.zero,blur:12,color:ice.withAlphaComponent(0.72).cgColor)
            band(0,v,r-6,compact ? 5 : 7,ice)
            c.restoreGState()
        }
        for i in 0...80 {
            let f = CGFloat(i)
            let major = i%10 == 0, mid = i%5 == 0
            let active = f <= v && cluster.speed != nil
            let length: CGFloat = major ? 21 : mid ? 14 : 7
            let tick = i >= 69 ? hot : active ? ice : major ? white : UIColor(rgb:0x597089)
            stroke([point(f,r-13),point(f,r-13-length*(compact ? 0.68 : 1))],tick,major ? 3.5 : mid ? 2.5 : 1.5)
            if major && (!compact || i%20 == 0) {
                let p = point(f,r-(compact ? 41 : 54))
                type(String(i),p.x,p.y,compact ? 15 : 20,i >= 70 ? hot : active ? white : sub,.bold,.middle)
            }
        }
        if cluster.speed != nil {
            c.saveGState()
            c.setShadow(offset:.zero,blur:8,color:hot.cgColor)
            polygon([point(v-0.95,r+6),point(v+0.95,r+6),point(v,r-(compact ? 27 : 38))],hot)
            c.restoreGState()
            stroke([point(v,r-1),point(v,r-17)],white,2)
        }

        let digits = cluster.speed.map { String(format:"%.0f",$0) } ?? "--"
        type(digits,x-2,y-(compact ? 5 : 8),compact ? 94 : 158,cluster.speed == nil ? sub : white,
             .black,.middle,slant:true,limit:compact ? 152 : 245,tracking:compact ? -4 : -7)
        let unitY = y+(compact ? 46 : 74)
        type("km/h",x,unitY,compact ? 18 : 24,sub,.bold,.middle,slant:true)
        let a: CGFloat = compact ? 39 : 55
        for sign: CGFloat in [-1,1] {
            stroke([CGPoint(x:x+sign*a,y:unitY),CGPoint(x:x+sign*(a+32),y:unitY)],rule,2)
        }
    }

    private func wing(right: Bool) {
        c.saveGState()
        if right { c.translateBy(x:960,y:0); c.scaleBy(x:-1,y:1) }
        let outer = [CGPoint(x:0,y:75),CGPoint(x:214,y:75),CGPoint(x:256,y:117),
                     CGPoint(x:235,y:286),CGPoint(x:192,y:329),CGPoint(x:0,y:329)]
        c.addLines(between:outer)
        c.closePath()
        c.clip()
        fade(UIColor(rgb:0x0c1c2e),ink,CGPoint(x:10,y:114),CGPoint(x:250,y:213))
        stroke(outer,rule,2)
        stroke([CGPoint(x:30,y:210),CGPoint(x:223,y:210)],rule)
        stroke([CGPoint(x:30,y:75),CGPoint(x:102,y:75)],ice,5)
        for i in 0..<10 {
            let x = CGFloat(i*9+129)
            stroke([CGPoint(x:x,y:76),CGPoint(x:x-6,y:86)],rule,3)
        }
        c.restoreGState()
    }

    func dashboard() {
        ink.setFill()
        c.fill(CGRect(x:0,y:0,width:960,height:368))
        cluster.wallpaper?.draw(in:CGRect(x:0,y:0,width:960,height:368),blendMode:.normal,alpha:0.34)
        wing(right:false)
        wing(right:true)
        dial(x:480,y:220,radius:203,compact:false)

        for n in 0...2 {
            let p = CGFloat(33+12*n)
            polygon([CGPoint(x:p,y:51),CGPoint(x:p+10,y:29),CGPoint(x:p+18,y:29),CGPoint(x:p+8,y:51)],n == 2 ? hot : ice)
        }
        type("SHARK",91,40,26,white,.black,slant:true,tracking:1)
        type("II",200,40,26,ice,.black,slant:true)
        type(clock,925,40,30,white,.bold,.right,slant:true)
        glyph("clock",808,40,sub)

        glyph("point.topleft.down.to.point.bottomright.curvepath",44,110,ice)
        type("本次里程",66,110,19,sub)
        type(km,31,164,47,white,.heavy,slant:true,limit:143,tracking:-1)
        type("km",191,172,21,ice,.bold,slant:true)
        glyph("stopwatch",44,241,ice)
        type("骑行时长",66,241,19,sub)
        type(time,31,290,41,white,.bold,slant:true,limit:176)

        glyph("bolt.fill",752,110,ice)
        type(cluster.demo ? "模拟电量" : "车辆电量",772,110,19,sub)
        type(cluster.battery.map(String.init) ?? "--",741,153,44,white,.heavy,slant:true)
        if cluster.battery != nil { type("%",841,160,21,ice) }
        for i in 0..<16 {
            let x = CGFloat(739+i*12)
            let lit = CGFloat(i) < CGFloat(cluster.battery ?? 0)*0.16
            let accent = (cluster.battery ?? 0) <= 20 ? hot : ice
            polygon([CGPoint(x:x,y:195),CGPoint(x:x+4,y:183),CGPoint(x:x+13,y:183),CGPoint(x:x+9,y:195)],
                    lit ? accent : rule)
        }
        glyph("speedometer",752,241,ice)
        let range = cluster.range
        type(range == nil ? "最高车速" : cluster.estimated ? "历史估算" : "剩余里程",772,241,19,sub)
        type(String(format:"%.0f",range ?? cluster.peak),752,290,42,white,.heavy,slant:true,limit:90)
        type(range == nil ? "km/h" : "km",854,296,19,ice,.bold,slant:true)
        if !cluster.song.isEmpty { type(cluster.song,28,341,17,sub,.semibold,limit:230) }
        let source = cluster.vehicleSpeed ? "车辆车速" : cluster.speed == nil ? "等待定位" : "GPS 定位"
        let status = cluster.demo ? "模拟车速" : (cluster.warning ?? source)
        let color = cluster.demo || cluster.warning != nil || cluster.speed == nil ? hot : ice
        type(status,480,338,18,color,.semibold,.middle)
        for sign: CGFloat in [-1,1] {
            let a = CGPoint(x:480+sign*73,y:338)
            let b = CGPoint(x:480+sign*157,y:338)
            let d = CGPoint(x:480+sign*183,y:312)
            stroke([a,b,d],rule,2)
            stroke([a,CGPoint(x:a.x+sign*23,y:338)],color,2)
        }
    }

    func navigation() {
        ink.setFill()
        c.fill(CGRect(x:0,y:0,width:960,height:368))
        dial(x:165,y:141,radius:127,compact:true)
        let guide = cluster.guidance
        let alert = guide?.offRoute == true
        let value = guide?.meters ?? 0
        let color = alert ? hot : ice
        let current = value >= 1000 ? String(format:"%.1f",Double(value)/1000) : String(value)
        stroke([CGPoint(x:18,y:214),CGPoint(x:312,y:214)],rule,1)
        if value > 0 {
            type(current,20,244,39,color,.heavy,slant:true,limit:88)
            type(value >= 1000 ? "km" : "m",115,249,20,color)
            if let action = guide?.action, !action.isEmpty {
                type(action,307,244,24,white,.heavy,.right,limit:147)
            }
        } else {
            type(guide?.instruction ?? (cluster.street == nil ? "骑行轨迹" : "自由骑行"),19,244,27,color,.heavy,limit:292)
        }
        let body = value > 0 ? guide?.instruction : guide?.detail
        let line = body ?? "\(km) km    \(time)"
        let attrs: [NSAttributedString.Key:Any] = [.font:UIFont.boldSystemFont(ofSize:21),.foregroundColor:white]
        (line as NSString).draw(with:CGRect(x:20,y:270,width:295,height:56),
            options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:attrs,context:nil)
        if cluster.demo {
            type("模拟导航",20,345,17,hot)
        } else if let warning = cluster.warning {
            type(warning,20,345,18,hot)
        } else if let weather = cluster.weather {
            type("目的地 " + weather,20,345,17,sub,.semibold,limit:145)
        } else {
            type(clock,20,345,19,sub)
        }
        let remaining = guide?.detail.components(separatedBy:"·").last?.trimmingCharacters(in:.whitespaces)
        let fallback = cluster.battery.map { "电量 \($0)%" } ?? "北向上"
        type(value > 0 ? remaining ?? "" : fallback,310,345,17,sub,.semibold,.right,limit:143)
        c.saveGState()
        c.translateBy(x:332,y:0)
        let rect = CGRect(origin:.zero,size:StreetMap.size)
        c.clip(to:rect)
        if let street = cluster.street {
            street.image.draw(in:rect)
            track(street.path,at:street.point)
        } else {
            schematic(guide)
        }
        c.restoreGState()
        stroke([CGPoint(x:331,y:0),CGPoint(x:331,y:368)],rule,2)
        stroke([CGPoint(x:331,y:216),CGPoint(x:331,y:260)],color,3)
    }

    private func track(_ path: [CGPoint], at p: CGPoint) {
        c.saveGState()
        c.setLineJoin(.round)
        c.setLineCap(.round)
        stroke(path,ink,14)
        stroke(path,ice,8)
        for (color,r) in [(ice.withAlphaComponent(0.22),CGFloat(28)),(white,CGFloat(15)),(blue,CGFloat(10))] {
            c.setFillColor(color.cgColor)
            c.fillEllipse(in:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
        }
        c.restoreGState()
    }

    private func schematic(_ guide: Guidance?) {
        let center = CGPoint(x:314,y:184)
        fade(UIColor(rgb:0x10273b),ink,center,center,radius:390)
        for i in stride(from:0,to:629,by:40) {
            let p = CGFloat(i)
            stroke([CGPoint(x:p,y:0),CGPoint(x:p,y:368)],rule.withAlphaComponent(0.45))
            stroke([CGPoint(x:0,y:p),CGPoint(x:628,y:p)],rule.withAlphaComponent(0.45))
        }
        if let guide {
            if guide.line.isEmpty {
                glyph(guide.arrived ? "flag.checkered" : "location.slash",314,145,guide.arrived ? ice : hot,size:54)
                type(guide.detail,314,223,24,white,.semibold,.middle)
            } else {
                track(guide.line.map { CGPoint(x:314+$0.x*0.8,y:184+$0.y*0.8) },at:center)
            }
            type("路线示意",25,27,18,sub)
        } else {
            let points = cluster.trace.filter { $0.x.isFinite }
            guard let first = points.first else { return }
            let bounds = points.reduce(CGRect(origin:first,size:.zero)) { $0.union(CGRect(origin:$1,size:.zero)) }
            let k = min(528/max(1,bounds.width),246/max(1,bounds.height))
            var path: [CGPoint] = []
            for p in cluster.trace {
                if !p.x.isFinite {
                    stroke(path,ice,6)
                    path.removeAll(keepingCapacity:true)
                    continue
                }
                path.append(CGPoint(x:314+(p.x-bounds.midX)*k,y:184+(p.y-bounds.midY)*k))
            }
            if let last = path.last { track(path,at:last) }
        }
        type("北 ↑",600,27,18,sub,.bold,.right)
    }

    func calibration() {
        for n in [1,8,16,32] {
            c.setStrokeColor((n == 1 ? hot : ice).cgColor)
            c.stroke(CGRect(x:n,y:n,width:960-2*n,height:368-2*n),width:2)
        }
        c.strokeEllipse(in:CGRect(x:356,y:60,width:248,height:248))
        type("\(cluster.width) × \(cluster.height)",480,162,32,white,.bold,.middle)
        type("1 / 8 / 16 / 32 px",480,206,21,ice,.bold,.middle)
    }
}

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(red:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,
                  blue:CGFloat(rgb&255)/255,alpha:1)
    }
}
