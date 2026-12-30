import AppKit

// Use native magnification when available. If only indirect touches arrive,
// measure the distance between the same two contacts, in device points.
// Never apply both distance and magnification for the same movement.
struct PinPinch {
  var anchor:NSPoint?
  var native=false
  var lastDistance:CGFloat?
  var tracking=false
  var active:Bool {native || tracking}
  mutating func delta(distance:CGFloat)->CGFloat? {
    guard !native,distance.isFinite,distance>0 else{return nil}
    guard let previous=lastDistance else{lastDistance=distance;return nil}
    if !tracking && abs(distance-previous)<max(3,previous*0.045) {return nil}
    tracking=true;lastDistance=distance
    return log(distance/previous)
  }
}
extension PinSurface {
  var isCandidate:Bool {
    guard let w=host?.comparison,w.isVisible,w.needsSecond,let pin=window as? SnapPanel else{return false}
    return !w.uses(pin) && !pin.ignoresMouseEvents
  }
  override func mouseEntered(with event:NSEvent){
    hideWork?.cancel()
    if controls==nil && dragStart==nil && !scaleVisible {showControls()}
  }
  override func mouseExited(with event:NSEvent){
    hideWork?.cancel()
    let work=DispatchWorkItem{[weak self] in
      guard let self else{return}
      let p=NSEvent.mouseLocation
      if self.window?.frame.contains(p) != true && self.controls?.frame.contains(p) != true {self.hideControls()}
    }
    hideWork=work
    DispatchQueue.main.asyncAfter(deadline:.now()+0.17,execute:work)
  }
  func showControls(){
    guard let w=window,w.isVisible,!w.ignoresMouseEvents,host?.busy != true,controls==nil else{return}
    let strip=SnapStrip(frame:.zero);strip.compact=true;strip.corner=9
    let compare=SnapButton("rectangle.split.3x1",isCandidate ? "加入对比":"对比",width:isCandidate ? 90:66,help:isCandidate ? "加入对比　C":"对比贴图　C"){[weak self] in self?.apply(.compare)}
    compare.selected=true
    strip.add(compare)
    strip.add(SnapButton("text.bubble",help:"批注　G"){[weak self] in self?.apply(.annotate)})
    strip.add(SnapButton(beforeMini==nil ? "rectangle.compress.vertical":"arrow.up.left.and.arrow.down.right",help:beforeMini==nil ? "缩成小图　⇧ 双击":"恢复大小　⇧ 双击"){[weak self] in self?.apply(.mini)})
    strip.divide()
    strip.add(SnapButton("xmark",help:"关闭贴图　⌘W"){[weak self] in self?.apply(.close)})
    strip.addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil))
    let bar=snapPanel(strip.frame,view:strip,floating:true)
    controls=bar;positionControls()
    w.addChildWindow(bar,ordered:.above);bar.orderFrontRegardless()
  }
  func positionControls(){
    guard let w=window,let area=w.screen?.visibleFrame,let bar=controls else{return}
    let f=w.frame,h=bar.frame.height
    let top=f.maxY+3
    let y=top+h<=area.maxY ? top:(f.minY-3-h>=area.minY ? f.minY-3-h:f.maxY-h-6)
    bar.setFrameOrigin(.init(x:round(max(area.minX,min(area.maxX,f.maxX)-bar.frame.width)),y:round(max(area.minY,min(y,area.maxY-h)))))
  }
  func hideControls(){
    hideWork?.cancel()
    guard let bar=controls else{return}
    controls=nil;bar.parent?.removeChildWindow(bar);bar.orderOut(nil)
  }
  func drawScale(){
    let label=String(Int((scale*100).rounded()))+"%"
    let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:12,weight:.medium),.foregroundColor:NSColor.white]
    let size=(label as NSString).size(withAttributes:attrs)
    let rect=NSRect(x:round(bounds.midX-size.width/2),y:round(bounds.midY-size.height/2),width:size.width,height:size.height)
    guard bounds.width>size.width+6,bounds.height>size.height+2 else{return}
    NSColor.black.withAlphaComponent(0.76).setFill()
    NSBezierPath(roundedRect:rect.insetBy(dx:-8,dy:-4),xRadius:7,yRadius:7).fill()
    (label as NSString).draw(in:rect,withAttributes:attrs)
  }
  func wheelZoom(_ delta:CGFloat,at point:NSPoint){
    guard dragStart==nil else{return}
    hideControls();beforeMini=nil;scaleVisible=true
    zoom(scale*exp(max(-0.6,min(0.6,delta))),at:point)
    needsDisplay=true;scaleWork?.cancel()
    let work=DispatchWorkItem{[weak self] in
      guard let self else{return}
      self.scaleVisible=false;self.needsDisplay=true
      if self.pinch.native {self.pinch=PinPinch()}
      if self.window?.frame.contains(NSEvent.mouseLocation)==true {self.showControls()}
    }
    scaleWork=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.65,execute:work)
  }
  func gestureAnchor(_ event:NSEvent,in w:NSWindow)->NSPoint {
    let p=event.window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
    return w.frame.contains(p) ? p:NSPoint(x:w.frame.midX,y:w.frame.midY)
  }
  override func magnify(with event:NSEvent){
    guard let w=window,!w.ignoresMouseEvents,dragStart==nil else{return}
    if event.phase.contains(.cancelled) {pinch=PinPinch();return}
    if event.phase.contains(.began) || !pinch.native {
      pinch=PinPinch(anchor:gestureAnchor(event,in:w),native:true)
    }
    let delta=event.magnification
    if delta.isFinite,delta != 0,let anchor=pinch.anchor {
      wheelZoom(log(max(0.01,1+delta)),at:anchor)
    }
    if event.phase.contains(.ended) || event.phase.isEmpty {pinch=PinPinch()}
  }
  private func readContacts(_ event:NSEvent){
    guard let w=window,!w.ignoresMouseEvents,dragStart==nil,!pinch.native else{return}
    let fingers=event.touches(matching:.touching,in:self).filter{$0.type == .indirect}
    guard fingers.count==2,let a=fingers.first,let b=fingers.dropFirst().first else{pinch=PinPinch();return}
    let x=(a.normalizedPosition.x-b.normalizedPosition.x)*a.deviceSize.width
    let y=(a.normalizedPosition.y-b.normalizedPosition.y)*a.deviceSize.height
    if pinch.anchor==nil {pinch.anchor=gestureAnchor(event,in:w)}
    if let delta=pinch.delta(distance:hypot(x,y)),let anchor=pinch.anchor {
      wheelZoom(delta,at:anchor)
    }
  }
  override func touchesBegan(with event:NSEvent){readContacts(event)}
  override func touchesMoved(with event:NSEvent){readContacts(event)}
  override func touchesEnded(with event:NSEvent){pinch=PinPinch()}
  override func touchesCancelled(with event:NSEvent){pinch=PinPinch()}

  // Route a pin locally. No system drag pasteboard, temporary file or global monitor.
  override func mouseDragged(with event:NSEvent){
    guard let w=window,let start=dragStart,let frame=initialFrame else{return}
    let p=w.convertPoint(toScreen:event.locationInWindow)
    if dragAlpha==nil && hypot(p.x-start.x,p.y-start.y)<4 {return}
    if dragAlpha==nil {dragAlpha=w.alphaValue}
    let target=host?.comparison?.dropSide(at:p)
    host?.comparison?.highlight(target)
    w.alphaValue=target==nil ? (dragAlpha ?? 1):min(0.25,dragAlpha ?? 1)
    w.setFrameOrigin(frame.origin.plus(p.x-start.x,p.y-start.y))
  }
  override func mouseUp(with event:NSEvent){
    guard let w=window,dragStart != nil else{return}
    endDrag(cancel:false,at:w.convertPoint(toScreen:event.locationInWindow))
  }
  func endDrag(cancel:Bool,at p:NSPoint = .zero){
    guard let pin=window as? SnapPanel,let start=initialFrame else{return}
    let panel=host?.comparison
    panel?.highlight(nil)
    let moved=dragAlpha != nil
    if let alpha=dragAlpha {pin.alphaValue=alpha}
    dragAlpha=nil;dragStart=nil;initialFrame=nil
    if cancel {pin.setFrame(start,display:true);return}
    if moved,let panel,let slot=panel.dropSide(at:p){
      pin.setFrame(start,display:true)
      panel.accept(pin,at:slot)
    }else if !moved && isCandidate {panel?.accept(pin,at:1)}
  }
}
