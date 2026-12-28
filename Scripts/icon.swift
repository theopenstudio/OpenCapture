import AppKit
import CoreGraphics
import Foundation

// The app icon: one shape that speaks and points, a round body with a point at its top left.
// `Mark` in Sources/Studio/Look.swift draws the same shape inside the app.
let dest = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
func color(_ hex:Int) -> CGColor {
    CGColor(srgbRed:CGFloat(hex>>16&255)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
}
func draw(_ cg:CGContext) {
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
    let shape = CGMutablePath()
    shape.move(to:CGPoint(x:282,y:282)); shape.addLine(to:CGPoint(x:512,y:282))
    shape.addRelativeArc(center:CGPoint(x:512,y:512),radius:230,startAngle:-.pi/2,delta:.pi*1.5)
    shape.closeSubpath()
    cg.setFillColor(color(0xBFF0C7)); cg.addPath(shape); cg.fillPath()
}
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.translateBy(x:0,y:CGFloat(n)); cg.scaleBy(x:CGFloat(n)/1024,y:-CGFloat(n)/1024)
        draw(cg)
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:dest.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}
