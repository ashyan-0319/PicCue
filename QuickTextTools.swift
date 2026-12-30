import AppKit

extension QuickView {
  var editingCaption:Bool { !caption.isHidden && textOrigin != nil }
  var selectedText:Int? {
    guard let i=selectedMark,marks.indices.contains(i),marks[i].kind == .text else{return nil}
    return i
  }
  var hasTextTools:Bool {editingCaption || tool == .text || selectedText != nil}
  var captionLimit:CGFloat {
    max(1,floor(selection.width-captionStyle.inset.width*2-captionStyle.tail))
  }
  func syncUndo(){
    undo.isEnabled = editingCaption ? (!caption.hasMarkedText() && caption.undoManager?.canUndo==true):!past.isEmpty
    undo.hint=editingCaption ? "撤销文字编辑　⌘Z":"撤销　⌘Z"
    undo.setAccessibilityLabel(undo.hint)
    undo.needsDisplay=true
  }
  func initTextTools(){
    caption.host=self
    fontButton.run={[weak self] in self?.openFontMenu()}
    sizeTextButton.run={[weak self] in self?.openSizeMenu()}
    boldButton.run={[weak self] in self?.editCaptionStyle{$0.bold.toggle()}}
    italicButton.run={[weak self] in self?.editCaptionStyle{$0.italic.toggle()}}
    outlineButton.run={[weak self] in self?.editCaptionStyle{$0.outline.toggle()}}
    textTools.compact=true
    textTools.add(boldButton);textTools.add(italicButton);textTools.add(outlineButton)
    textTools.divide()
    textTools.add(fontButton)
    textTools.add(SnapButton("minus",help:"减小字号　⌘−"){[weak self] in self?.scaleCaption(-1)})
    textTools.add(sizeTextButton)
    textTools.add(SnapButton("plus",help:"增大字号　⌘+"){[weak self] in self?.scaleCaption(1)})
    textTools.divide()
    for ink in [NSColor.snapRed,NSColor.systemOrange,NSColor.systemYellow,NSColor.systemGreen,NSColor.snapBlue,NSColor.systemPurple,NSColor.white,NSColor.black] {
      let b=SnapButton(width:26,help:"文字颜色 "+ink.hexRGB){[weak self] in self?.changeTextColor(ink)}
      b.dot=ink
      textTools.add(b,pad:0)
    }
    syncTextTools()
  }
  func syncTextTools(){
    boldButton.selected=captionStyle.bold
    italicButton.selected=captionStyle.italic
    outlineButton.selected=captionStyle.outline
    let title=captionStyle.title
    let font=NSFont.systemFont(ofSize:13,weight:.medium)
    var shortened=title
    while !shortened.isEmpty && (shortened as NSString).size(withAttributes:[.font:font]).width>fontButton.frame.width-44 {shortened.removeLast()}
    fontButton.caption=shortened==title ? title:shortened+"…"
    fontButton.hint=title+" · 选择字体";fontButton.setAccessibilityLabel("字体 "+title)
    sizeTextButton.caption=String(Int(captionStyle.size))
    sizeTextButton.setAccessibilityLabel("字号 "+sizeTextButton.caption+" 点")
    for case let b as SnapButton in textTools.subviews {
      if let d=b.dot {b.selected=d.hexRGB==tone.hexRGB}
      if b.dot != nil || b===boldButton || b===italicButton || b===outlineButton {
        b.setAccessibilityValue(b.selected ? "已选":"未选")
      }
    }
  }
  func captionMenu(_ menu:NSMenu,under button:NSButton) {
    guard let panel=window as? SnapPanel,!caption.hasMarkedText() else{return}
    let level=panel.level
    if level.rawValue>NSWindow.Level.floating.rawValue {panel.level = .floating}
    defer {
      if !editingCaption {panel.level=level}
      else {window?.makeFirstResponder(caption)}
    }
    menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.height+3),in:button)
  }
  func openSizeMenu(){
    let menu=NSMenu(title:"字号")
    let sizes=Set([10,12,14,16,18,20,22,24,28,32,36,40,48,56,64,72,84,96,Int(captionStyle.size)])
    for s in sizes.sorted() {
      let m=menu.addItem(withTitle:String(s)+" pt",action:#selector(pickCaptionSize(_:)),keyEquivalent:"")
      m.tag=s;m.target=self;m.state=CGFloat(s)==captionStyle.size ? .on:.off
    }
    captionMenu(menu,under:sizeTextButton)
  }
  @objc private func pickCaptionSize(_ m:NSMenuItem) { editCaptionStyle{$0.size=CGFloat(m.tag)} }
  func openFontMenu(){
    let menu=NSMenu(title:"字体")
    func row(_ family:String,_ m:NSMenu){
      var style=captionStyle;style.family=family
      let item=m.addItem(withTitle:style.title,action:#selector(pickCaptionFont(_:)),keyEquivalent:"")
      item.representedObject=family;item.target=self
      item.state=captionStyle.family==family ? .on:.off
    }
    row("",menu);row("monospace",menu)
    let fonts=NSFontManager.shared.availableFontFamilies.filter{!$0.hasPrefix(".")}
    for name in ["PingFang SC","Songti SC","Kaiti SC","Heiti SC","Helvetica Neue","Menlo"] where fonts.contains(name) {row(name,menu)}
    menu.addItem(.separator())
    let other=NSMenu(title:"全部字体")
    for name in fonts.sorted() {row(name,other)}
    menu.setSubmenu(other,for:menu.addItem(withTitle:"全部字体",action:nil,keyEquivalent:""))
    captionMenu(menu,under:fontButton)
  }
  @objc private func pickCaptionFont(_ m:NSMenuItem){
    if let family=m.representedObject as? String {editCaptionStyle{$0.family=family}}
  }
  func scaleCaption(_ by:CGFloat){editCaptionStyle{$0.size=max(10,min(96,$0.size+by))}}
  func applyTypingStyle(_ style:CaptionStyle,ink:NSColor) {
    guard editingCaption,!caption.hasMarkedText(),style != captionStyle || ink != tone else{return}
    let old=captionStyle,oldInk=tone
    caption.breakUndoCoalescing()
    caption.undoManager?.registerUndo(withTarget:caption){field in
      field.host?.applyTypingStyle(old,ink:oldInk)
    }
    captionStyle=style;tone=ink;colors.dot=ink
    caption.format(style,ink:ink)
    sizeCaption();syncTextTools();syncUndo();window?.makeFirstResponder(caption)
  }
  func editCaptionStyle(_ change:(inout CaptionStyle)->Void){
    if caption.hasMarkedText() {say("请先选字");return}
    let old=captionStyle
    var next=old
    change(&next)
    guard old != next else{return}
    if editingCaption {applyTypingStyle(next,ink:tone);return}
    captionStyle=next
    if let i=selectedText {
      var m=marks[i]
      m.captionStyle=captionStyle
      m.wrapWidth=min(m.wrapWidth,captionLimit)
      let size=m.extent.size
      guard size.width<=selection.width,size.height<=selection.height else{
        captionStyle=old;say("字号太大，请先扩大选区。");return
      }
      m.a=constrainCaption(m.a,size:size)
      record();marks[i]=m
    }
    syncTextTools();needsDisplay=true
  }
  func changeTextColor(_ ink:NSColor) {
    guard !caption.hasMarkedText() else{say("请先选字");return}
    if editingCaption {applyTypingStyle(captionStyle,ink:ink);return}
    guard tone != ink else{return}
    tone=ink;colors.dot=ink
    if let i=selectedText {
      record();marks[i].color=ink
    }
    syncTextTools();needsDisplay=true
  }
  func constrainCaption(_ p:NSPoint,size:NSSize)->NSPoint {
    NSPoint(x:max(selection.minX,min(p.x,selection.maxX-size.width)),
            y:max(selection.minY,min(p.y,selection.maxY-size.height)))
  }
  func moveCaption(by delta:NSPoint) {
    guard editingCaption else{return}
    let p=constrainCaption(caption.frame.origin.plus(delta.x,delta.y),size:caption.frame.size)
    textOrigin=p;caption.setFrameOrigin(p);needsDisplay=true
    layoutBar()
    caption.inputContext?.invalidateCharacterCoordinates()
  }
  func sizeCaption(){
    guard let start=textOrigin,!caption.isHidden else{return}
    let width=min(captionLimit,textWrap)
    let layout=CaptionLayout(caption.string,style:captionStyle,ink:tone,width:width)
    captionTooLarge=layout.size.width>selection.width || layout.size.height>selection.height
    let size=NSSize(width:min(selection.width,max(32,layout.size.width)),height:min(selection.height,layout.size.height))
    let p=constrainCaption(start,size:size)
    let tc=caption.textContainer
    tc?.containerSize=NSSize(width:width,height:CGFloat.greatestFiniteMagnitude)
    caption.frame=NSRect(origin:p,size:size)
    caption.needsDisplay=true
    layoutBar()
    caption.inputContext?.invalidateCharacterCoordinates()
    needsDisplay=true
  }
  func startText(_ p:NSPoint,index:Int?=nil,caret:NSPoint?=nil){
    guard selection.width>=20,selection.height>=18 else {say("请先扩大选区，再添加文字。");return}
    textBeforeEdit=(captionStyle,tone)
    let previous=index.map{marks[$0]}
    if let previous {captionStyle=previous.captionStyle;tone=previous.color}
    swatches.isHidden=true
    status.isHidden=true;textOrigin=p;textIndex=index;selectedMark=nil
    textWrap=previous?.wrapWidth ?? captionLimit
    caption.isHidden=false
    caption.string=previous?.value ?? ""
    caption.format(captionStyle,ink:tone)
    sizeCaption();syncTextTools()
    caption.undoManager?.removeAllActions()
    window?.makeFirstResponder(caption)
    let length=(caption.string as NSString).length
    let whereToType=caret.map{caption.characterIndexForInsertion(at:caption.convert($0,from:self))} ?? length
    caption.setSelectedRange(NSRange(location:min(length,whereToType),length:0))
    refresh()
    if hints && index==nil && !hasShownTextHint {
      hasShownTextHint=true
      say("回车确认　⇧ 回车换行　拖边框移动",for:1.9)
    }
  }
  func finishText(_ cancel:Bool=false){
    guard textOrigin != nil else{return}
    if caption.hasMarkedText() && !cancel {say("请先确认候选字");return}
    let value=caption.string
    if !cancel && !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
      var m=QuickMark(kind:.text,a:caption.frame.origin,b:caption.frame.origin,color:tone,line:thickness,value:value)
      m.captionStyle=captionStyle;m.wrapWidth=min(captionLimit,textWrap)
      let size=m.extent.size
      guard size.width<=selection.width,size.height<=selection.height else {
        say("文字超出选区，请减小字号或缩短内容。");window?.makeFirstResponder(caption);return
      }
      m.a=constrainCaption(m.a,size:size)
      if let i=textIndex,marks.indices.contains(i){
        let old=marks[i]
        if old.value != m.value || old.a != m.a || old.color != tone || old.captionStyle != captionStyle || old.wrapWidth != m.wrapWidth {
          record();marks[i]=m
        }
        selectedMark=i
      }else {record();marks.append(m);selectedMark=marks.indices.last}
    }else if !cancel,let i=textIndex,marks.indices.contains(i) {
      record();marks.remove(at:i);selectedMark=nil
    }
    if cancel,let (style,ink)=textBeforeEdit {captionStyle=style;tone=ink}
    textBeforeEdit=nil;textIndex=nil;textOrigin=nil;captionTooLarge=false
    status.isHidden=true
    window?.makeFirstResponder(self)
    caption.isHidden=true;caption.string="";caption.undoManager?.removeAllActions()
    refresh()
  }
}
