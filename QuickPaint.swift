import AppKit

func trainingRect(_ size:NSSize) -> NSRect {
  let w=min(550,size.width*0.67),h=min(310,size.height-224)
  return .init(x:round((size.width-w)/2),y:round((size.height-h)/2)-1,width:w,height:h)
}
func trainingPicture(_ size:NSSize, lake:CGImage,design:Bool=false) -> ScreenStill? {
  guard let context = CGContext(data:nil,width:Int(size.width*2),height:Int(size.height*2),bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
  context.translateBy(x:0,y:size.height*2);context.scaleBy(x:2,y:-2)
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current=NSGraphicsContext(cgContext:context,flipped:true)
  let screen=NSRect(origin:.zero,size:size), box=trainingRect(size).insetBy(dx:8,dy:8)
  NSColor(srgbRed:0.89,green:0.92,blue:0.96,alpha:1).setFill()
  screen.fill()
  let backdrop=NSImage(cgImage:lake,size:NSSize(width:lake.width,height:lake.height))
  let path=NSBezierPath(roundedRect:box,xRadius:13,yRadius:13)
  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow();shadow.shadowColor=NSColor.black.withAlphaComponent(0.17)
  shadow.shadowBlurRadius=17;shadow.shadowOffset=NSSize(width:0,height:-6);shadow.set()
  NSColor.white.setFill();path.fill()
  NSGraphicsContext.restoreGraphicsState()
  path.addClip()
  let imageHeight=max(24,box.height-108),imageSize=backdrop.size
  let cover=max(box.width/imageSize.width,imageHeight/imageSize.height)
  let src=NSRect(x:(imageSize.width-box.width/cover)/2,y:(imageSize.height-imageHeight/cover)/2,width:box.width/cover,height:imageHeight/cover)
  backdrop.draw(in:NSRect(x:box.minX,y:box.minY,width:box.width,height:imageHeight),from:src,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
  let ink=NSColor(srgbRed:0.09,green:0.12,blue:0.18,alpha:1)
  func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ n:CGFloat,_ weight:NSFont.Weight,_ color:NSColor) {
    (s as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:n,weight:weight),.foregroundColor:color])
  }
  label("湖畔小屋",box.minX+22,box.maxY-95,20,.semibold,ink)
  label("意大利  ·  特伦蒂诺",box.minX+22,box.maxY-67,12,.regular,.darkGray)
  label("¥ 1,280",box.minX+22,box.maxY-38,17,.semibold,ink)
  label("/ 晚",box.minX+94,box.maxY-35,12,.regular,.darkGray)
  let button=NSRect(x:box.maxX-142,y:box.maxY-57,width:120,height:38)
  let fill=design ? NSColor(srgbRed:8.0/255,green:121.0/255,blue:245.0/255,alpha:1):ink
  let radius:CGFloat=design ? button.height/2:7
  fill.setFill();NSBezierPath(roundedRect:button,xRadius:radius,yRadius:radius).fill()
  label("立即预订",button.midX-28,button.midY-10,14,.semibold,.white)
  NSGraphicsContext.restoreGraphicsState()
  guard let cg=context.makeImage() else{return nil}
  return ScreenStill(pixels:cg,size:size)
}

extension QuickView {
  override func draw(_ dirtyRect:NSRect) {
    picture.draw(in:shot.bounds,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
    let active = selection.isEmpty && motion == .idle && tool != .eyedropper && (modeWindows || autoTarget || findControls) ? currentWindow : selection
    let shade = NSBezierPath(rect:shot.bounds)
    if !active.isEmpty {shade.appendRect(active)}
    else if tutorial {shade.appendRect(sampleTarget)}
    shade.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(tutorial ? 0.22 : selection.isEmpty ? (tool == .eyedropper ? 0:0.13):0.42).setFill()
    shade.fill()
    if !active.isEmpty || tutorial {
      let r = active.isEmpty ? sampleTarget:active
      NSGraphicsContext.saveGraphicsState()
      NSBezierPath(rect:r).addClip()
      for (i,mark) in marks.enumerated() where i != textIndex {mark.paint()}
      draft?.paint()
      if let i=selectedMark,marks.indices.contains(i),motion == .idle {
        NSColor.snapBlue.setStroke()
        let outline=NSBezierPath(rect:marks[i].extent.insetBy(dx:-4,dy:-4))
        if marks[i].kind == .text {
          NSColor.white.withAlphaComponent(0.9).setStroke();outline.lineWidth=1.75;outline.stroke()
          NSColor.snapBlue.setStroke();outline.lineWidth=1
        }
        outline.setLineDash([4,3],count:2,phase:0);outline.stroke()
      }
      NSGraphicsContext.restoreGraphicsState()
      let border=NSBezierPath(rect:r.insetBy(dx:0.5,dy:0.5))
      NSColor.white.withAlphaComponent(0.90).setStroke();border.lineWidth=3;border.stroke()
      if tutorial && active.isEmpty { border.setLineDash([7,5],count:2,phase:0) }
      NSColor.snapBlue.setStroke();border.lineWidth=1.75;border.stroke()
      if !selection.isEmpty && !hiddenTools && motion != .draw {
        for p in handles {
          let d=NSBezierPath(roundedRect:NSRect(x:p.x-3.5,y:p.y-3.5,width:7,height:7),xRadius:1.5,yRadius:1.5)
          NSColor.white.setFill();d.fill();NSColor.snapBlue.setStroke();d.lineWidth=1.4;d.stroke()
        }
      }
    }
    if editingCaption {
      // NSTextView repaints only its dirty glyph ranges. Draw the complete
      // drag handle behind it on the canvas so incremental typing cannot erase it.
      let frame=NSBezierPath(roundedRect:caption.frame.insetBy(dx:1,dy:1),xRadius:3,yRadius:3)
      NSColor.white.withAlphaComponent(0.86).setStroke();frame.lineWidth=1.75;frame.stroke()
      (captionTooLarge ? NSColor.systemRed:NSColor.snapBlue).setStroke()
      frame.lineWidth=1;frame.setLineDash([4,2],count:2,phase:0);frame.stroke()
    }
    if !tutorial && selection.isEmpty && (comparing || (hints && !hidePrompt)) && motion == .idle {
      let instruction=comparing ? "框选第二张图，松开直接对比   ·   Esc 返回面板" : referenceOnly ? "框选参考图，松开自动返回   ·   Esc 取消" : annotateOnPick ? "框选原图，再点要改的位置   ·   Esc 取消" : tool == .eyedropper ? "单击复制色值   ·   Esc 取消" : findControls ? "单击选控件   ·   Tab 切换   ·   Esc 取消" : (modeWindows || autoTarget) ? "拖动框选   ·   单击选窗口   ·   Tab 选控件" : "拖动框选   ·   空格选窗口   ·   Esc 取消"
      bubble(instruction,at:.init(x:bounds.midX,y:bounds.maxY-62))
    }
    if let sampleColor,(magnifying || tool == .eyedropper),motion == .idle,(selection.isEmpty || selection.contains(hover)) {
      drawLens(sampleColor)
    }
  }
  func bubble(_ s:String,at p:NSPoint,dot:NSColor?=nil) {
    let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:13,weight:.medium),.foregroundColor:NSColor.white]
    let t=s as NSString,sz=t.size(withAttributes:attrs),w=sz.width+(dot==nil ? 32:57)
    let box=NSRect(x:min(bounds.width-w-5,max(6,round(p.x-w/2))),y:p.y,width:w,height:37)
    NSColor(white:0.09,alpha:0.91).setFill()
    NSBezierPath(roundedRect:box,xRadius:9,yRadius:9).fill()
    if let dot {
      dot.setFill()
      let spot=NSBezierPath(roundedRect:.init(x:box.minX+13,y:box.minY+10,width:17,height:17),xRadius:4,yRadius:4)
      spot.fill();NSColor.white.withAlphaComponent(0.8).setStroke();spot.stroke()
    }
    t.draw(at:.init(x:box.minX+(dot == nil ? 16:39),y:box.minY+9),withAttributes:attrs)
  }
}
