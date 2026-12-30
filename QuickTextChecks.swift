import AppKit

// Opt in only on a machine which already has Pinyin selected. Send events
// directly to the fixture window. Never post to the global event stream or
// change the input source. Only look at transient window order and geometry.
extension Delegate {
  @MainActor func checkPinyin(_ w:NSWindow,composing:() async throws->Bool) async throws {
    guard testing else{fail("仅可在隔离验证窗内检查输入")}
    func pause(_ ms:UInt64) async throws {try await Task.sleep(nanoseconds:ms*1_000_000)}
    if !NSApp.isActive || !w.isKeyWindow {
      NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
      try await pause(180)
    }
    func type(_ code:UInt16){
      for down in [true,false] {
        guard w.isKeyWindow,NSApp.isActive,
              let cg=CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:down) else{fail("测试窗口没有键盘焦点")}
        cg.flags=[]
        guard let e=NSEvent(cgEvent:cg) else {fail("测试按键不可用")}
        w.sendEvent(e)
      }
    }
    func panels(above:Bool=false)->Set<Int>{
      guard let info=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]] else{fail("无法核对窗口层级")}
      var found=false,result=Set<Int>()
      for entry in info {
        guard let id=entry[kCGWindowNumber as String] as? Int else{continue}
        if id==w.windowNumber {found=true;if above{break};continue}
        guard let layer=entry[kCGWindowLayer as String] as? Int,layer>w.level.rawValue,
              let box=entry[kCGWindowBounds as String] as? [String:Any],
              let h=box["Height"] as? Double,let width=box["Width"] as? Double,
              h>=16,h<=300,width>=45 else{continue}
        result.insert(id)
      }
      guard found else{fail("未找到输入测试窗口")}
      return result
    }
    try await pause(120)
    let old=panels()
    for code:UInt16 in [45,34,4,0,31] {type(code);try await pause(45)}
    try await pause(150)
    let present=panels(above:true).subtracting(old)
    guard try await composing() else{fail("未开始拼音组字，请在系统已选中文输入法时运行此专项")}
    type(49);try await pause(180)
    guard !present.subtracting(panels()).isEmpty else{fail("候选窗未显示在批注窗上方，或选字后仍未关闭")}
    guard try await !composing() else{fail("选字后组字仍未结束")}
    print("PASS Pinyin candidates appear in front of the focused editor, then close on Space")
  }
  @MainActor func checkTextTools(_ e:QuickView,_ w:SnapPanel,photo:Bool) async throws {
    guard testing else{fail("隔离验证不可用")}
    let args=CommandLine.arguments
    let dir=URL(fileURLWithPath:fileSystem.currentDirectoryPath)
    let base:NSWindow.Level=args.contains("--pin-level") ? .popUpMenu:NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.screenSaverWindow)))
    func check(_ ok:Bool,_ label:String){
      if !ok{fail("TEXT FAIL "+label)}
      print("PASS "+label)
    }
    func pause(_ ms:UInt64=100) async throws{try await Task.sleep(nanoseconds:ms*1_000_000)}
    func take(_ name:String) async throws{
      if photo,#available(macOS 14.4,*) {
        try await pause(190)
        try await editorSnapshot(w).write(to:dir.appendingPathComponent(name+".png"))
      }
    }
    func key(_ code:UInt16,_ letters:String,_ flags:NSEvent.ModifierFlags=[]){
      for down in [true,false] {
        guard let event=NSEvent.keyEvent(with:down ? .keyDown:.keyUp,location:.zero,modifierFlags:flags,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,characters:letters,
                charactersIgnoringModifiers:letters,isARepeat:false,keyCode:code) else{fail("按键不可用")}
        if down && flags.contains(.command) && w.performKeyEquivalent(with:event){return}
        w.sendEvent(event)
      }
    }
    func pointer(_ type:NSEvent.EventType,_ p:NSPoint,clicks:Int=1) {
      guard let ev=NSEvent.mouseEvent(with:type,location:e.convert(p,to:nil),modifierFlags:[],
              timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)
      else{fail("鼠标事件不可用")}
      w.sendEvent(ev)
    }
    // AppKit can decline the first click after a test window lost activation.
    // Establish focus before each fixture gesture, never re-send missed input.
    func focusFixture() async throws {
      if !NSApp.isActive || !w.isKeyWindow {
        NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
        for _ in 0..<50 {
          if w.isKeyWindow && NSApp.isActive {break}
          try await pause(35)
        }
      }
      guard w.isKeyWindow,NSApp.isActive else{fail("TEXT fixture without focus")}
    }
    let r=trainingRect(e.bounds.size)
    w.level=base
    e.hints=false;e.begin(at:r.origin);e.end(at:r.origin.plus(r.width,r.height))
    try await pause()
    check(e.selection==r && e.tool == .rect && e.tools[.rect]?.selected==true,"rectangle active before T")
    let showSteps=args.contains("--compact") && !args.contains("--notes-ime")
    if showSteps {try await take("picked")}
    key(17,"t")
    check(e.tool == .text && !e.textTools.isHidden && e.bounds.contains(e.textTools.frame) && !e.textTools.frame.intersects(e.strip.frame),"T reveals text toolbar")
    for b in (e.strip.subviews+e.textTools.subviews).compactMap({$0 as? SnapButton}) where !b.isHidden {
      if !b.glyph.isEmpty {
        guard SnapIcon.paths[b.glyph] != nil,SnapIcon.image(b.glyph)?.size==NSSize(width:16,height:16) else{fail("图标缺失 "+b.glyph)}
      }
      let center=e.convert(.init(x:b.bounds.midX,y:b.bounds.midY),from:b)
      guard b.bounds.width>=26,b.bounds.height>=26,e.hitTest(e.convert(center,to:e.superview))===b else{fail("无法点击 "+(b.toolTip ?? b.caption))}
    }
    print("PASS 16 pt Lucide artwork inside full button hit areas")
    try await take("tools")
    let t=e.caption,point=r.origin.plus(36,66)
    try await focusFixture();pointer(.mouseMoved,point)
    pointer(.leftMouseDown,point);pointer(.leftMouseUp,point)
    check(!t.drawsBackground && t.frame.width<=36 && w.firstResponder===t && w.level == .floating,"native transparent editor receives focus and clears candidate window")
    if args.contains("--notes-ime") {
      try await checkPinyin(w){t.hasMarkedText()}
      check(t.string.range(of:"[一-鿿]",options:.regularExpression) != nil && w.firstResponder===t,"space chooses Chinese without ending an annotation")
      key(36,"\r")
      check(!e.editingCaption && w.level==base && e.marks.count==1,"Return commits, restoring panel level")
      return
    }
    if showSteps {try await take("caret")}
    t.insertText("保留湖面",replacementRange:t.selectedRange())
    try await pause()
    check(e.undo.isEnabled,"undo button enables while typing")
    e.undo.performClick(nil)
    check(t.string.isEmpty && w.firstResponder===t && e.editingCaption,"toolbar undo matches text undo, stays in place")
    key(6,"z",[.command,.shift])
    check(t.string=="保留湖面","redo after toolbar undo")
    try await pause(60)
    let single=t.frame
    check(single.width>70 && single.width<120 && single.height<45,"CJK label grows to fit")
    try await take("short")
    e.boldButton.performClick(nil);try await pause(70)
    e.undo.performClick(nil)
    check(!e.captionStyle.bold && e.editingCaption && t.string=="保留湖面","undo just the most recent style")
    try await pause(75)
    key(36,"\r",[.shift])
    check(t.string=="保留湖面\n" && e.editingCaption && t.frame.height>single.height,"Shift-Return adds a real line without finishing")
    t.insertText("标题下移 8 px",replacementRange:t.selectedRange())
    try await pause()
    if showSteps {try await take("lines")}
    key(11,"b",[.command]);key(34,"i",[.command]);key(24,"=",[.command])
    check(e.captionStyle.bold && e.captionStyle.italic && e.captionStyle.size==19,"Command-B, Command-I, Command-plus")
    e.outlineButton.performClick(nil)
    let whites=e.textTools.subviews.compactMap{$0 as? SnapButton}.filter{$0.dot?.hexRGB=="#FFFFFF"}
    whites.first?.performClick(nil)
    check(e.tone.hexRGB=="#FFFFFF" && e.captionStyle.outline && w.firstResponder===t,"style buttons keep typing focus")
    e.editCaptionStyle{$0.size=24}
    t.insertText("。",replacementRange:t.selectedRange())
    try await pause()
    let current=t.textStorage?.attributes(at:(t.string as NSString).length-1,effectiveRange:nil)
    check(current?[.strokeWidth] != nil && current?[.obliqueness] != nil,"newly inserted text inherits outline and italic")
    if showSteps {try await take("before-move")}
    let before=t.frame
    let start=before.origin.plus(1,8),end=start.plus(63,18)
    try await focusFixture();pointer(.mouseMoved,start)
    check(e.hitTest(e.convert(start,to:e.superview))===t,"drag start hits native text view")
    pointer(.leftMouseDown,start);pointer(.leftMouseDragged,end);pointer(.leftMouseUp,end)
    if t.frame.origin != before.origin.plus(63,18) || w.firstResponder !== t {
      print("text drag status",before,t.frame,"focused",w.firstResponder===t,"key",w.isKeyWindow,"active",NSApp.isActive)
    }
    check(t.frame.origin==before.origin.plus(63,18) && w.firstResponder===t,"dragging just the border moves the text without losing focus")
    try await take("styled")
    let saved=t.frame,words=t.string
    key(36,"\r")
    check(e.marks.count==1 && !e.editingCaption && e.marks[0].extent==saved && e.marks[0].value==words && w.level==base,"live and committed bounds agree and normal panel level returns")
    try await take("confirmed")
    guard let output=e.shot.output(r,e.marks),let data=png(output) else {fail("出图失败")}
    if photo{try data.write(to:dir.appendingPathComponent("export.png"))}
    e.choose(.select)
    let center=NSPoint(x:saved.midX,y:saved.midY)
    try await focusFixture();pointer(.mouseMoved,center)
    pointer(.leftMouseDown,center);pointer(.leftMouseUp,center)
    check(e.selectedText==0,"first click selects an existing caption")
    pointer(.leftMouseDown,center,clicks:2);pointer(.leftMouseUp,center,clicks:2)
    check(e.editingCaption && t.string==words && e.captionStyle.outline && t.frame==saved,"double click edits existing styled text")
    check(!e.textTools.isHidden,"re-edit opens styles")
    if showSteps {try await take("reedit")}
    let prior=e.past.count
    key(36,"\r")
    check(e.past.count==prior,"unchanged re-edit does not consume undo")
    e.choose(.text)
    e.begin(at:saved.origin.plus(6,9))
    check(t.selectedRange().location<=1,"reopen places insertion point by click")
    t.insertText("取消",replacementRange:t.selectedRange())
    key(53,"\u{1b}")
    check(!e.editingCaption && e.marks[0].value==words && e.marks.count==1,"Escape restores original content")
    e.history(false)
    check(e.marks.isEmpty,"undo removes the complete insertion")
    e.history(true)
    check(e.marks.first?.captionStyle.italic==true,"redo restores all styles")
    e.choose(.text)
    e.begin(at:r.origin.plus(r.width-20,r.height-21))
    e.editCaptionStyle{$0=CaptionStyle()}
    e.changeTextColor(.snapRed)
    let long="右下角输入长句时，整行会移回选区，超过一行后自动换行，保留最后一个字。"
    t.insertText(long,replacementRange:t.selectedRange())
    try await pause()
    check(r.contains(t.frame) && t.frame.height>single.height && !e.captionTooLarge,"bottom-right wrap stays within capture")
    try await take("edge")
    e.finishText()
    check(e.marks.count==2 && e.marks.last?.value==long && r.contains(e.marks[1].extent),"all lines committed within crop")
    e.begin(at:r.origin.plus(300,40))
    t.insertText("可撤销",replacementRange:t.selectedRange())
    try await pause()
    key(6,"z",[.command])
    check(t.string.isEmpty && e.marks.count==2 && e.editingCaption,"isolated text undo")
    key(6,"z",[.command,.shift])
    check(t.string=="可撤销","isolated text redo")
    e.finishText(true)
    e.selection=NSRect(x:56,y:280,width:128,height:61);e.refresh()
    e.begin(at:e.selection.origin.plus(34,16))
    t.insertText(String(repeating:"放不下的文字",count:6),replacementRange:t.selectedRange())
    e.finishText()
    check(e.captionTooLarge && e.editingCaption && e.marks.count==2,"overflow stays editable instead of clipping export")
    e.finishText(true)
    e.selection=e.bounds;e.refresh()
    e.startText(.init(x:e.bounds.maxX-33,y:e.bounds.maxY-28))
    t.insertText("这里要能看到光标",replacementRange:t.selectedRange())
    try await pause()
    check(!e.textTools.frame.intersects(t.frame) && !e.strip.frame.intersects(t.frame),"toolbar avoids bottom edge text in full-screen selection")
    try await take("full")
    e.finishText(true)
    check(!e.editingCaption && w.level==base,"exit without losing earlier notes")
    var received=[QuickAction]()
    e.done={received.append($0)}
    e.startText(point)
    t.insertText("直接复制整张图",replacementRange:t.selectedRange())
    key(8,"c",[.command])
    check(!e.editingCaption && received==[.copy] && e.marks.last?.value=="直接复制整张图","Command-C without a text selection commits and copies the annotated screenshot")
    print("PASS native multiline screenshot editor")
  }
}
