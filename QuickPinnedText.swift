import AppKit

// Explicit paste only. Treat text as plain characters, including any markup,
// and never read files or follow links from a string.
enum PinCard {
  static func color(_ text:String)->NSColor? {
    var hex=String(text.trimmingCharacters(in:.whitespacesAndNewlines).dropFirst())
    guard text.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("#"),
      [3,6].contains(hex.count) else{return nil}
    if hex.count==3 {hex=hex.map{String(repeating:$0,count:2)}.joined()}
    guard let rgb=Int(hex,radix:16) else{return nil}
    return NSColor(srgbRed:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
  }
  static func draw(_ value:String,dark:Bool)->(CGImage,NSSize)? {
    guard value.utf16.count<=2000 else{return nil}
    let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
    guard !text.isEmpty else{return nil}
    let tone=color(text)
    let label=(tone?.hexRGB ?? text) as NSString
    let font:NSFont=tone==nil ? .systemFont(ofSize:15,weight:.regular):.monospacedSystemFont(ofSize:17,weight:.semibold)
    let ink=dark ? NSColor.white:NSColor(srgbRed:0.09,green:0.11,blue:0.14,alpha:1)
    let paragraph=NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byCharWrapping;paragraph.lineSpacing=3
    let attrs:[NSAttributedString.Key:Any]=[.font:font,.paragraphStyle:paragraph,.foregroundColor:ink]
    let opts:NSString.DrawingOptions=[.usesLineFragmentOrigin,.usesFontLeading]
    let layout=label.boundingRect(with:.init(width:444,height:10000),options:opts,attributes:attrs)
    guard layout.height<640 else{return nil}
    let size=NSSize(width:tone==nil ? max(110,ceil(layout.width)+38):182,
                    height:tone==nil ? ceil(layout.height)+32:65)
    guard let ctx=CGContext(data:nil,width:Int(size.width*2),height:Int(size.height*2),bitsPerComponent:8,bytesPerRow:0,
      space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
    ctx.translateBy(x:0,y:size.height*2);ctx.scaleBy(x:2,y:-2)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
    (dark ? NSColor(srgbRed:0.14,green:0.15,blue:0.17,alpha:1):.white).setFill()
    NSRect(origin:.zero,size:size).fill()
    if let tone {
      let swatch=NSBezierPath(roundedRect:.init(x:14,y:12,width:41,height:41),xRadius:8,yRadius:8)
      tone.setFill();swatch.fill()
      ink.withAlphaComponent(0.19).setStroke();swatch.stroke()
    }
    let x:CGFloat=tone==nil ? 18:69
    label.draw(with:.init(x:x,y:round((size.height-layout.height)/2),width:size.width-x-10,height:size.height),options:opts,attributes:attrs)
    NSGraphicsContext.restoreGraphicsState()
    guard let cg=ctx.makeImage() else{return nil}
    return(cg,size)
  }
}
