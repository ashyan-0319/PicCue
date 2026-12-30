import AppKit

extension CaptureBar {
  // Build the same view as a real selection without requesting screen access.
  static func sample(_ order:[String])->QuickView? {
    guard let pixel=CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() else{return nil}
    let shot=ScreenStill(pixels:pixel,size:NSSize(width:960,height:600))
    let view=QuickView(shot,tutorial:false,hints:false,toolbar:order)
    view.selection=NSRect(x:80,y:50,width:800,height:400)
    view.settledSelection()
    return view
  }
  static func preview(_ order:[String],highlight:String?=nil)->NSBitmapImageRep? {
    guard let view=sample(order) else{return nil}
    let strip=view.strip
    if let highlight {
      for case let button as SnapButton in strip.subviews {button.selected=button.identifier?.rawValue==highlight}
    }
    let size=strip.bounds.size
    guard let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*2),pixelsHigh:Int(size.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else{return nil}
    rep.size=size
    strip.appearance=NSApp.effectiveAppearance
    strip.effectiveAppearance.performAsCurrentDrawingAppearance {
      strip.cacheDisplay(in:strip.bounds,to:rep)
    }
    return rep
  }
  static var webSpec:String {
    guard let view=sample(standard) else{return "{}"}
    var paths=[String:String]()
    for case let b as SnapButton in view.strip.subviews {
      if let key=b.identifier?.rawValue {paths[key]=SnapIcon.paths[b.glyph]}
    }
    let record:[String:Any]=["order":standard,"paths":paths]
    guard let data=try? JSONSerialization.data(withJSONObject:record) else{return "{}"}
    return String(decoding:data,as:UTF8.self)
  }
}
