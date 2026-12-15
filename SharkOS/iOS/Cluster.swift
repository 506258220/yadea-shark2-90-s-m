// SPDX-License-Identifier: GPL-3.0-or-later
import UIKit

struct Cluster {
    var speed: Double?
    var range: Double?
    var estimated = false
    var vehicleSpeed = false
    var warning: String?
    var intensity = 1.0
    var ambient = 0
    var song = ""
    var wallpaper: UIImage?
    var peak = 0.0
    var distance = 0.0
    var seconds = 0
    var battery: Int?
    var guidance: Guidance?
    var street: StreetFrame?
    var weather: String?
    var trace: [CGPoint] = []
    var showTrace = false
    var theme = 0
    var grid = false
    var scale = 1.0
    var shift = 0.0
    var demo = false
    var width = 960
    var height = 368

    static let colors = [UIColor(red:0.29,green:0.84,blue:1,alpha:1),
                         UIColor(red:1,green:0.47,blue:0.17,alpha:1),
                         UIColor(red:0.23,green:0.96,blue:0.76,alpha:1)]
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
            let hour = Calendar.current.component(.hour,from:Date())
            let night = ambient == 2 || (ambient == 0 && !(7..<19).contains(hour))
            if !grid {
                let opacity = 1 - max(0.45,min(1,intensity)) * (night ? 0.73 : 1)
                c.setFillColor(UIColor.black.withAlphaComponent(CGFloat(opacity)).cgColor)
                c.fill(CGRect(x:0,y:0,width:960,height:368))
            }
        }
    }

    private func draw(_ c: CGContext) {
        let face = SportsFace(cluster: self, c: c)
        if grid { face.calibration() }
        else if street != nil || guidance != nil || (showTrace && trace.count > 1) {
            face.navigation()
        } else {
            face.dashboard()
        }
    }
}
