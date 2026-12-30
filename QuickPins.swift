import AppKit

enum PinAction:Int {
  case edit,annotate,compare,copy,save,passThrough,copyText
  case actual,half,solid,mini,cw,ccw,horizontal,vertical,close
}

// Only flattened, selected pixels survive capture. Neither edit nor scale
// needs access to the display or any part of the discarded screen.
final class PinSurface:NSView {
  private(set) var source:CGImage
  private(set) var image:NSImage
  var originalText:String?
  var close:(()->Void)?
  var request:((PinAction)->Void)?
  var willReplace:(()->Void)?
  weak var host:Delegate?
  var controls:SnapPanel?
  var hideWork:DispatchWorkItem?,scaleWork:DispatchWorkItem?
  var scaleVisible=false
  var dragStart:NSPoint?,initialFrame:NSRect?,dragAlpha:CGFloat?
  var scale:CGFloat=1
  var pinch=PinPinch()
  var beforeMini:CGFloat?
  override var acceptsFirstResponder: Bool {true}
  init(image:CGImage,size:NSSize) {
    source=image
    self.image=NSImage(cgImage:image,size:size)
    super.init(frame:NSRect(origin:.zero,size:size))
    allowedTouchTypes.insert(.indirect)
    addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil))
    let menu=NSMenu()
    func row(_ tag:PinAction,_ title:String,_ symbol:String,_ key:String="",_ mods:NSEvent.ModifierFlags=[]) {
      let item=menu.addItem(withTitle:title,action:#selector(pinAction(_:)),keyEquivalent:key)
      item.keyEquivalentModifierMask=mods
      item.target=self;item.tag=tag.rawValue
      item.image=SnapIcon.image(symbol)
    }
    row(.edit,"再次标注","pencil.tip","e")
    row(.annotate,"批注","text.bubble","g")
    row(.compare,"对比贴图","rectangle.split.3x1","c")
    row(.copy,"复制图片","doc.on.doc","c",[.command])
    row(.copyText,"复制原文字","text.alignleft")
    row(.save,"保存为 PNG…","square.and.arrow.down","s",[.command])
    menu.addItem(.separator())
    row(.actual,"原始大小与透明度","arrow.counterclockwise","0")
    row(.mini,"切换缩略图","rectangle.compress.vertical")
    row(.half,"半透明","circle.lefthalf.filled")
    row(.solid,"不透明","circle.fill")
    row(.passThrough,"鼠标穿透","cursorarrow.rays")
    menu.addItem(.separator())
    row(.cw,"顺时针旋转","rotate.right","1")
    row(.ccw,"逆时针旋转","rotate.left","2")
    row(.horizontal,"水平翻转","arrow.left.and.right.righttriangle.left.righttriangle.right","3")
    row(.vertical,"垂直翻转","arrow.up.and.down.righttriangle.up.righttriangle.down","4")
    menu.addItem(.separator())
    row(.close,"关闭贴图","xmark","w",[.command])
    self.menu=menu;setAccessibilityLabel("置顶贴图")
  }
  required init?(coder:NSCoder) {fatalError()}
  override func menu(for event:NSEvent)->NSMenu? {
    hideControls()
    menu?.item(withTag:PinAction.copyText.rawValue)?.isHidden=originalText==nil
    return menu
  }
  override func draw(_ dirty:NSRect) {
    image.draw(in:bounds,from:.zero,operation:.copy,fraction:1)
    NSColor.black.withAlphaComponent(0.16).setStroke()
    NSBezierPath(rect:bounds.insetBy(dx:0.5,dy:0.5)).stroke()
    if isCandidate {
      NSColor.snapBlue.setStroke()
      let path=NSBezierPath(rect:bounds.insetBy(dx:1.5,dy:1.5));path.lineWidth=3;path.stroke()
    }
    if scaleVisible {drawScale()}
  }
  func replace(_ cg:CGImage,swap:Bool=false) {
    willReplace?()
    let size=swap ? NSSize(width:image.size.height,height:image.size.width):image.size
    source=cg;image=NSImage(cgImage:cg,size:size);needsDisplay=true
    if swap {zoom(scale)}
  }
  func transform(_ action:PinAction) {
    let rotate=action == .cw || action == .ccw
    let w=rotate ? source.height:source.width,h=rotate ? source.width:source.height
    guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
      space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
    ctx.interpolationQuality = .none
    ctx.translateBy(x:CGFloat(w)/2,y:CGFloat(h)/2)
    if rotate {ctx.rotate(by:action == .cw ? -.pi/2:.pi/2)}
    else {ctx.scaleBy(x:action == .horizontal ? -1:1,y:action == .vertical ? -1:1)}
    let sw=CGFloat(source.width),sh=CGFloat(source.height)
    ctx.draw(source,in:.init(x:-sw/2,y:-sh/2,width:sw,height:sh))
    if let cg=ctx.makeImage(){replace(cg,swap:rotate)}
  }
  override func resetCursorRects() {addCursorRect(bounds,cursor:.openHand)}
  override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
  override func otherMouseDown(with event:NSEvent) {
    if event.buttonNumber==2 {apply(.actual)}
  }
  override func performKeyEquivalent(with event:NSEvent)->Bool {
    if event.modifierFlags.contains(.command) {
      switch event.charactersIgnoringModifiers?.lowercased() {
      case "w":apply(.close)
      case "c":apply(.copy)
      case "s":apply(.save)
      default:return super.performKeyEquivalent(with:event)
      }
      return true
    }
    return super.performKeyEquivalent(with:event)
  }
  override func mouseDown(with e:NSEvent) {
    guard e.clickCount < 2 else {apply(e.modifierFlags.contains(.shift) ? .mini:.close);return}
    window?.makeKey();window?.makeFirstResponder(self)
    hideControls()
    if let w=window,host?.comparison?.isVisible==true {
      dragStart=w.convertPoint(toScreen:e.locationInWindow);initialFrame=w.frame
    }else{window?.performDrag(with:e)}
  }
  func zoom(_ factor:CGFloat,at focus:NSPoint?=nil) {
    guard let w=window,let screen=w.screen ?? NSScreen.main else{return}
    let v=screen.visibleFrame
    let lower=min(0.5,max(0.035,48/max(image.size.width,image.size.height)))
    scale=min(max(lower,factor),min(v.width/image.size.width,v.height/image.size.height))
    let size=NSSize(width:max(1,round(scale*image.size.width)),height:max(1,round(scale*image.size.height)))
    let old=w.frame,point=focus ?? NSPoint(x:old.midX,y:old.midY)
    let x=point.x-(point.x-old.minX)*size.width/max(1,old.width)
    let y=point.y-(point.y-old.minY)*size.height/max(1,old.height)
    let origin=NSPoint(x:min(v.maxX-size.width,max(v.minX,x)),y:min(v.maxY-size.height,max(v.minY,y)))
    w.setFrame(.init(origin:origin,size:size),display:true)
    positionControls()
  }
  func opacity(_ value:CGFloat){window?.alphaValue=min(1,max(0.15,value))}
  @objc func pinAction(_ item:NSMenuItem) {
    if let tag=PinAction(rawValue:item.tag) {apply(tag)}
  }
  func apply(_ action:PinAction) {
    hideControls()
    switch action {
    case .actual:beforeMini=nil;zoom(1);opacity(1)
    case .half:opacity(0.5)
    case .solid:opacity(1)
    case .mini:
      if let previous=beforeMini {beforeMini=nil;zoom(previous)}
      else {beforeMini=scale;zoom(min(scale,126/max(image.size.width,image.size.height)))}
    case .cw,.ccw,.horizontal,.vertical:transform(action)
    case .close:close?()
    default:request?(action)
    }
  }
  override func scrollWheel(with event:NSEvent) {
    guard event.momentumPhase.isEmpty,event.scrollingDeltaY != 0,let w=window,
          !w.ignoresMouseEvents,dragStart==nil else{return}
    if event.hasPreciseScrollingDeltas && pinch.active {return}
    let precise=event.hasPreciseScrollingDeltas
    let d=event.scrollingDeltaY*(precise ? 0.004:0.095)
    if !event.modifierFlags.intersection([.option,.command,.control]).isEmpty {opacity(w.alphaValue+d)}
    else {
      let direction:CGFloat = !precise && event.isDirectionInvertedFromDevice ? -1:1
      wheelZoom(d*direction,at:gestureAnchor(event,in:w))
    }
  }
  override func cancelOperation(_ sender:Any?) {if dragStart != nil {endDrag(cancel:true)}else{close?()}}
  override func keyDown(with e:NSEvent) {
    if e.keyCode==53 {cancelOperation(nil);return}
    if [123,124,125,126].contains(e.keyCode),let w=window {
      let dx:CGFloat=e.keyCode==123 ? -1:e.keyCode==124 ? 1:0,dy:CGFloat=e.keyCode==125 ? -1:e.keyCode==126 ? 1:0
      let step:CGFloat=(e.modifierFlags.contains(.shift) ? 10:1)/max(1,w.backingScaleFactor)
      w.setFrameOrigin(w.frame.origin.plus(step*dx,step*dy));return
    }
    let key=e.charactersIgnoringModifiers?.lowercased() ?? ""
    if key=="c",e.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty {
      if !e.isARepeat {apply(.compare)}
    }else if let a=["e":PinAction.edit,"g":.annotate,"0":.actual,"1":.cw,"2":.ccw,"3":.horizontal,"4":.vertical][key] {
      if !e.isARepeat {apply(a)}
    }else if key==" " {opacity((window?.alphaValue ?? 1)>0.8 ? 0.5:1)}
    else if ["+","-","="].contains(key) {
      let more=key != "-"
      if e.modifierFlags.contains(.option) || e.modifierFlags.contains(.command) {opacity((window?.alphaValue ?? 1)+(more ? 0.1:-0.1))}
      else {beforeMini=nil;zoom(scale*(more ? 1.1:1/1.1))}
    }else{super.keyDown(with:e)}
  }
}

extension Delegate {
  var hasPassThrough:Bool {pins.contains(where:{$0.ignoresMouseEvents})}
  func unlockPins(){
    for pin in pins {pin.ignoresMouseEvents=false}
    updateStatus()
  }
  func actOnPin(_ pin:SnapPanel,_ action:PinAction) {
    guard !busy,let surface=pin.contentView as? PinSurface else{return}
    switch action {
    case .compare:comparePin(pin)
    case .edit,.annotate:editPin(pin,annotate:action == .annotate)
    case .copy,.copyText:
      let board:NSPasteboard
      if testing {guard let testBoard else{return};board=testBoard}
      else {board = .general}
      if action == .copyText,let text=surface.originalText {
        board.clearContents()
        if board.setString(text,forType:.string){pulse();return}
      } else if let d=png(surface.source),copyPNG(d,to:board){pulse();return}
      pulse("未能复制贴图",error:true)
    case .save:
      guard !testing,let d=png(surface.source) else{return}
      let p=NSSavePanel()
      p.allowedContentTypes=[.png];p.nameFieldStringValue="拾图-贴图-"+stamp()+".png"
      NSApp.activate(ignoringOtherApps:true)
      if p.runModal() == .OK,let url=p.url {
        do {try d.write(to:url,options:.atomic);pulse()}
        catch {pulse("贴图保存失败，请更换位置。",error:true)}
      }
    case .passThrough:
      pin.ignoresMouseEvents=true;updateStatus()
      pulse("已穿透 · 右击菜单栏的拾图图标可恢复鼠标操作",duration:2.4)
    default:break
    }
  }
  func editPin(_ pin:SnapPanel,annotate:Bool=false) {
    guard !busy,let surface=pin.contentView as? PinSurface,let v=pin.screen?.visibleFrame ?? pointerScreen?.visibleFrame,
          pins.contains(where:{$0===pin}) else{return}
    comparison?.dismissIfUsing(pin)
    let f=pin.frame
    let k=min((v.width-28)/f.width,(v.height-202)/f.height,max(1,180/max(f.size.width,f.size.height)))
    guard k>0 else{return}
    let size=NSSize(width:max(1,round(f.width*k)),height:max(1,round(f.height*k)))
    // This panel fits only the sticker and its tools. The rest of the desktop
    // remains visible, and the editor has no pixels from behind the sticker.
    let width=min(v.width,max(700,size.width+(annotate ? 355:28))),height=min(v.height,max(annotate ? 465:0,size.height+202))
    let above=f.minY-v.minY<150
    let x=min(v.maxX-width,max(v.minX,round(f.midX-width/2)))
    let y=min(v.maxY-height,max(v.minY,round(f.midY-size.height/2-(above ? 47:151))))
    let offX=max(8,min(width-size.width-8,round(f.midX-size.width/2-x)))
    let offY=height-size.height-(above ? 47:151)
    let shot=ScreenStill(pixels:surface.source,size:size,origin:.init(x:offX,y:offY))
    let canvas=NSSize(width:width,height:height)
    let e=QuickView(shot,tutorial:false,hints:preferences.hints,toolbar:preferences.captureBar,pinCanvas:canvas)
    e.done={[weak self] action in self?.handleQuick(action)}
    let panel=snapPanel(.init(x:x,y:y,width:width,height:height),view:e)
    panel.level = .popUpMenu
    closeTray();dismissFeedback()
    if !testing,let front=NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != ProcessInfo.processInfo.processIdentifier {previousApp=front}
    editingPin=pin;pin.orderOut(nil);overlay=panel;busy=true
    NSApp.activate(ignoringOtherApps:true)
    panel.makeKeyAndOrderFront(nil);panel.makeFirstResponder(e)
    if annotate {beginNotes(e)}
  }
}
