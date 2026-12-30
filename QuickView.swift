import AppKit

enum QuickAction { case annotate, compare, reference, cancel, copy, copyImage, commitPin, ocr, save, pin, finish, start, copyColor, copySize }
struct QuickStep {
  var rect: NSRect
  var marks: [QuickMark] = []
}

final class QuickView: NSView {
  let shot: ScreenStill
  let picture: NSImage
  var selection:NSRect = .zero
  var marks = [QuickMark]()
  var past = [QuickStep](), future = [QuickStep]()
  var tool: QuickTool = .select
  var tone: NSColor = .snapRed
  var strokeAccumulator:CGFloat=0
  var revision=0
  var recognition:UUID?
  var comments:QuickNotes?
  var annotateOnPick=false,referenceOnly=false,comparing=false
  let compareButton=SnapButton("rectangle.split.3x1","对比",width:64,help:"对比截图　C")
  let extract = SnapButton("text.viewfinder",help:"提取文字　X")
  var thickness: CGFloat = 3
  var done: ((QuickAction)->Void)?
  var tutorial: Bool
  let editingSticker:Bool
  var confirmAction:QuickAction {tutorial ? .finish:(editingSticker ? .commitPin:.copy)}
  var sampleTarget = NSRect.zero
  var hints: Bool
  var autoTarget=false
  var findControls=false
  var controlMap:ControlMap?
  var previousRegion:NSRect?
  var hiddenTools=false
  var magnifying=false
  var hidePrompt=false
  var modeWindows = false
  var candidates = [NSRect]()
  var currentWindow = NSRect.zero
  var hover = NSPoint.zero
  var sampleColor: NSColor?
  var grabbed: QuickStep?
  var anchor = NSPoint.zero
  var selectedMark: Int?
  var draft: QuickMark?
  var sizing = -1
  enum Interaction { case idle, pick, move, adjust, draw, moveMark }
  var motion: Interaction = .idle
  var movedBar: NSPoint?
  var strip = SnapStrip(frame:.zero)
  var tools = [QuickTool:SnapButton]()
  let colors = SnapButton(help:"选择颜色和线宽")
  let undo = SnapButton("arrow.uturn.backward",help:"撤销　⌘Z")
  let primary = SnapButton("","复制",width:57,help:"复制这一张，返回原应用　↩")
  let swatches = SnapStrip(frame:.zero)
  let briefToggle = SnapButton("text.bubble","批注",width:64,help:"批注　G")
  let caption=SnapCaption()
  var captionStyle=CaptionStyle()
  var textWrap:CGFloat=0
  var textBeforeEdit:(CaptionStyle,NSColor)?
  var captionTooLarge=false,hasShownTextHint=false
  let textTools=SnapStrip(frame:.zero)
  let boldButton=SnapButton("bold",help:"粗体　⌘B")
  let italicButton=SnapButton("italic",help:"斜体　⌘I")
  let outlineButton=SnapButton("text.outline","描边",width:64,help:"添加黑色或白色描边")
  let fontButton=SnapButton("chevron.down","系统字体",width:108,help:"选择字体")
  let sizeTextButton=SnapButton("chevron.down","18",width:49,help:"选择字号")
  let assistant = SnapSurface()
  let lessonHeader = snapLabel("",14,.semibold), lessonNote = snapLabel("",12,.regular,muted:true)
  let assist = SnapButton("","帮我框选",width:84)
  let skip = SnapButton("","跳过",width:50)
  let status = snapLabel("",13,.medium)
  let sizeButton = SnapButton("","",width:130,help:"复制选区尺寸，单位为截图像素")
  var statusWork: DispatchWorkItem?
  var textOrigin: NSPoint?
  var textIndex:Int?
  var dimensions: String {
    let p = shot.pixelRect(selection)
    return "\(Int(p.width)) × \(Int(p.height)) px"
  }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init(_ shot:ScreenStill, tutorial:Bool, hints:Bool, toolbar:[String]=CaptureBar.standard,pinCanvas:NSSize?=nil) {
    self.editingSticker=pinCanvas != nil
    self.shot=shot;self.tutorial=tutorial;self.hints=hints
    self.picture=NSImage(cgImage:shot.pixels,size:shot.size)
    super.init(frame:NSRect(origin:.zero,size:pinCanvas ?? shot.size))
    if editingSticker {selection=shot.bounds}
    wantsLayer = true
    if tutorial { sampleTarget = trainingRect(shot.size) }
    initBar(tutorial ? CaptureBar.standard:toolbar)
    let tracking = NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseMoved,.inVisibleRect,.mouseEnteredAndExited],owner:self,userInfo:nil)
    addTrackingArea(tracking)
    refresh()
  }
  required init?(coder:NSCoder) {fatalError()}
  func initBar(_ toolbar:[String]) {
    strip.compact=true;strip.corner=9
    let grip = SnapGrip(frame:.init(x:0,y:0,width:16,height:30))
    grip.toolTip = "拖动工具条"
    grip.travel = { [weak self] x,y in
      guard let self else {return}
      self.movedBar = self.strip.frame.origin.plus(x,y);self.layoutBar()
    }
    strip.add(grip)
    for t in QuickTool.allCases where t != .line && t != .ellipse {
      let (glyph,label,key)=t.help
      let b = SnapButton(glyph,help:label+"　"+key){[weak self] in
        guard let self else{return}
        self.choose(self.tool.family==t ? self.tool.alternate ?? t:t)
      }
      if t == .rect || t == .arrow {
        b.hint=t == .rect ? "矩形 (R) / 椭圆 (O)":"箭头 (A) / 直线 (L)"
        b.setAccessibilityLabel(b.hint)
      }
      tools[t]=b
    }
    colors.run = {[weak self] in self?.toggleColor()}
    undo.run = {[weak self] in self?.history(false)}
    let pin = SnapButton("pin",help:"置顶贴图　⌘T 或 F"){[weak self] in self?.perform(.pin)}
    let save = SnapButton("square.and.arrow.down",help:"保存为 PNG　⌘S"){[weak self] in self?.perform(.save)}
    if editingSticker {
      pin.glyph="doc.on.doc";pin.hint="复制图片　⌘C";pin.setAccessibilityLabel(pin.hint)
      pin.run={[weak self] in self?.perform(.copyImage)}
    }
    extract.run = {[weak self] in self?.perform(.ocr)}
    compareButton.run = {[weak self] in self?.perform(.compare)}
    briefToggle.run = {[weak self] in self?.perform(.annotate)}
    let actions=["colors":colors,"undo":undo,"pin":pin,"save":save,"ocr":extract,"compare":compareButton,"annotate":briefToggle]
    for key in toolbar {
      if tutorial && ["ocr","compare","annotate"].contains(key) || editingSticker && key=="compare" {continue}
      if let button=actions[key] ?? QuickTool(rawValue:key).flatMap({tools[$0]}) {
        button.identifier=NSUserInterfaceItemIdentifier(key)
        strip.add(button)
      }
    }
    if strip.subviews.count>1 {strip.divide()}
    if tutorial {
      primary.caption="完成"; primary.glyph="checkmark"; primary.hint="结束练习，回到原应用"
      primary.setAccessibilityLabel("完成练习")
    }
    primary.prominent = true
    primary.run = {[weak self] in if let self {self.perform(self.confirmAction)}}
    strip.add(primary)
    strip.add(SnapButton("xmark",help:tutorial ? "退出练习　Esc":(editingSticker ? "取消编辑　Esc":"退出截屏　Esc")){[weak self] in self?.perform(.cancel)})
    for c in [NSColor.snapRed,.systemOrange,.systemYellow,.systemGreen,.snapBlue,.black,.white] {
      let b=SnapButton(help:"标注颜色 "+c.hexRGB){[weak self] in
        self?.tone=c;self?.updateStyle();self?.swatches.isHidden=true
      }
      b.dot=c;swatches.add(b)
    }
    swatches.divide()
    for n in [2,3,5] {
      let b = SnapButton("",n == 2 ? "细":n == 3 ? "中":"粗",help:"线宽 \(n) 点"){[weak self] in
        self?.thickness=CGFloat(n);self?.updateStyle();self?.swatches.isHidden=true
      }
      swatches.add(b)
    }
    initTextTools()
    assistant.setFrameSize(.init(width:580,height:62))
    lessonHeader.frame = .init(x:18,y:10,width:400,height:21)
    lessonNote.frame = .init(x:18,y:33,width:400,height:18)
    assistant.addSubview(lessonHeader);assistant.addSubview(lessonNote)
    assist.setFrameOrigin(.init(x:422,y:15));assist.prominent=true
    skip.setFrameOrigin(.init(x:518,y:15))
    assist.run = {[weak self] in self?.assistLesson()}
    skip.run = {[weak self] in self?.perform(.cancel)}
    assistant.addSubview(assist);assistant.addSubview(skip)
    status.wantsLayer = true;status.layer?.cornerRadius=8;status.layer?.backgroundColor=NSColor(white:0.085,alpha:0.91).cgColor
    status.textColor = .white;status.alignment = .center
    sizeButton.run = {[weak self] in self?.perform(.copySize)}
    sizeButton.wantsLayer = true;sizeButton.layer?.cornerRadius=6;sizeButton.tint = .white
    sizeButton.layer?.backgroundColor=NSColor(white:0.07,alpha:0.88).cgColor
    for part in [sizeButton,strip,swatches,textTools,caption,assistant,status] as [NSView] {
      addSubview(part);part.isHidden=true
      (part as? SnapSurface)?.lift()
    }
    assistant.isHidden = !tutorial
  }
  func toggleColor() {
    if hasTextTools {textTools.isHidden.toggle();layoutBar();return}
    finishText();if !caption.isHidden{return}
    window?.makeFirstResponder(self)
    swatches.isHidden.toggle();refresh()
  }
  func updateStyle() {
    window?.makeFirstResponder(self)
    if let i=selectedMark,marks.indices.contains(i) {
      record()
      marks[i].color=tone;marks[i].line=thickness
    }
    refresh()
  }
  func choose(_ t:QuickTool) {
    hiddenTools=false
    finishText();guard caption.isHidden else{return}
    window?.makeFirstResponder(self)
    tool=t;selectedMark=nil;swatches.isHidden=true
    if t != .eyedropper {sampleColor=nil}
    refresh()
  }
  func say(_ message:String, for delay:TimeInterval=2.3) {
    statusWork?.cancel()
    status.stringValue=message;status.sizeToFit()
    let w=min(bounds.width-20,status.frame.width+30)
    let y:CGFloat = tutorial ? bounds.maxY-47:((strip.frame.minY<64 && !strip.isHidden) ? bounds.maxY-47:20)
    status.frame=NSRect(x:round((bounds.width-w)/2),y:y,width:w,height:29)
    status.isHidden = false
    let work=DispatchWorkItem { [weak self] in self?.status.isHidden=true }
    statusWork=work;DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
  }
  func layoutBar() {
    let w = strip.frame.width, h = strip.frame.height
    let below = selection.maxY+11
    let extra:CGFloat = (!swatches.isHidden ? swatches.frame.height+8:(!textTools.isHidden ? textTools.frame.height+8:0))
    let compactDown = bounds.height-selection.maxY >= h+extra+4 && extra>0
    let compactUp = selection.minY >= h+extra+4 && extra>0
    let y = below+h+extra <= bounds.maxY-8 ? below :
       selection.minY-h-12-extra >= 8 ? selection.minY-h-12 :
       compactDown ? selection.maxY+4 : compactUp ? selection.minY-h-4 : bounds.maxY-h-8-extra
    let x = selection.maxX-w
    let p = movedBar ?? NSPoint(x:x,y:y)
    func limit(_ num:CGFloat,_ maxValue:CGFloat) -> CGFloat { max(7,min(round(num),maxValue-7)) }
    var place = NSPoint(x:limit(p.x,bounds.width-w),y:limit(p.y,bounds.height-h))
    if editingCaption && movedBar==nil {
      let avoid=caption.frame.insetBy(dx:-6,dy:-6)
      let rect=NSRect(origin:place,size:NSSize(width:w,height:h+extra))
      if rect.intersects(avoid) {
        let top:CGFloat=tutorial ? 85:8
        if avoid.minY>top+h+extra {place.y=top}
        else if avoid.maxY<bounds.maxY-8-h-extra {place.y=bounds.maxY-8-h-extra}
      }
    }
    strip.setFrameOrigin(place)
    for view in [swatches,textTools] {
      let outward = place.y+h<=selection.minY
      let above = place.y-8-view.frame.height
      let under = place.y+h+8
      let mustFlip = under+view.frame.height > bounds.maxY-7
      let top:CGFloat
      if outward && above>=3 {top=max(3,above)}
      else if outward && place.y-4-view.frame.height>=3 {top=place.y-4-view.frame.height}
      else if !outward && place.y+h+4+view.frame.height<=bounds.maxY-3 {top=min(under,bounds.maxY-view.frame.height-4)}
      else {top=mustFlip ? above : under}
      let left = view === textTools ? place.x+w-view.frame.width : place.x+colors.frame.midX-view.frame.width/2
      view.setFrameOrigin(NSPoint(x:limit(left,bounds.width-view.frame.width),y:max(3,min(round(top),bounds.height-view.frame.height-3))))
    }
    let sizeY = selection.minY>=42 ? selection.minY-38 : selection.minY+10
    sizeButton.frame = .init(x:limit(selection.minX,bounds.width-144),y:limit(sizeY,bounds.height-25),width:144,height:25)
    if editingCaption && caption.frame.intersects(sizeButton.frame) {
      sizeButton.setFrameOrigin(.init(x:limit(selection.maxX-153,bounds.width-144),y:limit(sizeY,bounds.height-25)))
    }
    if sizeButton.frame.intersects(strip.frame.insetBy(dx:-4,dy:-4)) {
      sizeButton.setFrameOrigin(.init(x:limit(selection.minX+9,bounds.width-144),y:limit(selection.minY+9,bounds.height-25)))
    }
  }
  func refresh() {
    let present = !selection.isEmpty
    if tutorial {
      let marked = !marks.isEmpty
      lessonHeader.stringValue = !present ? "1 / 3　沿虚线拖出一个截图框" :
        !marked ? "2 / 3　再拖一次，框出要强调的地方" : "3 / 3　标好了，不用打开编辑器"
      lessonNote.stringValue = !present ? "这是内置示例，不会读取你的屏幕。" :
        !marked ? "矩形已选中。试着框住「立即预订」，按 V 可移动。" :
        "正式截图双击或回车复制，空格可以收起工具条。"
      assist.caption = !present ? "帮我框选" : !marked ? "示范画框":"开始截图"
      assist.setAccessibilityLabel(assist.caption)
      skip.caption = marked ? "结束":"跳过";skip.setAccessibilityLabel(skip.caption)
      assistant.setFrameOrigin(NSPoint(x:round((bounds.width-assistant.frame.width)/2),y:17))
    }
    strip.isHidden = hiddenTools || referenceOnly || !present || motion == .pick || motion == .adjust || motion == .move
    sizeButton.isHidden = hiddenTools || !present
    if !present {swatches.isHidden=true}
    textTools.isHidden = strip.isHidden || !hasTextTools || !swatches.isHidden
    if !textTools.isHidden {syncTextTools()}
    if present {
      sizeButton.caption=dimensions
      for (t,b) in tools {
        b.selected = t == tool.family
        if t == .arrow || t == .rect {b.glyph=(b.selected ? tool:t).help.0}
      }
      colors.dot=tone;syncUndo()
      if !tutorial {
        primary.caption=editingSticker ? "完成":"复制"
        primary.hint=editingSticker ? "更新这张贴图　↩":"复制截图　↩"
        briefToggle.selected=comments != nil
      }
      layoutBar()
    }
    window?.invalidateCursorRects(for:self);needsDisplay=true
  }
  func assistLesson() {
    if selection.isEmpty { selection=sampleTarget;settledSelection() }
    else if marks.isEmpty {
      record()
      let target=NSRect(x:sampleTarget.maxX-156,y:sampleTarget.maxY-71,width:132,height:50)
      let box=selection.insetBy(dx:3,dy:3).intersection(target)
      let frame=box.width>=16 && box.height>=12 ? box:selection.insetBy(dx:selection.width*0.2,dy:selection.height*0.2)
      choose(.rect)
      marks.append(QuickMark(kind:.rect,a:frame.origin,b:NSPoint(x:frame.maxX,y:frame.maxY),color:tone,line:thickness))
      refresh()
    } else { perform(.start) }
  }
  override func hitTest(_ point:NSPoint) -> NSView? {
    let hit=super.hitTest(point)
    return hit===status ? self:hit
  }
  override func resetCursorRects() {
    if comments != nil{return}
    addCursorRect(bounds,cursor:.crosshair)
    if !selection.isEmpty {
      if tool == .select {addCursorRect(selection,cursor:editingSticker ? .arrow:.openHand)}
      if tool == .text {addCursorRect(selection,cursor:.iBeam)}
      for (i,p) in handles.enumerated() {
        addCursorRect(NSRect(x:p.x-6,y:p.y-6,width:12,height:12),cursor:i==1||i==5 ? .resizeUpDown : i==3||i==7 ? .resizeLeftRight:.crosshair)
      }
    }
  }
}
