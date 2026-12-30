import AppKit

func snapPanel(_ frame:NSRect, view:NSView, floating:Bool=false) -> SnapPanel {
  let p=SnapPanel(contentRect:frame,styleMask:floating ? [.nonactivatingPanel,.borderless]:[.borderless],backing:.buffered,defer:false)
  p.isOpaque=false;p.backgroundColor = .clear;p.hidesOnDeactivate=false;p.isReleasedWhenClosed=false
  p.level = floating ? .floating:NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.screenSaverWindow)))
  p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
  p.isMovableByWindowBackground=false;p.animationBehavior = .none
  p.acceptsMouseMovedEvents=true;p.hasShadow=floating
  p.contentView=view;p.setFrame(frame,display:false)
  return p
}

extension Delegate {
  var quickEditor:QuickView? {overlay?.contentView as? QuickView}
  var pointerScreen:NSScreen? {NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main}
  @discardableResult func pinImage(_ image:CGImage,in rect:NSRect) -> SnapPanel {
    let view=PinSurface(image:image,size:rect.size)
    let pin=snapPanel(rect,view:view,floating:true)
    view.host=self
    view.willReplace = { [weak self,weak pin] in
      if let pin {self?.comparison?.dismissIfUsing(pin)}
    }
    view.request = { [weak self,weak pin] action in
      guard let self,let pin else{return}
      self.actOnPin(pin,action)
    }
    view.close = {[weak self,weak pin] in
      guard let self,let pin else{return}
      if self.comparison?.needsSecond==false {self.comparison?.dismissIfUsing(pin)}
      pin.orderOut(nil)
      self.pins.removeAll{$0===pin}
      self.hiddenPins = !self.pins.isEmpty && !self.pins.contains(where:{$0.isVisible})
      self.comparison?.updatePins();self.updateStatus()
    }
    pins.append(pin);hiddenPins=false;pin.orderFrontRegardless()
    comparison?.updatePins();updateStatus()
    return pin
  }
  func togglePins(){
    guard !pins.isEmpty else{pulse("当前没有贴图");return}
    hiddenPins.toggle()
    if !hiddenPins {unlockPins()}
    for p in pins {
      if hiddenPins {(p.contentView as? PinSurface)?.hideControls();p.orderOut(nil)} else {p.orderFrontRegardless()}
    }
    comparison?.updatePins();updateStatus()
  }
  func closePins() {
    if let panel=comparison,!panel.needsSecond,pins.contains(where:panel.uses) {panel.close()}
    for p in pins {(p.contentView as? PinSurface)?.hideControls();p.orderOut(nil)}
    pins.removeAll();hiddenPins=false;activeClipboardCount=nil;activeClipboardPin=nil
    comparison?.updatePins();updateStatus()
  }
  func pinClipboard() {
    guard !busy,let v=pointerScreen?.visibleFrame else{return}
    // One explicit paste. No background monitoring and no network lookups.
    let source:NSPasteboard
    if testing {
      guard let testBoard else{return}
      source=testBoard
    }else {source = .general}
    let version=source.changeCount
    if let pin=activeClipboardPin,activeClipboardCount==version,pins.contains(where:{$0===pin}) {
      if pin.isVisible {(pin.contentView as? PinSurface)?.hideControls();pin.orderOut(nil)} else {pin.ignoresMouseEvents=false;pin.orderFrontRegardless()}
      hiddenPins = !pins.contains(where:{$0.isVisible})
      comparison?.updatePins();updateStatus();return
    }
    let types=source.types ?? []
    let protectedTypes=["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","com.agilebits.onepassword"]
    guard !types.contains(where:{protectedTypes.contains($0.rawValue)}) else {
      pulse("为保护隐私，不贴出标记为敏感或临时的内容。",error:true);return
    }
    var image:CGImage?,cardSize:NSSize?,text:String?
    for kind in [NSPasteboard.PasteboardType.png,.tiff] {
      if let d=source.data(forType:kind),let cg=validatedImage(d) {image=cg;break}
    }
    if image==nil,let urlText=source.string(forType:.fileURL),
       let url=URL(string:urlText),url.isFileURL,(url.host ?? "").isEmpty,
       ["png","jpg","jpeg","tif","tiff","webp","heic"].contains(url.pathExtension.lowercased()),
       let attrs=try? url.resourceValues(forKeys:[.isRegularFileKey,.volumeIsLocalKey,.fileSizeKey]),
       attrs.isRegularFile==true,attrs.volumeIsLocal==true,(attrs.fileSize ?? Int.max)<120_000_000,
       let d=try? Data(contentsOf:url,options:.mappedIfSafe) {image=validatedImage(d)}
    if image==nil,!types.contains(.fileURL),let plain=source.string(forType:.string) {
      let dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
      if let card=PinCard.draw(plain,dark:dark) {
        image=card.0;cardSize=card.1;text=plain
      }else{pulse("文字过长或为空，请选择一小段再贴出。",error:true);return}
    }
    guard let cg=image,version==source.changeCount else{pulse("请先复制图片、文字或十六进制色值。",error:true);return}
    activeClipboardCount=version
    activeClipboardPin=showClipboardPin(cg,text:text,cardSize:cardSize,visible:v,center:NSEvent.mouseLocation)
  }
  // History already holds the original bytes. Never restore them to the system
  // pasteboard just to create a pin, or change the live clipboard toggle.
  func pinHistory(_ item:ClipItem,from panel:HistoryPanel){
    guard !busy,panel===historyPanel,clips.enabled,let v=(panel.screen ?? pointerScreen)?.visibleFrame else{return}
    let image:CGImage
    var cardSize:NSSize?,text:String?
    if item.image {
      guard let full=validatedImage(item.data) else{pulse("图片无法贴出",error:true);return}
      image=full
    }else{
      let value=String(decoding:item.data,as:UTF8.self)
      let dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
      guard let card=PinCard.draw(value,dark:dark) else{pulse("文字过长，无法完整贴出。请点卡片复制。",error:true);return}
      image=card.0;cardSize=card.1;text=value
    }
    let pointer=NSEvent.mouseLocation
    let x=panel.frame.contains(pointer) ? pointer.x:panel.frame.midX
    let center=NSPoint(x:x,y:max(v.midY,panel.frame.minY-40))
    panel.fold()
    _=showClipboardPin(image,text:text,cardSize:cardSize,visible:v,center:center)
  }
  private func showClipboardPin(_ cg:CGImage,text:String?,cardSize:NSSize?,visible v:NSRect,center p:NSPoint)->SnapPanel{
    let w=cardSize?.width ?? CGFloat(cg.width),h=cardSize?.height ?? CGFloat(cg.height)
    let k=min(1,min(v.width*0.44/w,v.height*0.56/h))
    let size=NSSize(width:max(1,round(w*k)),height:max(1,round(h*k)))
    let x=max(v.minX,min(v.maxX-size.width,p.x-size.width*0.5))
    let y=max(v.minY,min(v.maxY-size.height,p.y-size.height*0.5))
    let panel=pinImage(cg,in:NSRect(origin:.init(x:round(x),y:round(y)),size:size))
    (panel.contentView as? PinSurface)?.originalText=text
    return panel
  }
  func closeTray() {
    trayGeneration+=1;stickyTrayConfirmation=false
    tray?.orderOut(nil);tray=nil;trayStatus=nil;updateStatus()
  }
  func scheduleTrayClose(seconds:TimeInterval=4) {
    let generation=trayGeneration
    DispatchQueue.main.asyncAfter(deadline:.now()+seconds) { [weak self] in
      guard let self,let panel=self.tray,self.trayGeneration==generation else{return}
      if panel.frame.contains(NSEvent.mouseLocation) {self.scheduleTrayClose(seconds:1.2)}
      else {self.closeTray()}
    }
  }
  func launcher() {
    let previous=tray?.frame
    closeTray()
    guard let screen=pointerScreen else{return}
    let bar=SnapStrip(frame:.zero)
    let drag=SnapGrip(frame:.init(x:0,y:0,width:16,height:30))
    drag.toolTip="拖动浮条"
    drag.travel = { [weak self] x,y in
      guard let p=self?.tray else {return}
      p.setFrameOrigin(p.frame.origin.plus(x,-y))
    }
    bar.add(drag)
    let title=snapLabel("拾图 AI",13,.medium)
    title.frame=NSRect(x:0,y:0,width:63,height:19)
    title.alignment = .center;bar.add(title,pad:4);trayStatus=title
    let shot=SnapButton("viewfinder","框选截图"+(shortcuts.label(.area).map{"  "+$0} ?? ""),width:163,help:captureHint){ [weak self] in self?.capture("area") }
    shot.prominent=true;bar.add(shot)
    bar.add(SnapButton("text.bubble","批注",width:70,help:"打开批注"){[weak self] in self?.showNotes()})
    bar.divide()
    bar.add(SnapButton("book",help:"练习原屏标注"){[weak self] in self?.startPractice()})
    bar.add(SnapButton("gearshape",help:"设置"){[weak self] in self?.handle("preferences")})
    bar.add(SnapButton("xmark",help:"收起浮条，仍可使用菜单栏与快捷键"){[weak self] in self?.closeTray()})
    let visible=screen.visibleFrame
    let point=NSPoint(x:round(visible.midX-bar.frame.width/2),y:visible.maxY-84)
    let origin=previous.map{old in NSPoint(x:max(visible.minX,min(visible.maxX-bar.frame.width,old.midX-bar.frame.width/2)),y:max(visible.minY,min(visible.maxY-bar.frame.height,old.minY)))} ?? point
    let p=snapPanel(NSRect(origin:origin,size:bar.frame.size),view:bar,floating:true)
    tray=p;p.orderFrontRegardless()
    updateStatus();scheduleTrayClose()
  }
  func installOverlay(_ shot:ScreenStill,frame:NSRect,tutorial:Bool,windows:[NSRect]=[],type:String="area") {
    let editor=QuickView(shot,tutorial:tutorial,hints:preferences.hints,toolbar:preferences.captureBar)
    editor.candidates=windows
    editor.annotateOnPick = type=="describe"
    editor.comparing = type=="comparison"
    editor.referenceOnly = type=="noteReference" || editor.comparing
    editor.previousRegion=activeDisplay.flatMap{preferredRegions[$0]}
    if !tutorial && !testing && !windows.isEmpty {
      editor.autoTarget = true
      let p=NSEvent.mouseLocation
      editor.hover=NSPoint(x:p.x-frame.minX,y:frame.maxY-p.y)
      editor.currentWindow=windows.first(where:{$0.contains(editor.hover)}) ?? .zero
    }
    if type=="picker" {
      editor.autoTarget=false
      editor.tool = .eyedropper
      let p=NSEvent.mouseLocation
      editor.pointLens(at:.init(x:p.x-frame.minX,y:frame.maxY-p.y))
    }
    if type=="window" {
      editor.modeWindows=true
      let p=NSEvent.mouseLocation, q=NSPoint(x:p.x-frame.minX,y:frame.maxY-p.y)
      editor.currentWindow=windows.first(where:{$0.contains(q)}) ?? shot.bounds
    }
    if type=="full" || type=="cursor" {
      editor.selection=shot.bounds
      editor.settledSelection()
    } else {editor.refresh()}
    let p=snapPanel(frame,view:editor)
    if tutorial || testing {
      p.level = .floating;p.hasShadow=true
      editor.layer?.cornerRadius=15;editor.layer?.masksToBounds=true
    }
    if !tutorial && editor.hints && editor.selection.isEmpty {
      DispatchQueue.main.asyncAfter(deadline:.now()+1.8) { [weak editor] in
        guard let editor,!editor.hidePrompt else{return}
        editor.hidePrompt=true;editor.needsDisplay=true
      }
    }
    editor.done = { [weak self] action in self?.handleQuick(action) }
    overlay=p;busy=true
    NSApp.activate(ignoringOtherApps:true)
    p.makeKeyAndOrderFront(nil);p.makeFirstResponder(editor)
  }
  func startPractice() {
    guard !busy,let screen=pointerScreen else{return}
    let v=screen.visibleFrame
    let size=NSSize(width:min(880,v.width-24),height:min(580,v.height-24))
    guard let data=try? Data(contentsOf:root.appendingPathComponent("Lake.png")),let cg=validatedImage(data),
          let shot=trainingPicture(size,lake:cg) else {pulse("练习图片不可用",error:true);return}
    closeTray();dismissFeedback()
    installOverlay(shot,frame:NSRect(x:round(v.midX-size.width/2),y:round(v.midY-size.height/2),width:size.width,height:size.height),tutorial:true)
  }
}
