// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import MapKit
import UIKit

final class VoicePlayer: NSObject, AVSpeechSynthesizerDelegate {
    private let player = AVSpeechSynthesizer()
    private var active: AVSpeechUtterance?
    private let audio = AVAudioSession.sharedInstance()
    var problem: ((String) -> Void)?

    override init() {
        super.init()
        player.delegate = self
    }

    func say(_ text: String) {
        guard !text.isEmpty else { return }
        stop()
        guard let voice = AVSpeechSynthesisVoice(language:"zh-CN") else {
            problem?("未找到普通话语音，请检查系统语音设置")
            return
        }
        do {
            try audio.setCategory(.playback,mode:.voicePrompt,options:[.duckOthers,.interruptSpokenAudioAndMixWithOthers])
            try audio.setActive(true)
            let item = AVSpeechUtterance(string:text)
            item.voice = voice
            item.rate = 0.51
            active = item
            player.speak(item)
        } catch {
            problem?("无法开始语音播报，请检查系统音频输出")
        }
    }

    func stop() {
        guard active != nil else { return }
        active = nil
        player.stopSpeaking(at:.immediate)
        releaseAudio()
    }

    private func releaseAudio() {
        try? audio.setActive(false,options:.notifyOthersOnDeactivation)
    }

    private func completed(_ item: AVSpeechUtterance) {
        guard item === active else { return }
        active = nil
        releaseAudio()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        completed(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        completed(utterance)
    }
}

extension Geo {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude:lat,longitude:lon) }
}

struct StreetFrame {
    var image: UIImage
    var point: CGPoint
    var path: [CGPoint]
}

final class StreetMap {
    static let size = CGSize(width:628,height:368)
    private var task: MKMapSnapshotter?
    private var snapshot: MKMapSnapshotter.Snapshot?
    private var lastAttempt: TimeInterval = -.infinity
    private var epoch = UUID()
    var changed: (() -> Void)?
    private(set) var status = ""

    func cancel(clear: Bool = true) {
        epoch = UUID()
        task?.cancel()
        task = nil
        lastAttempt = -.infinity
        if clear { snapshot = nil }
        status = ""
    }

    func update(_ fix: Geo, span: Double) {
        guard UIApplication.shared.applicationState == .active else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if task != nil && now-lastAttempt > 20 { cancel(clear:false) }
        guard task == nil, now-lastAttempt > 5 else { return }
        if let snapshot {
            let p = snapshot.point(for:fix.coordinate)
            if CGRect(origin:.zero,size:Self.size).insetBy(dx:188,dy:110).contains(p) { return }
        }
        lastAttempt = now
        let options = MKMapSnapshotter.Options()
        options.size = Self.size
        options.scale = 1
        options.traitCollection = UITraitCollection(userInterfaceStyle:.dark)
        options.region = MKCoordinateRegion(center:fix.coordinate,latitudinalMeters:span*368/628,longitudinalMeters:span)
        let request = MKMapSnapshotter(options:options)
        task = request
        let id = epoch
        status = "正在加载街道底图…"
        request.start(with:.main) { [weak self] result,_ in
            guard let self, id == self.epoch else { return }
            self.task = nil
            if let result {
                self.snapshot = result
                self.status = "街道底图 · 北向上"
            } else {
                self.status = "底图暂时不可用，将保留路线或轨迹"
            }
            self.changed?()
        }
    }

    func frame(at fix: Geo, line: [CGPoint]) -> StreetFrame? {
        guard let snapshot else { return nil }
        let p = snapshot.point(for:fix.coordinate)
        guard CGRect(origin:.zero,size:Self.size).insetBy(dx:38,dy:44).contains(p) else { return nil }
        let scale = 111320 * max(0.01,cos(fix.lat * .pi/180))
        let path = line.map { q in
            snapshot.point(for:CLLocationCoordinate2D(latitude:fix.lat-q.y/111320,longitude:fix.lon+q.x/scale))
        }
        return StreetFrame(image:snapshot.image,point:p,path:path)
    }

    // Offline illustration. No map service, user location, network or vehicle output.
    static func example(_ line: [CGPoint],position origin: CGPoint) -> StreetFrame {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size:size,format:format).image { output in
            let c = output.cgContext
            UIColor(red:0.07,green:0.12,blue:0.17,alpha:1).setFill()
            c.fill(CGRect(origin:.zero,size:size))
            UIColor(red:0.08,green:0.25,blue:0.22,alpha:1).setFill()
            c.fill(CGRect(x:58,y:95,width:113,height:80))
            c.setStrokeColor(UIColor(red:0.06,green:0.30,blue:0.47,alpha:1).cgColor)
            c.setLineWidth(34)
            c.move(to:CGPoint(x:445,y:-5))
            c.addCurve(to:CGPoint(x:576,y:380),control1:CGPoint(x:423,y:186),control2:CGPoint(x:600,y:194))
            c.strokePath()
            c.setStrokeColor(UIColor(red:0.20,green:0.28,blue:0.35,alpha:1).cgColor)
            for i in -3...3 {
                let x = CGFloat(i*123+303)
                let y = CGFloat(i*91+92)
                c.setLineWidth(i == 0 ? 18 : 6)
                c.move(to:CGPoint(x:x,y:0)); c.addLine(to:CGPoint(x:x,y:368))
                c.move(to:CGPoint(x:0,y:y)); c.addLine(to:CGPoint(x:628,y:y))
                c.strokePath()
            }
            let attrs: [NSAttributedString.Key:Any] = [.foregroundColor:UIColor.lightGray,.font:UIFont.boldSystemFont(ofSize:18)]
            ("演示路" as NSString).draw(at:CGPoint(x:344,y:53),withAttributes:attrs)
            ("示例公园" as NSString).draw(at:CGPoint(x:77,y:124),withAttributes:attrs)
            ("模拟地图 · 仅供预览" as NSString).draw(at:CGPoint(x:20,y:323),withAttributes:attrs)
        }
        return StreetFrame(image:image,point:origin,path:line.map { CGPoint(x:origin.x+$0.x,y:origin.y+$0.y) })
    }
}
