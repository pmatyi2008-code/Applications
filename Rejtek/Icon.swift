import AppKit
for n in [16,32,128,256,512] {
 for scale in [1,2] {
    let px = n*scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
    let tile = NSBezierPath(roundedRect:NSRect(x:88,y:88,width:848,height:848),xRadius:192,yRadius:192)
    NSGradient(starting:NSColor(srgbRed:0.11,green:0.79,blue:1,alpha:1),ending:NSColor(srgbRed:0.05,green:0.22,blue:0.84,alpha:1))!.draw(in:tile,angle:-75)
    NSColor.white.withAlphaComponent(0.35).setStroke(); tile.lineWidth = 6; tile.stroke()
    let eye = NSBezierPath()
    eye.move(to:NSPoint(x:174,y:512))
    eye.curve(to:NSPoint(x:850,y:512),controlPoint1:NSPoint(x:343,y:806),controlPoint2:NSPoint(x:681,y:806))
    eye.curve(to:NSPoint(x:174,y:512),controlPoint1:NSPoint(x:681,y:218),controlPoint2:NSPoint(x:343,y:218))
    NSColor.white.setFill();eye.fill()
    NSGradient(starting:.systemBlue,ending:NSColor(srgbRed:0.02,green:0.08,blue:0.32,alpha:1))!.draw(in:NSBezierPath(ovalIn:NSRect(x:356,y:356,width:312,height:312)),angle:-90)
    NSColor.white.setFill();NSBezierPath(ovalIn:NSRect(x:436,y:532,width:80,height:80)).fill()
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/Rejtek.iconset/icon_\(n)x\(n)\(scale==1 ? "" : "@2x").png"))
 }
}
