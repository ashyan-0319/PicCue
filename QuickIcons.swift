import AppKit

// Bundled 24-unit SVGs. Lucide controls use the default stroke. The status mark overrides it.
// AppKit lays icons out in points, preserving the Retina backing scale.
enum SnapIcon {
  static let side:CGFloat=16
  static let paths:[String:String] = {
    guard let url=Bundle.main.url(forResource:"native-icons",withExtension:"json",subdirectory:"Web"),
          let data=try? Data(contentsOf:url),
          let values=try? JSONDecoder().decode([String:String].self,from:data) else{return [:]}
    return values
  }()
  private static var cache=[String:NSImage]()
  static func image(_ name:String)->NSImage? {
    if let cached=cache[name]{return cached}
    let size=NSSize(width:side,height:side)
    if let elements=paths[name] {
      let svg="""
      <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">\(elements)</svg>
      """
      if let image=NSImage(data:Data(svg.utf8)),image.isValid {
        image.size=size;image.isTemplate=true
        cache[name]=image
        return image
      }
    }
    if testing {print("Missing icon",name)}
    return NSImage(systemSymbolName:name,accessibilityDescription:nil)
  }
  static func draw(_ name:String,at origin:NSPoint,tint:NSColor) {
    guard !name.isEmpty,let icon=image(name),let g=NSGraphicsContext.current?.cgContext else{return}
    let rect=NSRect(origin:origin,size:NSSize(width:side,height:side))
    g.saveGState()
    g.beginTransparencyLayer(auxiliaryInfo:nil)
    icon.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    g.setBlendMode(.sourceIn)
    g.setFillColor(tint.cgColor);g.fill(rect)
    g.endTransparencyLayer()
    g.restoreGState()
  }
}
