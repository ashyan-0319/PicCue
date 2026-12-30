import AppKit
import WebKit

// Deliver input to this process's test windows only. No system events are posted.
private final class TrackpadSample:NSEvent {
  override var type:NSEvent.EventType {kind}
  var kind:NSEvent.EventType = .magnify
  var amount:CGFloat=0
  var point=NSPoint.zero
  var samplePhase:NSEvent.Phase = .changed
  var inertia:NSEvent.Phase = []
  var mods:NSEvent.ModifierFlags = []
  weak var target:NSWindow?
  override var window:NSWindow? {target}
  override var locationInWindow:NSPoint {point}
  override var phase:NSEvent.Phase {samplePhase}
  override var momentumPhase:NSEvent.Phase {inertia}
  override var magnification:CGFloat {amount}
  override var scrollingDeltaY:CGFloat {amount}
  override var modifierFlags:NSEvent.ModifierFlags {mods}
  override var hasPreciseScrollingDeltas:Bool {true}
}

extension Delegate {
  func runCompareChecks(){
    guard testing else{return}
    Task { @MainActor in
      do {try await checkPair();exit(0)}catch{fail("贴图对比测试失败 \(error)")}
    }
  }
  @MainActor private func checkPair() async throws {
    setTheme();menus()
    let board=NSPasteboard.withUniqueName()
    testBoard=board
    defer{board.releaseGlobally();testBoard=nil}
    let size=NSSize(width:960,height:660),crop=trainingRect(size)
    guard let data=try? Data(contentsOf:root.appendingPathComponent("Lake.png")),
          let lake=validatedImage(data),let original=trainingPicture(size,lake:lake),
          let a=original.output(crop,[]),let b=sampleDesign(size).output(crop.insetBy(dx:4,dy:4),[]) else{fail("缺少对比样图")}
    let p=pinImage(a,in:.init(x:180,y:200,width:385,height:217))
    let q=pinImage(b,in:.init(x:380,y:200,width:271,height:151))
    guard let s=p.contentView as? PinSurface else{fail("未创建贴图")}
    s.apply(.half);q.ignoresMouseEvents=true
    s.showControls()
    guard let bar=s.controls,let entry=bar.contentView?.subviews.first as? SnapButton,entry.caption=="对比" else{fail("悬停对比入口")}
    func hover(_ button:SnapButton,_ enter:Bool=true) {
      guard let win=button.window,let event=NSEvent.enterExitEvent(with:enter ? .mouseEntered:.mouseExited,location:button.convert(.zero,to:nil),modifierFlags:[],timestamp:0,windowNumber:win.windowNumber,context:nil,eventNumber:0,trackingNumber:0,userData:nil) else{fail("无法构造悬停")}
      if enter {button.mouseEntered(with:event)}else{button.mouseExited(with:event)}
    }
    guard let annotate=bar.contentView?.subviews.compactMap({$0 as? SnapButton}).first(where:{$0.glyph=="text.bubble"}) else{fail("贴图缺少批注按钮")}
    let focusBeforeHover=NSApp.keyWindow
    hover(entry);hover(entry,false);hover(annotate)
    guard bar.toolbarHints.label==nil else{fail("快速划过不应立即显示提示")}
    try await delay(420)
    guard let pinLabel=bar.toolbarHints.label,pinLabel.text=="批注 (G)",pinLabel.window?.parent===bar,
          pinLabel.window?.isVisible==true,pinLabel.window?.ignoresMouseEvents==true,
          NSApp.keyWindow===focusBeforeHover else{fail("贴图提示不可见、内容错误或抢焦点")}
    try await photo(pinLabel.window!,"pinHint")
    let anchor=NSPoint(x:p.frame.minX+77,y:p.frame.minY+86.8)
    let originalSize=p.frame
    s.wheelZoom(-0.3,at:anchor)
    guard bar.toolbarHints.label==nil,p.frame.width<originalSize.width,s.scaleVisible,s.source===a,
      abs((anchor.x-p.frame.minX)/p.frame.width-0.2)<0.005,
      abs((anchor.y-p.frame.minY)/p.frame.height-0.4)<0.005 else{fail("滚轮焦点漂移")}
    s.wheelZoom(0.3,at:anchor)
    guard p.frame.width==originalSize.width else{fail("放大恢复")}
    let old=p.frame
    guard let wheel=CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,wheel1:-1,wheel2:0,wheel3:0) else{fail("无法构造滚轮事件")}
    wheel.location=CGPoint(x:anchor.x,y:(NSScreen.screens.first?.frame.maxY ?? 0)-anchor.y)
    guard let scroll=NSEvent(cgEvent:wheel) else{fail("滚轮事件转换失败")}
    let focused=NSApp.keyWindow
    p.sendEvent(scroll)
    guard p.frame.width<old.width,NSApp.keyWindow===focused,s.source===a else{fail("未点击贴图的滚轮缩小失败")}
    s.zoom(1);p.setFrame(old,display:true)
    print("PASS 悬停滚轮不抢焦点，贴图源像素保持不变")
    let gesture=TrackpadSample()
    gesture.target=p;gesture.point=p.convertPoint(fromScreen:anchor)
    gesture.samplePhase = .began;p.sendEvent(gesture)
    gesture.samplePhase = .changed;gesture.amount = -0.2;p.sendEvent(gesture)
    guard abs(s.scale-0.8)<0.001,abs((anchor.x-p.frame.minX)/p.frame.width-0.2)<0.005,
          NSApp.keyWindow===focused,s.source===a else{fail("窗口捏合缩小或锚点错误")}
    gesture.amount=0.25;p.sendEvent(gesture)
    gesture.amount=0;gesture.samplePhase = .ended;p.sendEvent(gesture)
    guard abs(s.scale-1)<0.001,!s.pinch.active else{fail("捏合还原失败")}
    gesture.kind = .scrollWheel;gesture.samplePhase = .changed;gesture.amount = -35
    p.sendEvent(gesture)
    let beforeInertia=p.frame
    gesture.inertia = .changed;p.sendEvent(gesture)
    guard beforeInertia.width<old.width,p.frame==beforeInertia else{fail("双指滑动或惯性过滤错误")}
    gesture.inertia=[];gesture.mods = [.option];p.sendEvent(gesture)
    guard p.alphaValue<0.5,p.frame==beforeInertia else{fail("透明度快捷键错误")}
    s.opacity(0.5);s.zoom(1);p.setFrame(old,display:true)
    var fallback=PinPinch()
    guard fallback.delta(distance:100)==nil,fallback.delta(distance:101)==nil,
          let d=fallback.delta(distance:75),abs(exp(d)-0.75)<0.0001 else{fail("触点距离缩放错误")}
    fallback.native=true
    guard fallback.delta(distance:60)==nil else{fail("捏合重复计算")}
    print("PASS 窗口捏合、双指滚动、惯性、透明度和触点降级")
    guard let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:p.windowNumber,context:nil,characters:"c",charactersIgnoringModifiers:"c",isARepeat:false,keyCode:8) else{fail("没有测试按键")}
    q.orderOut(nil);entry.run?()
    guard let single=comparison,!single.capturing,single.needsSecond,single.isVisible,!busy else{fail("单张不应立即开截")}
    try await waitForImages(single)
    guard single.standardWindowButton(.miniaturizeButton)?.isEnabled==true,
          let row=statusMenu.items.first(where:{$0.representedObject as? String=="resumeComparison"}),!row.isHidden else{fail("无法收起或找回对比")}
    func shortcut(_ panel:PinComparison,_ key:String,_ code:UInt16) {
      guard let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],timestamp:0,windowNumber:panel.windowNumber,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:code),panel.performKeyEquivalent(with:event) else{fail("对比快捷键未响应 "+key)}
    }
    shortcut(single,"m",46)
    for _ in 0..<50 {if single.isMiniaturized{break};try await delay(50)}
    guard single.isMiniaturized,single.needsSecond else{fail("最小化未保留第一张")}
    try await delay(450)
    action(row)
    for _ in 0..<50 {if !single.isMiniaturized && single.isVisible{break};try await delay(50)}
    guard single.isVisible,!single.isMiniaturized,single.uses(p) else{fail("菜单未恢复原对比")}
    try await delay(450)
    captureSecond()
    guard single.capturing else{fail("主动开截失败")}
    let frame=NSRect(origin:.init(x:90,y:90),size:size)
    installOverlay(original,frame:frame,tutorial:false,type:"comparison")
    quickEditor?.cancelOne()
    guard !busy,single.isVisible,!single.capturing,single.needsSecond else{fail("取消第二次框选未返回")}
    board.clearContents();board.setData(png(b)!,forType:.png)
    board.setString("1",forType:.init("org.nspasteboard.ConcealedType"))
    shortcut(single,"v",9)
    guard single.needsSecond else{fail("不应导入敏感剪贴板")}
    board.clearContents();board.setData(png(b)!,forType:.png)
    shortcut(single,"v",9)
    guard !single.needsSecond,single.uses(p) else{fail("粘贴未接上原图")}
    try await waitForImages(single)
    board.clearContents();single.close()
    guard row.isHidden else{fail("退出后仍有入口")}
    print("PASS 最小化、菜单找回、主动框选与取消、隐私过滤、粘贴")
    dismissFeedback();q.orderFrontRegardless()
    s.keyDown(with:key)
    guard let w=comparison else{fail("未打开对比")}
    func delay(_ ms:UInt64) async throws {try await Task.sleep(nanoseconds:ms*1_000_000)}
    for _ in 0..<120 {if w.loaded{break};try await delay(65)}
    guard w.loaded else{fail("对比未加载")}
    if CommandLine.arguments.contains("--compact"){w.setContentSize(.init(width:486,height:342))}
    func check(_ body:String) async throws {
      let ok:Any?=try await withCheckedThrowingContinuation{done in
        w.web.callAsyncJavaScript(body,arguments:[:],in:nil,in:.page){done.resume(with:$0)}
      }
      guard ok as? Bool==true else{fail("对比检查失败 "+body)}
    }
    func snap(_ name:String) async throws{
      if #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"){
        try await delay(250)
        try await editorSnapshot(w).write(to:URL(fileURLWithPath:fileSystem.currentDirectoryPath).appendingPathComponent(name+".png"))
      }
    }
    try await check("return mode==='slide' && auto.ok")
    gesture.kind = .magnify;gesture.target=w;gesture.mods=[]
    gesture.point=NSPoint(x:w.web.bounds.midX,y:w.web.bounds.midY)
    gesture.amount = -0.25;w.sendEvent(gesture)
    try await check("return Math.abs(zoom-0.75)<0.001")
    gesture.amount=1;w.sendEvent(gesture)
    try await check("if(Math.abs(zoom-1.5)>0.001)return false;$('reset').click();return zoom===1")
    print("PASS 对比面板原生捏合缩小、放大与复位")
    try await check("await select('pair');return mode==='pair' && pictures[0].width!==pictures[1].width && document.querySelector('header').scrollWidth<=innerWidth")
    try await snap("pair")
    try await check("await select('slide');return mode==='slide' && auto.ok && pair.imgs.length===2")
    try await snap("slide")
    try await check("await select('diff');return mode==='diff' && parseFloat(pair.ratio)>0 && parseFloat(pair.ratio)<20")
    try await snap("diff")
    guard let copy=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],timestamp:0,windowNumber:w.windowNumber,context:nil,characters:"c",charactersIgnoringModifiers:"c",isARepeat:false,keyCode:8),w.performKeyEquivalent(with:copy) else{fail("复制快捷键")}
    for _ in 0..<80 {if board.data(forType:.png) != nil {break};try await delay(40)}
    guard let bytes=board.data(forType:.png),validatedImage(bytes) != nil else{fail("未复制")}
    guard let esc=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53) else{fail("未生成测试按键")}
    w.sendEvent(esc)
    guard comparison==nil,p.frame==old,p.alphaValue==0.5,q.ignoresMouseEvents,p.isVisible,q.isVisible else{fail("退出后贴图变化")}
    let t=pinImage(a,in:.init(x:50,y:100,width:200,height:120))
    s.apply(.compare)
    guard let chooser=comparison,chooser.needsSecond,let dragged=t.contentView as? PinSurface,dragged.isCandidate else{fail("多图未进入待选")}
    func waitForImages(_ panel:PinComparison) async throws{
      for _ in 0..<140 {if panel.loaded{return};try await delay(70)}
      fail("对比面板加载超时")
    }
    try await waitForImages(chooser)
    func photo(_ panel:NSWindow,_ name:String) async throws{
      if #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"){
        try await delay(160)
        try await editorSnapshot(panel).write(to:URL(fileURLWithPath:fileSystem.currentDirectoryPath).appendingPathComponent(name+".png"))
      }
    }
    try await photo(chooser,"choose")
    func mouse(_ type:NSEvent.EventType,_ point:NSPoint)->NSEvent {
      NSEvent.mouseEvent(with:type,location:t.convertPoint(fromScreen:point),modifierFlags:[],timestamp:0,windowNumber:t.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
    }
    let previous=t.frame,from=NSPoint(x:t.frame.midX,y:t.frame.midY)
    let left=NSPoint(x:chooser.frame.minX+160,y:chooser.frame.midY)
    let right=NSPoint(x:chooser.frame.maxX-160,y:chooser.frame.midY)
    dragged.mouseDown(with:mouse(.leftMouseDown,from))
    dragged.mouseDragged(with:mouse(.leftMouseDragged,right))
    dragged.mouseUp(with:mouse(.leftMouseUp,right))
    guard chooser.uses(t),chooser.uses(p),t.frame==previous,t.alphaValue==1 else{fail("未填入第二张")}
    try await waitForImages(chooser)
    chooser.accept(q,at:1)
    try await waitForImages(chooser)
    dragged.mouseDown(with:mouse(.leftMouseDown,from))
    dragged.mouseDragged(with:mouse(.leftMouseDragged,left))
    try await photo(chooser,"drop")
    dragged.mouseUp(with:mouse(.leftMouseUp,left))
    guard chooser.uses(t),chooser.uses(q),!chooser.uses(p),t.frame==previous else{fail("未替换左图")}
    try await waitForImages(chooser)
    dragged.mouseDown(with:mouse(.leftMouseDown,from))
    dragged.mouseDragged(with:mouse(.leftMouseDragged,right))
    dragged.cancelOperation(nil)
    guard t.frame==previous,t.isVisible,t.alphaValue==1 else{fail("取消拖动")}
    chooser.close()
    s.showControls()
    guard s.controls != nil else{fail("悬停操作条丢失")}
    try await photo(p,"hover")
    s.hideControls()
    closePins()
    installOverlay(original,frame:frame,tutorial:false)
    guard let editor=quickEditor,let editorWindow=overlay else{fail("没有选区")}
    editor.begin(at:crop.origin);editor.end(at:crop.origin.plus(crop.width,crop.height))
    guard editor.strip.frame.contains(editor.compareButton.frame.offsetBy(dx:editor.strip.frame.minX,dy:editor.strip.frame.minY)),editor.bounds.contains(editor.strip.frame),editor.compareButton.caption=="对比" else{fail("对比入口不可见")}
    try await photo(editorWindow,"crop")
    guard let closeTool=editor.strip.subviews.last as? SnapButton,let pen=editor.tools[.pen],
          [editor.strip,editor.textTools,editor.swatches].flatMap({$0.subviews}).compactMap({$0 as? SnapButton}).allSatisfy({!$0.hint.isEmpty && $0.toolTip==nil}) else{fail("工具提示缺失或重复")}
    let before=editorWindow.firstResponder
    hover(closeTool);try await delay(450)
    guard let tag=editorWindow.toolbarHints.label,tag.text=="退出截屏 (Esc)",
          tag.superview===editor,editor.bounds.contains(tag.frame),!tag.frame.intersects(editor.strip.frame),
          tag.hitTest(.zero)==nil,editorWindow.firstResponder===before else{fail("截屏提示位置、内容或焦点错误")}
    try await photo(editorWindow,"hint")
    hover(pen);hover(closeTool,false);try await delay(155)
    guard tag.superview==nil,editorWindow.toolbarHints.label?.text=="画笔 (P)" else{fail("移到相邻工具时提示错误")}
    hover(pen,false)
    guard editorWindow.toolbarHints.label==nil else{fail("移出后提示残留")}
    hover(pen);hover(pen,false);try await delay(340)
    guard editorWindow.toolbarHints.label==nil else{fail("快速划过提示残留")}
    let viewport=NSRect(x:-800,y:10,width:800,height:600)
    for y:CGFloat in [10,573] {
      for x:CGFloat in [-800,-31] {
        let btn=NSRect(x:x,y:y,width:31,height:30)
        let pos=ToolbarHints.place(.init(width:120,height:23),button:btn,strip:btn,inside:viewport)
        guard viewport.contains(pos),!btn.intersects(pos),(y==10 ? pos.minY>btn.maxY:pos.maxY<btn.minY) else{fail("靠边提示未翻转")}
      }
    }
    print("PASS 截屏与贴图提示、延迟、快捷键、相邻切换、屏幕边缘翻转、移出与缩放清理、焦点保留")
    editor.compareButton.performClick(nil)
    guard let direct=comparison,direct.needsSecond,!direct.capturing,!busy,overlay==nil else{fail("截图工具条不应自动截第二张")}
    try await waitForImages(direct)
    try await photo(direct,"pending")
    direct.sendEvent(esc)
    try await delay(700)
    guard direct.isMiniaturized,direct.needsSecond else{fail("Esc 未保留待对比图")}
    installOverlay(sampleDesign(size),frame:frame,tutorial:false)
    guard let second=quickEditor,!second.referenceOnly,!second.comparing else{fail("普通截图被接管")}
    second.begin(at:crop.origin);second.end(at:crop.origin.plus(crop.width,crop.height))
    guard direct.needsSecond else{fail("普通框选不应填入第二张")}
    second.compareButton.performClick(nil)
    guard comparison===direct,!direct.needsSecond else{fail("再次对比没有接上原图")}
    try await waitForImages(direct)
    guard !direct.needsSecond,direct.isVisible,!busy,pins.isEmpty,overlay==nil else{fail("截图对比未完成")}
    direct.close()
    startComparison(ComparisonSource(a),frame:frame)
    guard let filePair=comparison else{fail("未开始文件对比")}
    filePair.importSecond(Data())
    guard filePair.needsSecond else{fail("无效图片覆盖原图")}
    filePair.importSecond(QuickNotes.fileData(root.appendingPathComponent("Lake.png")))
    guard !filePair.needsSecond else{fail("本地文件未加入")}
    try await waitForImages(filePair)
    filePair.close()
    print("PASS 悬停入口、拖入和替换、收起后两次截图对比、本机文件导入")
    guard comparison==nil else{fail("清空贴图未关闭对比")}
    let suite="ashsnap.testing."+UUID().uuidString
    guard let store=UserDefaults(suiteName:suite) else{fail("无法创建测试域")}
    defer{store.removePersistentDomain(forName:suite)}
    let library=ReferenceTraits(store:store)
    guard library.update(["name":"颜色"])["error"] != nil,library.update(["name":"  "])["error"] != nil,
      library.update(["name":" 圆角 ","hint":"保持大小"])["id"] != nil,
      library.update(["name":"圆角"])["error"] != nil,ReferenceTraits(store:store).entries==library.entries else{fail("标签库校验或持久化失败")}
    print("PASS 两张与多张贴图、跨尺寸自动对齐、滑动、差异、复制、退出保留状态、隔离标签持久化")
  }
}
