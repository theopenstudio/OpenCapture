import AppKit
import CoreGraphics
import Foundation

// The app icon: a pill that circles a point. `Mark` in Sources/Studio/Look.swift draws the
// same lines inside the app. At 32 pixels and less they are thicker, so they stay clear.
let dest = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
func color(_ hex:Int) -> CGColor {
    CGColor(srgbRed:CGFloat(hex>>16&255)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
}
func draw(_ cg:CGContext,small:Bool) {
    let tile = CGMutablePath()
    tile.move(to:CGPoint(x:322,y:100)); tile.addLine(to:CGPoint(x:702,y:100))
    tile.addCurve(to:CGPoint(x:924,y:322),control1:CGPoint(x:850.7,y:100),control2:CGPoint(x:924,y:173.3))
    tile.addLine(to:CGPoint(x:924,y:702))
    tile.addCurve(to:CGPoint(x:702,y:924),control1:CGPoint(x:924,y:850.7),control2:CGPoint(x:850.7,y:924))
    tile.addLine(to:CGPoint(x:322,y:924))
    tile.addCurve(to:CGPoint(x:100,y:702),control1:CGPoint(x:173.3,y:924),control2:CGPoint(x:100,y:850.7))
    tile.addLine(to:CGPoint(x:100,y:322))
    tile.addCurve(to:CGPoint(x:322,y:100),control1:CGPoint(x:100,y:173.3),control2:CGPoint(x:173.3,y:100))
    tile.closeSubpath()
    cg.setFillColor(color(0x131D1B)); cg.addPath(tile); cg.fillPath()
    let scale:CGFloat = small ? 1.12 : 1.08
    cg.translateBy(x:small ? 510 : 512,y:small ? 506 : 502); cg.scaleBy(x:scale,y:scale); cg.translateBy(x:-512,y:-512)
    let line = CGMutablePath()
    line.move(to:CGPoint(x:small ? 515 : 577,y:368)); line.addLine(to:CGPoint(x:418,y:368))
    line.addRelativeArc(center:CGPoint(x:418,y:512),radius:144,startAngle:-.pi/2,delta:-.pi)
    line.addLine(to:CGPoint(x:606,y:656))
    line.addRelativeArc(center:CGPoint(x:606,y:512),radius:144,startAngle:.pi/2,delta:-(small ? 64 : 78)*CGFloat.pi/180)
    cg.addPath(line); cg.setLineCap(.round); cg.setLineWidth(small ? 112 : 96)
    cg.setStrokeColor(color(0xBFF0C7)); cg.strokePath()
    let point = small ? CGPoint(x:716,y:394) : CGPoint(x:708,y:410), r:CGFloat = small ? 82 : 66
    cg.setFillColor(color(0x33D673)); cg.fillEllipse(in:CGRect(x:point.x-r,y:point.y-r,width:r*2,height:r*2))
}
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.translateBy(x:0,y:CGFloat(n)); cg.scaleBy(x:CGFloat(n)/1024,y:-CGFloat(n)/1024)
        draw(cg,small:n<=32)
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:dest.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}
