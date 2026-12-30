import AppKit
import CoreGraphics

enum QuickTool: String, CaseIterable {
  case select, rect, arrow, pen, text, number, cover, eyedropper, ellipse, line
  var help: (String, String, String) {
    switch self {
    case .select: return ("cursorarrow", "移动标注或选区", "V")
    case .rect: return ("rectangle", "矩形", "R")
    case .arrow: return ("arrow.up.right", "箭头", "A")
    case .line: return ("line.diagonal", "直线", "L")
    case .ellipse: return ("circle", "椭圆", "O")
    case .pen: return ("pencil.tip", "画笔", "P")
    case .text: return ("textformat", "文字", "T")
    case .number: return ("number.circle", "编号", "N")
    case .cover: return ("lock.fill", "实心遮挡", "B")
    case .eyedropper: return ("eyedropper", "取色并复制色值", "I")
    }
  }
}

extension NSColor {
  static var snapBlue: NSColor { NSColor(srgbRed: 0.0157, green: 0.4118, blue: 0.86, alpha: 1) }
  static var snapRed: NSColor { NSColor(srgbRed: 0.98, green: 0.22, blue: 0.19, alpha: 1) }
  var hexRGB: String {
    let c = usingColorSpace(.sRGB) ?? self
    return String(format: "#%02X%02X%02X", Int((c.redComponent*255).rounded()), Int((c.greenComponent*255).rounded()), Int((c.blueComponent*255).rounded()))
  }
}

extension NSPoint {
  func bounded(_ r: NSRect) -> NSPoint {
    NSPoint(x: min(r.maxX, max(r.minX, x)), y: min(r.maxY, max(r.minY, y)))
  }
  func plus(_ x: CGFloat, _ y: CGFloat) -> NSPoint { .init(x: self.x+x, y: self.y+y) }
  func rect(to p: NSPoint) -> NSRect {
    .init(x: min(x,p.x), y: min(y,p.y), width: abs(x-p.x), height: abs(y-p.y))
  }
}

struct QuickMark {
  var kind: QuickTool
  var a, b: NSPoint
  var color: NSColor = .snapRed
  var line: CGFloat = 3
  var value = ""
  var path: [NSPoint] = []
  var captionStyle=CaptionStyle()
  var wrapWidth:CGFloat=16384
  var captionLayout:CaptionLayout {CaptionLayout(value,style:captionStyle,ink:color,width:wrapWidth)}
  var extent: NSRect {
    switch kind {
    case .text:
      return .init(origin:a,size:captionLayout.size)
    case .number: return NSRect(x:a.x-12,y:a.y-12,width:24,height:24)
    case .pen: return path.reduce(a.rect(to: b)) { $0.union(NSRect(origin:$1,size:.init(width:0.1,height:0.1))) }
    default: return a.rect(to: b)
    }
  }
  func shifted(x: CGFloat, y: CGFloat) -> Self {
    var next = self
    next.a = a.plus(x,y); next.b = b.plus(x,y); next.path = path.map { $0.plus(x,y) }
    return next
  }
  func hits(_ p: NSPoint) -> Bool {
    let box = extent
    guard box.insetBy(dx:-7,dy:-7).contains(p) else { return false }
    if kind == .rect { return !box.insetBy(dx:5,dy:5).contains(p) }
    if kind == .ellipse {
      let radius=max(0.5,min(box.width,box.height)/2)
      return abs(hypot((p.x-box.midX)/max(0.5,box.width/2),(p.y-box.midY)/max(0.5,box.height/2))-1)*radius<=7
    }
    if kind == .arrow || kind == .line || kind == .pen {
      let pts = kind == .pen ? path:[a,b]
      for (s,t) in zip(pts,pts.dropFirst()) {
        let dx = t.x-s.x, dy = t.y-s.y
        let u = min(1, max(0, ((p.x-s.x)*dx+(p.y-s.y)*dy) / max(0.01, dx*dx+dy*dy)))
        if hypot(s.x+dx*u-p.x, s.y+dy*u-p.y) < line+5 { return true }
      }
      return false
    }
    return true
  }
  func paint() {
    if kind == .text {captionLayout.paint(at:a);return}
    let r = extent, pen = NSBezierPath()
    pen.lineWidth = line; pen.lineJoinStyle = .round; pen.lineCapStyle = .round
    color.set()
    switch kind {
    case .rect:
      pen.appendRoundedRect(r,xRadius:3,yRadius:3); pen.stroke()
    case .ellipse: pen.appendOval(in:r);pen.stroke()
    case .line: pen.move(to:a);pen.line(to:b);pen.stroke()
    case .cover:
      NSColor(srgbRed:0.08,green:0.09,blue:0.11,alpha:1).setFill()
      // A scaled pin may have a fractional origin or backing scale. Fill
      // every intersecting physical pixel without a translucent edge.
      if let context=NSGraphicsContext.current?.cgContext {
        let pixelBounds=context.convertToDeviceSpace(r.integral).standardized.integral
        context.saveGState()
        context.setShouldAntialias(false)
        context.fill(context.convertToUserSpace(pixelBounds).standardized)
        context.restoreGState()
      }else{r.integral.fill()}
    case .arrow:
      let angle = atan2(b.y-a.y,b.x-a.x), length = min(hypot(b.x-a.x,b.y-a.y)*0.65, 5.5*line)
      pen.move(to:a)
      pen.line(to:b.plus(-cos(angle)*length*0.65, -sin(angle)*length*0.65)); pen.stroke()
      let head = NSBezierPath()
      head.move(to:b)
      for d in [angle-0.46,angle+0.46] { head.line(to:b.plus(-cos(d)*length, -sin(d)*length)) }
      head.close(); head.fill()
    case .pen:
      pen.move(to:a); for p in path { pen.line(to:p) }; pen.stroke()
    case .number:
      let shape=NSBezierPath(ovalIn:r)
      shape.fill()
      NSColor.white.setStroke();shape.lineWidth=1.5;shape.stroke()
      let darkInk = (color.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) > 0.95 && (color.usingColorSpace(.sRGB)?.greenComponent ?? 0) > 0.7
      let attrs: [NSAttributedString.Key: Any] = [.font:NSFont.systemFont(ofSize:13,weight:.bold),
                                                  .foregroundColor:darkInk ? NSColor.black : NSColor.white]
      let str = value as NSString, size = str.size(withAttributes:attrs)
      str.draw(at:.init(x:r.midX-size.width/2,y:r.midY-size.height/2),withAttributes:attrs)
    default: break
    }
  }
}

// The capture is retained only for the active overlay. Pixel bounds use the same
// rounded edges for the dimension label, crop and output, even at a fractional scale.
struct ScreenStill {
  let pixels: CGImage
  let size: NSSize
  // Detached stickers can be much narrower than the tools. Their location
  // is only for layout and never changes the exported pixel grid.
  var origin=NSPoint.zero
  var sx: CGFloat { CGFloat(pixels.width)/size.width }
  var sy: CGFloat { CGFloat(pixels.height)/size.height }
  var bounds: NSRect { NSRect(origin:origin,size:size) }
  func pixelRect(_ crop: NSRect) -> CGRect {
    let rect=crop.offsetBy(dx:-origin.x,dy:-origin.y)
    let x = (rect.minX*sx).rounded(), y = (rect.minY*sy).rounded()
    return CGRect(x:x,y:y,width:(rect.maxX*sx).rounded()-x,height:(rect.maxY*sy).rounded()-y)
      .intersection(.init(x:0,y:0,width:pixels.width,height:pixels.height))
  }
  func output(_ selection: NSRect, _ marks: [QuickMark]) -> CGImage? {
    let r = pixelRect(selection)
    guard !r.isNull, r.width >= 1, r.height >= 1, r.width*r.height <= CGFloat(maxPixels),
      let cut = pixels.cropping(to:r) else { return nil }
    // Always detach a cropped pin from the full CGImage backing store.
    guard let g = CGContext(data:nil,width:cut.width,height:cut.height,bitsPerComponent:8,bytesPerRow:0,
      space:CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    g.draw(cut,in:.init(origin:.zero,size:r.size))
    g.translateBy(x:-r.minX,y:r.maxY);g.scaleBy(x:sx,y:-sy)
    g.translateBy(x:-origin.x,y:-origin.y)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:g,flipped:true)
    for mark in marks { mark.paint() }
    NSGraphicsContext.restoreGraphicsState()
    return g.makeImage()
  }
  func color(at p: NSPoint, marks: [QuickMark]) -> NSColor? {
    let x = min(pixels.width-1,max(0,Int(floor((p.x-origin.x)*sx))))
    let y = min(pixels.height-1,max(0,Int(floor((p.y-origin.y)*sy))))
    let target = NSRect(x:origin.x+CGFloat(x)/sx,y:origin.y+CGFloat(y)/sy,width:1/sx,height:1/sy)
    guard let point = output(target,marks),
      let g = CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
         space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    g.draw(point,in:.init(x:0,y:0,width:1,height:1))
    guard let data = g.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    return NSColor(srgbRed:CGFloat(data[0])/255,green:CGFloat(data[1])/255,blue:CGFloat(data[2])/255,alpha:1)
  }
}
