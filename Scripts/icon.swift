import AppKit
import CoreGraphics
import Foundation

// The app icon: one shape that speaks and points. A point at its top left, and waves leaving
// it, cut through the shape so the tile shows. `Mark` in Sources/Studio/Look.swift draws the
// same shape inside the app. Smaller sizes have fewer, thicker waves, so they stay clear.
let dest = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
func color(_ hex:Int) -> CGColor {
    CGColor(srgbRed:CGFloat(hex>>16&255)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
}
func gradient(_ stops:[(Int,CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:stops.map { color($0.0) } as CFArray,locations:stops.map(\.1))!
}
let past:CGGradientDrawingOptions = [.drawsBeforeStartLocation,.drawsAfterEndLocation]
/// `pixels` is the size of the picture, which decides how many waves it has.
func draw(_ cg:CGContext,pixels:Int) {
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
    cg.saveGState(); cg.addPath(tile); cg.clip()
    cg.drawLinearGradient(gradient([(0x1C2B28,0),(0x0B1311,1)]),start:CGPoint(x:512,y:100),end:CGPoint(x:512,y:924),options:past)
    cg.restoreGState()

    // Where the shape sits, how large it is, and the radius and width of each wave.
    let origin:CGFloat, scale:CGFloat, waves:[(CGFloat,CGFloat)]
    if pixels <= 32 { (origin,scale,waves) = (236,1.1,[(250,64)]) }
    else if pixels < 128 { (origin,scale,waves) = (248,1.055,[(222,46),(396,38)]) }
    else { (origin,scale,waves) = (262,1,[(190,34),(330,28),(466,22)]) }
    cg.translateBy(x:origin,y:origin); cg.scaleBy(x:scale,y:scale)
    let shape = CGMutablePath()
    shape.move(to:CGPoint(x:30,y:5))
    shape.addCurve(to:CGPoint(x:268,y:22),control1:CGPoint(x:118,y:10),control2:CGPoint(x:190,y:22))
    shape.addCurve(to:CGPoint(x:506,y:264),control1:CGPoint(x:404,y:22),control2:CGPoint(x:506,y:128))
    shape.addCurve(to:CGPoint(x:264,y:506),control1:CGPoint(x:506,y:400),control2:CGPoint(x:400,y:506))
    shape.addCurve(to:CGPoint(x:22,y:268),control1:CGPoint(x:128,y:506),control2:CGPoint(x:22,y:404))
    shape.addCurve(to:CGPoint(x:5,y:30),control1:CGPoint(x:22,y:190),control2:CGPoint(x:10,y:118))
    shape.addCurve(to:CGPoint(x:30,y:5),control1:CGPoint(x:4,y:12),control2:CGPoint(x:12,y:4))
    shape.closeSubpath()
    // In a layer of its own, so what is cut away shows the tile and not a flat color.
    cg.beginTransparencyLayer(auxiliaryInfo:nil)
    cg.saveGState(); cg.addPath(shape); cg.clip()
    cg.drawLinearGradient(gradient([(0x2BD46E,0),(0x8CE9AB,0.5),(0xE3FBE6,1)]),start:.zero,end:CGPoint(x:440,y:440),options:past)
    cg.restoreGState()
    cg.setBlendMode(.destinationOut); cg.setStrokeColor(color(0x000000))
    for (radius,width) in waves {
        cg.setLineWidth(width); cg.strokeEllipse(in:CGRect(x:-10-radius,y:-10-radius,width:radius*2,height:radius*2))
    }
    cg.endTransparencyLayer()
}
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        let cg = context.cgContext
        cg.translateBy(x:0,y:CGFloat(n)); cg.scaleBy(x:CGFloat(n)/1024,y:-CGFloat(n)/1024)
        draw(cg,pixels:n)
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:dest.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}
