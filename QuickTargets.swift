import AppKit

// Optional local hit testing for solid fills, such as a button in a mockup.
// This map is created on the first explicit Tab only. No Accessibility / AX
// access, app inspection, second capture, or background sampling.
final class ControlMap {
  let w:Int,h:Int
  let sx:CGFloat,sy:CGFloat
  let rgba:[UInt8]
  init?(_ shot:ScreenStill) {
    let k=min(1,min(2400/shot.size.width,1500/shot.size.height))
    let width=Int(round(k*shot.size.width)),height=Int(round(k*shot.size.height))
    guard width>=32,height>=32 else{return nil}
    w=width;h=height;sx=CGFloat(width)/shot.size.width;sy=CGFloat(height)/shot.size.height
    var bytes=[UInt8](repeating:0,count:w*h*4)
    let ok=bytes.withUnsafeMutableBytes { ptr -> Bool in
      guard let ctx=CGContext(data:ptr.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return false}
      ctx.interpolationQuality = .low
      ctx.draw(shot.pixels,in:.init(x:0,y:0,width:width,height:height))
      return true
    }
    guard ok else{return nil}
    rgba=bytes
  }
  func find(_ p:NSPoint)->NSRect? {
    let x=Int(p.x*sx),y=Int(p.y*sy)
    guard x>=0,x<w,y>=0,y<h else{return nil}
    // Select a nearby fill by frequency so a glyph directly under the
    // crosshair doesn't turn a whole button into an individual letter.
    var colors=[Int:(Int,Int)](),best=0,n=0
    for dy in stride(from:-8,through:8,by:2) where y+dy>=0 && y+dy<h {
      for dx in stride(from:-8,through:8,by:2) where x+dx>=0 && x+dx<w {
        let pos=((y+dy)*w+x+dx)*4
        let id=(Int(rgba[pos]>>3)<<10)|(Int(rgba[pos+1]>>3)<<5)|Int(rgba[pos+2]>>3)
        let c=(colors[id]?.0 ?? 0)+1
        colors[id]=(c,pos)
        if c>n {n=c;best=pos}
      }
    }
    guard n>=20 else{return nil}
    let red=Int(rgba[best]),green=Int(rgba[best+1]),blue=Int(rgba[best+2])
    func same(_ a:Int,_ b:Int)->Bool {
      guard a>=0,a<w,b>=0,b<h else{return false}
      let j=(b*w+a)*4
      return abs(Int(rgba[j])-red)<=17 && abs(Int(rgba[j+1])-green)<=17 && abs(Int(rgba[j+2])-blue)<=17
    }
    // Follow a few parallel scan lines. The best ones pass above or below
    // the label. Ignore unbounded fills and shapes with no clear boundary.
    let maxW=Int(840*sx),maxH=Int(360*sy)
    var left=x,right=x,top=y,bottom=y
    func horizontal(_ b:Int) {
      guard same(x,b) else{return}
      var a=x,c=x+1
      while a>0 && x-a<=maxW && same(a-1,b){a-=1}
      while c<w && c-a<=maxW && same(c,b){c+=1}
      if c-a>right-left {left=a;right=c}
    }
    for y0 in stride(from:y-15,through:y+15,by:3){horizontal(y0)}
    guard right-left>=12 && right-left<=maxW else{return nil}
    for a in stride(from:left+2,to:right-1,by:max(1,(right-left)/24)) where same(a,y) {
      var b=y,d=y+1
      while b>0 && y-b<=maxH && same(a,b-1){b-=1}
      while d<h && d-b<=maxH && same(a,d){d+=1}
      if d-b>bottom-top {top=b;bottom=d}
    }
    guard bottom-top>=10 && bottom-top<=maxH else{return nil}
    for b in stride(from:top+1,to:bottom-1,by:max(1,(bottom-top)/14)) {horizontal(b)}
    guard right-left<=maxW,right-left>=Int(15*sx),x>=left,x<right,y>=top,y<bottom else{return nil}
    var ok=0
    for i in 1...7 {for j in 1...5 {
      if same(left+(right-left)*i/8,top+(bottom-top)*j/6){ok+=1}
    }}
    guard ok>=19 else{return nil}
    return NSRect(x:CGFloat(left)/sx,y:CGFloat(top)/sy,width:CGFloat(right-left)/sx,height:CGFloat(bottom-top)/sy)
  }
}

extension QuickView {
  func target(at p:NSPoint)->NSRect? {
    if findControls {return controlMap?.find(p)}
    guard autoTarget || modeWindows else{return nil}
    return candidates.first(where:{$0.contains(p)}) ?? (modeWindows ? bounds:nil)
  }
  func cycleTarget() {
    guard !tutorial,selection.isEmpty,!editingSticker else{return}
    if findControls {
      findControls=false;autoTarget=false;modeWindows=false
    }else if autoTarget || modeWindows || candidates.isEmpty {
      if controlMap==nil {controlMap=ControlMap(shot)}
      findControls=controlMap != nil;modeWindows=false;autoTarget=false
    }else {autoTarget=true;modeWindows=false}
    currentWindow=target(at:hover) ?? .zero
    if hints {say(findControls ? "控件识别 · 单击选中，也可以直接拖框" : autoTarget ? "窗口识别":"自由框选",for:1.05)}
    needsDisplay=true
  }
}
