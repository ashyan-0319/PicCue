import AppKit

extension QuickView {
  func settledSelection() {
    modeWindows=false;hiddenTools=false;hidePrompt=true
    if referenceOnly && !selection.isEmpty {perform(.reference);return}
    if annotateOnPick && !tutorial && !selection.isEmpty {
      annotateOnPick=false;refresh();perform(.annotate);return
    }
    // Activate only when a crop is accepted. Refresh, resize, undo and redraw
    // must leave a subsequently chosen tool alone.
    if !selection.isEmpty && !editingSticker {
      tool = tools[.rect]?.superview===strip ? .rect:.select
      selectedMark=nil
      sampleColor=nil
    }
    refresh()
  }
  func pickPrevious() {
    guard !tutorial,selection.isEmpty,let old=previousRegion else {
      say("此屏幕还没有成功截图的范围。");return
    }
    let crop=bounds.intersection(old)
    guard !crop.isNull,crop.width>=8,crop.height>=8 else{say("当前屏幕尺寸已变化，请重新框选。");return}
    selection=crop;settledSelection()
  }
  func toggleTools(){
    guard !selection.isEmpty,motion == .idle,caption.isHidden else{return}
    hiddenTools.toggle()
    if hiddenTools {
      swatches.isHidden=true;status.isHidden=true
      window?.makeFirstResponder(self)
    }
    refresh()
  }
  @discardableResult func nudge(_ keyCode:UInt16,flags:NSEvent.ModifierFlags)->Bool {
    guard [123,124,125,126].contains(keyCode),!selection.isEmpty,motion == .idle,
          !(window?.firstResponder is NSTextView) else{return false}
    if editingSticker && (selectedMark==nil || flags.contains(.shift) || flags.contains(.command)) {return true}
    let dx:CGFloat=keyCode==123 ? -1 : keyCode==124 ? 1:0
    let dy:CGFloat=keyCode==126 ? -1 : keyCode==125 ? 1:0
    var rect=shot.pixelRect(selection)
    guard !rect.isNull else{return true}
    let w=CGFloat(shot.pixels.width),h=CGFloat(shot.pixels.height)
    let previous=rect
    if flags.contains(.command) || flags.contains(.shift) {
      let delta:CGFloat=flags.contains(.command) ? 1:-1
      var l=rect.minX,r=rect.maxX,t=rect.minY,b=rect.maxY
      if dx<0 {l=max(0,min(r-1,l-delta))}
      if dx>0 {r=min(w,max(l+1,r+delta))}
      if dy<0 {t=max(0,min(b-1,t-delta))}
      if dy>0 {b=min(h,max(t+1,b+delta))}
      rect=CGRect(x:l,y:t,width:r-l,height:b-t)
    } else if let i=selectedMark,marks.indices.contains(i) {
      let m=marks[i],r=m.extent
      record()
      marks[i]=m.shifted(x:min(selection.maxX-r.maxX,max(selection.minX-r.minX,dx/shot.sx)),y:min(selection.maxY-r.maxY,max(selection.minY-r.minY,dy/shot.sy)))
      refresh();return true
    } else {
      rect.origin.x=min(w-rect.width,max(0,rect.minX+dx))
      rect.origin.y=min(h-rect.height,max(0,rect.minY+dy))
    }
    if rect != previous {
      record()
      selection=NSRect(x:rect.minX/shot.sx,y:rect.minY/shot.sy,width:rect.width/shot.sx,height:rect.height/shot.sy)
      refresh()
    }
    return true
  }
  func pointLens(at p:NSPoint) {
    hover=p.bounded(shot.bounds)
    sampleColor=shot.color(at:hover,marks:marks)
    needsDisplay=true
  }
  // Use a composited tile, including all committed privacy covers. Never
  // magnify an unredacted backing pixel underneath a solid cover.
  func drawLens(_ color:NSColor) {
    let radius=5
    let x=min(shot.pixels.width-1,max(0,Int(floor((hover.x-shot.origin.x)*shot.sx))))
    let y=min(shot.pixels.height-1,max(0,Int(floor((hover.y-shot.origin.y)*shot.sy))))
    let ix=max(0,x-radius),iy=max(0,y-radius)
    let iw=min(shot.pixels.width,x+radius+1)-ix,ih=min(shot.pixels.height,y+radius+1)-iy
    let area=NSRect(x:shot.origin.x+CGFloat(ix)/shot.sx,y:shot.origin.y+CGFloat(iy)/shot.sy,width:CGFloat(iw)/shot.sx,height:CGFloat(ih)/shot.sy)
    guard let pixel=shot.output(area,marks) else{return}
    let w:CGFloat=141,h:CGFloat=154
    let left=hover.x+w+27<bounds.width ? hover.x+18:hover.x-w-18
    let top=hover.y+h+28<bounds.height ? hover.y+18:hover.y-h-18
    let rect=NSRect(x:max(6,round(left)),y:max(6,round(top)),width:w,height:h)
    let bg=NSBezierPath(roundedRect:rect,xRadius:11,yRadius:11)
    NSColor(white:0.085,alpha:0.97).setFill();bg.fill()
    let target=NSRect(x:rect.minX+15.5,y:rect.minY+10,width:110,height:110)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect:target,xRadius:4,yRadius:4).addClip()
    NSColor(white:0.35,alpha:1).setFill();target.fill()
    NSGraphicsContext.current?.imageInterpolation = .none
    let screen=target.origin.plus(CGFloat(ix-x+radius)*10,CGFloat(iy-y+radius)*10)
    let tile=NSImage(cgImage:pixel,size:.init(width:iw,height:ih))
    tile.draw(in:.init(origin:screen,size:.init(width:iw*10,height:ih*10)),from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
    let mid=NSRect(x:target.midX-5,y:target.midY-5,width:10,height:10)
    NSColor.black.setStroke();let cursor=NSBezierPath(rect:mid);cursor.lineWidth=3;cursor.stroke()
    NSColor.white.setStroke();cursor.lineWidth=1.5;cursor.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let spot=NSBezierPath(roundedRect:.init(x:rect.minX+19,y:rect.maxY-24,width:15,height:15),xRadius:4,yRadius:4)
    color.setFill();spot.fill()
    NSColor.white.withAlphaComponent(0.7).setStroke();spot.stroke()
    let label=color.hexRGB as NSString
    label.draw(at:.init(x:rect.minX+44,y:rect.maxY-25),withAttributes:[.font:NSFont.monospacedSystemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor.white])
  }
}
