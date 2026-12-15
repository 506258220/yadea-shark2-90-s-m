// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit

enum SharkDial: String, CaseIterable, Identifiable {
    case apex, heritage, polar, dusk, matrix, summit, sport
    var id: String { rawValue }
    var title: String {
        switch self {
        case .apex: return "赛道脉冲"
        case .heritage: return "翡翠双针"
        case .polar: return "极地白"
        case .dusk: return "霓虹公路"
        case .matrix: return "琥珀数码"
        case .summit: return "远山时计"
        case .sport: return "经典运动"
        }
    }

    func example(theme:Int = 0) -> Cluster {
        var data = Cluster()
        data.theme = theme
        data.design = self
        data.speed = 42
        data.peak = 58
        data.demo = true
        data.seconds = 1964
        data.distance = 21600
        data.battery = 81
        return data
    }
}

extension SportsFace {
    private var speedText: String { cluster.speed.map { String(format:"%.0f",$0) } ?? "--" }
    private var charge: String { cluster.battery.map { "\($0)%" } ?? "--" }
    private var vmax: String { String(format:"%.0f",cluster.peak) }
    private var signal: String { cluster.demo ? "模拟车速" : cluster.speed == nil ? "等待定位" : "GPS 定位" }
    private var progress: CGFloat { min(1,max(0,CGFloat(cluster.speed ?? 0)/80)) }
    private var energy: CGFloat { min(1,max(0,CGFloat(cluster.battery ?? 0)/100)) }
    private var snow: UIColor { UIColor(rgb:0xf6fbff) }
    private var coral: UIColor { UIColor(rgb:0xff653c) }
    private var accent: UIColor { cluster.tint }

    func renderDial() {
        c.saveGState()
        defer { c.restoreGState() }
        c.clip(to:CGRect(x:0,y:0,width:960,height:368))
        switch cluster.design {
        case .apex: apexDial()
        case .heritage: heritageDial()
        case .polar: polarDial()
        case .dusk: duskDial()
        case .matrix: matrixDial()
        case .summit: summitDial()
        case .sport: dashboard()
        }
    }

    private func point(_ x:CGFloat, _ y:CGFloat) -> CGPoint { CGPoint(x:x,y:y) }

    private func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:UIColor,_ r:CGFloat = 0) {
        let rect = CGRect(x:x,y:y,width:w,height:h)
        c.setFillColor(color.cgColor)
        if r > 0 { c.addPath(UIBezierPath(roundedRect:rect,cornerRadius:r).cgPath); c.fillPath() }
        else { c.fill(rect) }
    }

    private func disc(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:UIColor) {
        c.setFillColor(color.cgColor)
        c.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
    }

    private func ring(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ start:CGFloat,_ end:CGFloat,_ width:CGFloat,_ color:UIColor) {
        guard end > start else { return }
        c.beginPath()
        c.addArc(center:point(x,y),radius:r,startAngle:start,endAngle:end,clockwise:false)
        c.setLineWidth(width)
        c.setStrokeColor(color.cgColor)
        c.strokePath()
    }

    private func radial(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ a:CGFloat) -> CGPoint {
        point(x+r*cos(a),y+r*sin(a))
    }

    private func glow(_ x:CGFloat,_ y:CGFloat,_ radius:CGFloat,_ color:UIColor) {
        fade(color,color.withAlphaComponent(0),point(x,y),point(x,y),radius:radius)
    }

    private func batteryIcon(_ x:CGFloat,_ y:CGFloat,_ color:UIColor,_ background:UIColor) {
        box(x,y,42,21,color,5)
        box(x+3,y+3,36,15,background,3)
        box(x+44,y+6,3,9,color,1)
        if energy > 0 { box(x+5,y+5,max(2,energy*32),11,color,1) }
        if cluster.battery == nil { box(x+16,y+9,10,3,color) }
    }

    // A continuous speed scale rendered as eighty individual shift lights.
    private func apexDial() {
        let deep = UIColor(rgb:0x050911), muted = UIColor(rgb:0xa2b5cc)
        let red = cluster.theme == 1 ? Cluster.colors[0] : coral
        box(0,0,960,368,deep)
        glow(480,76,410,accent.withAlphaComponent(0.17))
        for i in 0..<21 {
            let x = CGFloat(i)*8
            stroke([point(x-40,351),point(x+80,260)],snow.withAlphaComponent(0.05),2)
            stroke([point(1000-x,351),point(880-x,260)],snow.withAlphaComponent(0.05),2)
        }
        for i in 0...80 {
            let x = 40+CGFloat(i)*11
            let f = CGFloat(i)/80
            let baseline = 87+42*pow(2*f-1,4)
            let major = i%10 == 0
            let hue = i >= 68 ? red : accent
            let active = i > 0 && progress >= f
            if i < 80 {
                let h:CGFloat = 25+f*13
                let lit = progress > f
                let led = lit ? hue : (i >= 68 ? red.withAlphaComponent(0.28) : UIColor(rgb:0x2a394e))
                polygon([point(x-4,baseline),point(x+4,baseline),point(x+11,baseline-h),point(x+3,baseline-h)],led)
            }
            if major {
                type(String(i),x+4,baseline-58,20,i >= 70 ? red : snow,.heavy,.middle,slant:true)
            }
            stroke([point(x,baseline+5),point(x-2,baseline+(major ? 17 : 10))],active ? hue : muted,major ? 3 : 1)
        }
        let sx = 40+progress*880
        let sy = 87+42*pow(2*progress-1,4)
        if cluster.speed != nil {
            glow(sx,sy-12,44,accent.withAlphaComponent(0.36))
            polygon([point(sx,sy+3),point(sx-9,sy+21),point(sx+9,sy+21)],snow)
        }
        type(speedText,473,204,192,cluster.speed == nil ? muted : snow,.black,.middle,slant:true,limit:323,tracking:-9)
        type("km/h",480,303,26,accent,.heavy,.middle,slant:true)
        for side:CGFloat in [-1,1] {
            let x:CGFloat = side < 0 ? 48 : 729
            let edge = 480+side*193
            stroke([point(edge-side*24,128),point(edge,249),point(edge+side*44,303),point(480+side*420,303)],accent.withAlphaComponent(0.42),2)
            type(side < 0 ? "本次里程" : "蓝牙电量",x,172,21,muted,.medium)
            type(side < 0 ? km : charge,x,222,47,snow,.heavy,slant:true,limit:155)
            if side < 0 {
                type("km",x,269,20,accent,.bold,slant:true)
            } else {
                for i in 0..<16 {
                    let fill = CGFloat(i)/16 < energy
                    box(x+CGFloat(i)*11,260,8,13,fill ? (energy <= 0.20 ? red : accent) : UIColor(rgb:0x324155))
                }
            }
        }
        type(time,47,336,24,snow,.bold)
        type(signal,480,342,20,red,.bold,.middle)
        type("峰值  " + vmax,718,336,21,muted,.bold,.right)
        type(clock,914,336,25,snow,.heavy,.right)
    }

    // Enamel twin dials. The needles encode speed and charge independently.
    private func heritageDial() {
        let base = UIColor(rgb:0x031612), cream = UIColor(rgb:0xfff3d7)
        let brass = cluster.theme == 0 ? UIColor(rgb:0xf1c484) : accent
        let muted = UIColor(rgb:0x93b2a8)
        box(0,0,960,368,base)
        glow(480,0,510,UIColor(rgb:0x174439))
        for i in 0..<23 {
            let y = CGFloat(i)*16
            stroke([point(0,y),point(960,y)],cream.withAlphaComponent(0.022),1)
        }
        func gauge(_ x:CGFloat, _ value:CGFloat, _ speed:Bool) {
            let y:CGFloat = 184
            let start = CGFloat.pi*0.755, sweep = CGFloat.pi*1.49
            disc(x,y,171,UIColor(rgb:0x010908))
            ring(x,y,167,0,2 * .pi,2,muted)
            ring(x,y,161,0,2 * .pi,5,brass.withAlphaComponent(0.6))
            ring(x,y,158,0,2 * .pi,1.5,cream)
            glow(x,y,157,UIColor(rgb:0x165448))
            let count = speed ? 80 : 50
            let interval = 10
            for i in 0...count {
                let f = CGFloat(i)/CGFloat(count)
                let a = start+f*sweep
                let major = i%interval == 0
                let color = (speed ? f >= 0.875 : f <= 0.2) ? coral : cream
                stroke([radial(x,y,149,a),radial(x,y,major ? 128 : i%5 == 0 ? 134 : 140,a)],color,major ? 3 : 1.3)
                if major {
                    let p = radial(x,y,109,a)
                    type(String(i*(speed ? 1 : 2)),p.x,p.y,20,color,.bold,.middle)
                }
            }
            ring(x,y,82,0,.pi*2,1,muted.withAlphaComponent(0.30))
            if (speed ? cluster.speed != nil : cluster.battery != nil) {
                let a = start+sweep*value
                stroke([radial(x,y,-29,a),radial(x,y,132,a)],base,8)
                stroke([radial(x,y,-29,a),radial(x,y,134,a)],coral,4)
            }
            disc(x,y,15,brass)
            disc(x,y,10,base)
            disc(x,y,6,cream)
            box(x-61,y+65,122,46,base,9)
            type(speed ? speedText : charge,x,y+88,39,cream,.bold,.middle,limit:114)
            type(speed ? "车速  km/h" : "蓝牙电量",x,y+132,18,brass,.semibold,.middle)
        }
        gauge(187,progress,true)
        gauge(773,energy,false)
        type("SHARK   II",480,34,17,brass,.bold,.middle,tracking:3)
        type(clock,480,78,41,cream,.medium,.middle)
        for y:CGFloat in [114,211,298] {
            box(393,y,174,1,brass.withAlphaComponent(0.42))
            polygon([point(474,y),point(480,y-4),point(486,y),point(480,y+4)],brass)
        }
        type("本次里程 · km",480,143,18,muted,.medium,.middle)
        type(km,480,177,36,cream,.bold,.middle,limit:188)
        type("骑行时长",480,239,18,muted,.medium,.middle)
        type(time,480,269,29,cream,.medium,.middle)
        type(signal,480,330,20,brass,.bold,.middle)
    }

    private func polarDial() {
        let paper = UIColor(rgb:0xeff3f3), navy = UIColor(rgb:0x091a2b)
        let mute = UIColor(rgb:0x526679)
        let color = [0x0069d6,0xdb490c,0x007957][cluster.theme]
        let electric = UIColor(rgb:color)
        box(0,0,960,368,paper)
        polygon([point(0,0),point(590,0),point(490,368),point(0,368)],.white)
        for i in 0..<12 {
            let x = 584-CGFloat(i)*7
            stroke([point(x,0),point(x-100,368)],electric.withAlphaComponent(0.03+CGFloat(12-i)*0.009),2)
        }
        type("SHARK",42,41,25,navy,.black,slant:true,tracking:1.7)
        type("II",159,41,25,electric,.black,slant:true)
        disc(374,41,5,electric)
        type(signal,392,41,20,mute,.semibold)
        type(speedText,218,177,221,navy,.heavy,.middle,limit:350,tracking:-11)
        type("km/h",409,243,27,mute,.bold)
        for i in 0...40 {
            let x = CGFloat(i)*10.8+44
            let h:CGFloat = i%10 == 0 ? 19 : 10
            box(x,287,4,h,CGFloat(i)/40 <= progress ? electric : UIColor(rgb:0xb6c3cd),1)
            if i%10 == 0 { type(String(i*2),x,331,18,mute,.bold,.middle) }
        }
        disc(46+progress*432,281,7,electric)
        glyph("clock",624,46,mute)
        type(clock,652,46,27,navy,.bold)
        batteryIcon(774,36,electric,paper)
        type(charge,916,46,29,navy,.bold,.right)
        for i in 0..<3 {
            let y:CGFloat = 86+CGFloat(i)*90
            box(612,y,305,1,navy.withAlphaComponent(0.18))
            type(["里程","时长","峰值"][i],613,y+43,21,mute,.medium)
            let unit = ["km","","km/h"][i]
            type([km,time,vmax][i],unit.isEmpty ? 916 : 849,y+42,37,navy,.bold,.right,limit:unit.isEmpty ? 212 : 146)
            if !unit.isEmpty { type(unit,916,y+47,19,electric,.bold,.right) }
        }
    }

    private func duskDial() {
        let night = UIColor(rgb:0x0a091f), pink = UIColor(rgb:0xff6099)
        let mint = cluster.theme == 0 ? UIColor(rgb:0x6affef) : accent
        fade(night,UIColor(rgb:0x422956),point(480,0),point(480,235))
        glow(480,203,344,UIColor(rgb:0x942b72))
        let horizon:CGFloat = 226
        c.saveGState()
        c.addEllipse(in:CGRect(x:338,y:38,width:284,height:284))
        c.clip()
        fade(UIColor(rgb:0xff9862),UIColor(rgb:0xda2b85),point(480,38),point(480,225))
        for i in 0..<10 {
            box(334,123+CGFloat(i)*12,294,1+CGFloat(i)*0.55,night.withAlphaComponent(0.68))
        }
        c.restoreGState()
        for side:CGFloat in [-1,1] {
            for layer in 0..<3 {
                var path = [point(480+side*485,horizon+1)]
                for i in 0...64 {
                    let f = CGFloat(i)/64
                    let a = CGFloat(layer)*2
                    let ridge = 0.7 + 0.21*sin(f*11+a)+0.11*sin(f*29+a)+0.04*sin(f*89)
                    let y = horizon - ridge * f * CGFloat(101-layer*29)
                    path.append(point(480+side*486*f,y))
                }
                polygon(path,[UIColor(rgb:0x45295a),UIColor(rgb:0x291e47),night][layer])
            }
        }
        c.saveGState()
        c.clip(to:CGRect(x:0,y:horizon,width:960,height:368-horizon))
        fade(UIColor(rgb:0x291742),night,point(480,horizon),point(480,368))
        c.restoreGState()
        for i in -12...12 {
            let x = CGFloat(i)
            stroke([point(480+x*13,horizon),point(480+x*132,368)],pink.withAlphaComponent(0.33),1.4)
        }
        for i in 1...8 {
            let y = horizon+CGFloat(i*i)*2.2
            box(0,y,960,1.4,pink.withAlphaComponent(0.27))
        }
        polygon([point(448,horizon),point(512,horizon),point(803,368),point(157,368)],night)
        for side:CGFloat in [-1,1] {
            stroke([point(480+side*32,horizon),point(480+side*323,368)],mint,3)
            for i in 0...4 {
                let t = CGFloat(i*i)*6+4
                let length = t*0.35
                let from = point(480+side*(1.35*t+25),horizon+t)
                let to = point(480+side*(1.35*(t+length)+25),horizon+t+length)
                stroke([from,to],snow,1+t/21)
            }
        }
        glow(480,165,177,night.withAlphaComponent(0.93))
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:5),blur:8,color:night.cgColor)
        type(speedText,475,147,161,snow,.black,.middle,slant:true,limit:274,tracking:-7)
        c.restoreGState()
        type("km/h",480,245,24,mint,.heavy,.middle,slant:true)
        type(signal,480,333,21,mint,.bold,.middle)
        type("SHARK   /   II",37,39,20,pink,.black,slant:true,tracking:2)
        type(clock,926,39,28,snow,.bold,.right)
        type("行程  km",37,94,20,mint,.semibold)
        type(km,37,140,50,snow,.bold,slant:true,limit:193)
        type("蓝牙电量",925,94,20,mint,.semibold,.right)
        type(charge,920,140,50,snow,.bold,.right,slant:true)
        box(20,277,184,64,night.withAlphaComponent(0.88),12)
        box(756,277,184,64,night.withAlphaComponent(0.88),12)
        type(time,112,310,29,snow,.bold,.middle)
        type("峰值 " + vmax,848,310,26,snow,.bold,.middle,limit:167)
    }

    // A seven-segment bank with bevel-cut ends, drawn at output resolution.
    private func segmentDigit(_ value:Character, x:CGFloat, y:CGFloat, color:UIColor) {
        let masks: [Character:Int] = ["0":63,"1":6,"2":91,"3":79,"4":102,"5":109,"6":125,"7":7,"8":127,"9":111,"-":64]
        let mask = masks[value] ?? 0
        c.saveGState()
        c.translateBy(x:x,y:y)
        c.concatenate(CGAffineTransform(a:1,b:0,c:-0.092,d:1,tx:16,ty:0))
        func bar(_ index:Int, _ x:CGFloat,_ y:CGFloat,_ length:CGFloat, vertical:Bool = false) {
            c.saveGState()
            c.translateBy(x:x,y:y)
            if vertical { c.rotate(by:.pi/2) }
            let active = (mask & (1 << index)) != 0
            if active { c.setShadow(offset:.zero,blur:9,color:color.withAlphaComponent(0.36).cgColor) }
            polygon([point(0,0),point(12,-11),point(length-12,-11),point(length,0),
                     point(length-12,11),point(12,11)],active ? color : color.withAlphaComponent(0.075))
            c.restoreGState()
        }
        bar(0,4,0,91)
        bar(1,99,4,81,vertical:true)
        bar(2,99,93,81,vertical:true)
        bar(3,4,178,91)
        bar(4,0,93,81,vertical:true)
        bar(5,0,4,81,vertical:true)
        bar(6,4,89,91)
        c.restoreGState()
    }

    private func matrixDial() {
        let amber = cluster.theme == 0 ? UIColor(rgb:0xffbe48) : accent
        let off = amber.withAlphaComponent(0.22)
        let charcoal = UIColor(rgb:0x0f1011)
        box(0,0,960,368,charcoal)
        glow(401,167,400,amber.withAlphaComponent(0.075))
        for i in 0..<92 { box(0,CGFloat(i)*4,960,1,.black.withAlphaComponent(0.18)) }
        box(28,21,904,2,amber)
        box(28,298,904,2,amber)
        box(571,41,2,239,off)
        let digits = Array(speedText)
        for (i,digit) in digits.enumerated() {
            segmentDigit(digit,x:310-CGFloat(digits.count-1-i)*133+(digits.count == 3 ? 58 : 0),y:73,color:amber)
        }
        type("km/h",551,243,21,amber,.heavy,.right,slant:true)
        for i in 0..<32 {
            box(43,270-CGFloat(i)*7.3,42,5,CGFloat(i)/32 < progress ? amber : off)
        }
        type("电量",609,65,21,amber,.bold)
        type(charge,915,65,34,amber,.heavy,.right)
        for i in 0..<25 {
            box(609+CGFloat(i)*12.4,99,9,23,CGFloat(i)/25 < energy ? amber : off)
        }
        type("里程",609,171,21,amber)
        type(km+" km",917,171,33,amber,.bold,.right,limit:219)
        box(609,205,308,1,off)
        type("时长",609,247,21,amber)
        type(time,917,247,32,amber,.bold,.right,limit:220)
        box(28,313,147,37,amber,3)
        type("SHARK  II",101,332,20,charcoal,.black,.middle,slant:true,tracking:1.8)
        type(signal,223,332,21,amber)
        type("峰值  " + vmax + " km/h",552,332,22,amber,.semibold,.middle)
        type(clock,923,332,29,amber,.bold,.right)
    }

    private func summitDial() {
        let emerald = UIColor(rgb:0x052729)
        let light = UIColor(rgb:0xfff6e2)
        let sun = cluster.theme == 0 ? UIColor(rgb:0xffcd85) : accent
        fade(UIColor(rgb:0x174456),UIColor(rgb:0xf6bb85),point(0,0),point(0,251))
        glow(597,137,215,sun.withAlphaComponent(0.77))
        disc(597,137,52,light)
        for j in 0..<4 {
            let hue = [0x638487,0x365963,0x183e45,0x082b31][j]
            var path = [point(0,368)]
            for i in 0...192 {
                let x = CGFloat(i)*5
                let k = CGFloat(j)
                let a = x/84+k*0.7
                let silhouette = 17*sin(a)+21*cos(a*1.49)+7*cos(a*4)
                let fine = 2*sin(x*0.58)+4*cos(x*0.153)
                let y = 169+k*29+silhouette+fine
                path.append(point(x,y))
            }
            path.append(point(960,368))
            polygon(path,UIColor(rgb:hue))
        }
        fade(emerald,emerald.withAlphaComponent(0),point(0,0),point(577,0))
        fade(emerald.withAlphaComponent(0),emerald,point(0,232),point(0,292))
        type("SHARK   II",37,39,21,sun,.bold,tracking:3)
        type(signal,263,39,19,light,.semibold)
        type(speedText,151,158,176,light,.bold,.middle,limit:246,tracking:-7)
        type("km/h",293,207,26,sun,.bold)
        let x:CGFloat = 816, y:CGFloat = 140
        disc(x,y,111,emerald.withAlphaComponent(0.93))
        ring(x,y,108,0,.pi*2,1.5,sun)
        for i in 0..<60 {
            let a = CGFloat(i)*CGFloat.pi/30 - .pi/2
            stroke([radial(x,y,99,a),radial(x,y,i%5 == 0 ? 88 : 95,a)],light,i%5 == 0 ? 3 : 1)
        }
        let now = Calendar.current.dateComponents([.hour,.minute],from:Date())
        let minute = CGFloat(now.minute ?? 0)
        let hour = CGFloat((now.hour ?? 0)%12)+minute/60
        let h = hour * .pi/6 - .pi/2
        let m = minute * .pi/30 - .pi/2
        c.saveGState()
        c.setLineCap(.round)
        stroke([point(x,y),radial(x,y,47,h)],light,8)
        stroke([radial(x,y,-14,m),radial(x,y,76,m)],sun,4)
        c.restoreGState()
        disc(x,y,7,sun)
        disc(x,y,3,emerald)
        box(34,277,892,1,light.withAlphaComponent(0.42))
        let names = ["里程","时长","电量","时间"]
        let data = [km+" km",time,charge,clock]
        for i in 0..<4 {
            let start:CGFloat = 36+CGFloat(i)*226
            type(names[i],start,320,19,sun,.medium)
            type(data[i],start+196,320,28,light,.semibold,.right,limit:143)
            if i != 3 { box(start+211,306,1,27,light.withAlphaComponent(0.35)) }
        }
    }
}
