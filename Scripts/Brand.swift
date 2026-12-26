import AppKit

// Run from the repository root with swift Scripts/Brand.swift.
func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed:CGFloat(hex >> 16)/255, green:CGFloat((hex >> 8)&255)/255,
            blue:CGFloat(hex&255)/255, alpha:1)
}

func fill(_ path: NSBezierPath, _ colors: [Int], _ angle: CGFloat) {
    NSGradient(colors:colors.map(color))!.draw(in:path,angle:angle)
}

func mark() {
    let tile = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:185,yRadius:185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width:0,height:-14)
    shadow.shadowColor = .black.withAlphaComponent(0.32)
    shadow.set()
    color(0x092d26).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    fill(tile,[0x11634c,0x07392e,0x041d1c],-58)
    tile.lineWidth = 5
    NSColor.white.withAlphaComponent(0.15).setStroke()
    tile.stroke()

    let leg = NSBezierPath()
    leg.move(to:NSPoint(x:439,y:510))
    leg.line(to:NSPoint(x:594,y:524))
    leg.line(to:NSPoint(x:758,y:288))
    leg.curve(to:NSPoint(x:738,y:249),controlPoint1:NSPoint(x:771,y:269),controlPoint2:NSPoint(x:760,y:249))
    leg.line(to:NSPoint(x:658,y:249))
    leg.curve(to:NSPoint(x:592,y:285),controlPoint1:NSPoint(x:628,y:249),controlPoint2:NSPoint(x:608,y:261))
    leg.close()
    fill(leg,[0x00a368,0x52ffa0],-62)

    let ribbon = NSBezierPath()
    ribbon.move(to:NSPoint(x:278,y:282))
    ribbon.line(to:NSPoint(x:278,y:694))
    ribbon.curve(to:NSPoint(x:365,y:781),controlPoint1:NSPoint(x:278,y:744),controlPoint2:NSPoint(x:315,y:781))
    ribbon.line(to:NSPoint(x:548,y:781))
    ribbon.curve(to:NSPoint(x:755,y:586),controlPoint1:NSPoint(x:681,y:781),controlPoint2:NSPoint(x:755,y:703))
    ribbon.curve(to:NSPoint(x:542,y:389),controlPoint1:NSPoint(x:755,y:463),controlPoint2:NSPoint(x:662,y:389))
    ribbon.line(to:NSPoint(x:422,y:389))
    ribbon.line(to:NSPoint(x:422,y:323))
    ribbon.curve(to:NSPoint(x:348,y:249),controlPoint1:NSPoint(x:422,y:282),controlPoint2:NSPoint(x:389,y:249))
    ribbon.line(to:NSPoint(x:311,y:249))
    ribbon.curve(to:NSPoint(x:278,y:282),controlPoint1:NSPoint(x:291,y:249),controlPoint2:NSPoint(x:278,y:262))
    ribbon.close()
    ribbon.windingRule = .evenOdd
    ribbon.move(to:NSPoint(x:451,y:665))
    ribbon.curve(to:NSPoint(x:482,y:682),controlPoint1:NSPoint(x:451,y:685),controlPoint2:NSPoint(x:465,y:692))
    ribbon.line(to:NSPoint(x:617,y:603))
    ribbon.curve(to:NSPoint(x:617,y:565),controlPoint1:NSPoint(x:635,y:593),controlPoint2:NSPoint(x:635,y:575))
    ribbon.line(to:NSPoint(x:482,y:486))
    ribbon.curve(to:NSPoint(x:451,y:503),controlPoint1:NSPoint(x:465,y:476),controlPoint2:NSPoint(x:451,y:483))
    ribbon.close()
    fill(ribbon,[0xe4ffef,0x86ffd0,0x28e99e],-68)
}

func render(_ path:String, width:Int, height:Int, draw:() -> Void) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
        bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}
try render("Branding/Relay.png",width:1024,height:1024,draw:mark)
try render("Branding/Header.png",width:1600,height:400) {
    fill(NSBezierPath(roundedRect:NSRect(x:0,y:0,width:1600,height:400),xRadius:52,yRadius:52),[0x041e1d,0x08563d],12)
    for i in 0..<12 {
        let x = CGFloat(i)*36 + 1000
        let line = NSBezierPath()
        line.move(to:NSPoint(x:x,y:0))
        line.curve(to:NSPoint(x:x+240,y:400),controlPoint1:NSPoint(x:x+180,y:100),controlPoint2:NSPoint(x:x+60,y:300))
        color(0x7affbc).withAlphaComponent(0.18).setStroke()
        line.lineWidth = 6
        line.stroke()
    }
    NSGraphicsContext.saveGraphicsState()
    let transform = NSAffineTransform()
    transform.translateX(by:60,yBy:30)
    transform.scale(by:340/1024)
    transform.concat()
    mark()
    NSGraphicsContext.restoreGraphicsState()
    NSString(string:"Relay Native").draw(at:NSPoint(x:435,y:164),withAttributes:[.font:NSFont.systemFont(ofSize:91,weight:.bold),.foregroundColor:NSColor.white])
    NSString(string:"Xbox Remote Play for Mac").draw(at:NSPoint(x:440,y:115),withAttributes:[.font:NSFont.systemFont(ofSize:40,weight:.medium),.foregroundColor:color(0xa5fcd2)])
}
