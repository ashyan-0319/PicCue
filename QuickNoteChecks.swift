import AppKit
import WebKit

// All input is confined to our own test panel. These checks use a synthetic
// still, a unique in-memory pasteboard and currentProcess-only window snapshots.
extension Delegate {
  func runNoteTests(){
    guard testing else {return}
    DispatchQueue.main.asyncAfter(deadline:.now()+68){[weak self] in self?.fail("批注检查超时")}
    Task { @MainActor in
      do {try await self.noteChecks();exit(0)}
      catch {self.fail("批注测试失败 \(error)")}
    }
  }
  @MainActor func noteChecks() async throws {
    let args=CommandLine.arguments
    let dark=args.contains("--dark"),compact=args.contains("--compact")
    let photo=args.contains("--photo")
    let dir=URL(fileURLWithPath:fileSystem.currentDirectoryPath)
    if !args.contains("--default-theme"){preferences.theme=dark ? "dark":"light"}
    preferences.density=compact ? "compact":"regular"
    if args.contains("--large"){preferences.size="large"}
    if !args.contains("--notes-window") {preferences.annotation="inline"}
    setTheme();menus()
    let board=NSPasteboard.withUniqueName()
    testBoard=board
    defer{board.releaseGlobally();testBoard=nil}
    func check(_ ok:Bool,_ label:String){
      if !ok{fail("NOTE FAIL "+label)}
      print("PASS "+label)
    }
    func pause(_ ms:UInt64=85) async throws {try await Task.sleep(nanoseconds:ms*1_000_000)}
    func photoOf(_ w:NSWindow?,_ name:String) async throws {
      guard photo,let w,#available(macOS 14.4,*) else{return}
      if w is NoteWindow && !w.isMiniaturized && w.isVisible && !w.isKeyWindow {
        NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
      }
      try await pause(180)
      let d=try await editorSnapshot(w)
      try d.write(to:dir.appendingPathComponent(name+".png"))
    }
    func js(_ n:QuickNotes,_ body:String,_ args:[String:Any]=[:]) async throws->Any?{
      try await withCheckedThrowingContinuation{ continuation in
        n.web.callAsyncJavaScript(body,arguments:args,in:nil,in:.page){response in
          switch response {
          case .success(let v):continuation.resume(returning:v)
          case .failure(let e):continuation.resume(throwing:e)
          }
        }
      }
    }
    func verify(_ n:QuickNotes,_ expression:String,_ title:String) async throws{
      let value=try await js(n,"return !!("+expression+")")
      check(value as? Bool==true,title)
    }
    func waitFor(_ n:QuickNotes,_ expression:String,_ title:String) async throws {
      for _ in 0..<80 {
        if let value=try await js(n,"return !!("+expression+")") as? Bool,value{print("PASS "+title);return}
        try await pause(55)
      }
      let status=try await js(n,"return JSON.stringify([window.noteApp?.state(),document.hasFocus(),document.activeElement?.className,document.getElementById('toast')?.textContent,window.testEvents?.slice(-12)])")
      fail("超时 "+title+" key=\(n.web.window?.isKeyWindow==true) app=\(NSApp.isActive) "+String(describing:status))
    }
    func waitReady(_ n:QuickNotes) async throws {
      for _ in 0..<160 {if n.ready{break};try await pause(65)}
      check(n.ready,"isolated WKWebView ready")
      try await pause(160)
      _=try await js(n,"window.testEvents=[];for(const type of ['pointerdown','pointerup','pointercancel','lostpointercapture']){document.addEventListener(type,e=>testEvents.push([e.type,e.target.id,e.clientX,e.clientY]),true)}")
    }
    func key(_ w:NSWindow,_ k:UInt16,_ chars:String,_ flags:NSEvent.ModifierFlags=[]) {
      guard let e=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:k) else{fail("无效按键")}
      if flags.contains(.command) && w.performKeyEquivalent(with:e){return}
      w.sendEvent(e)
      if let up=NSEvent.keyEvent(with:.keyUp,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:k){w.sendEvent(up)}
    }
    func pointer(_ w:NSWindow,_ p:NSPoint,_ type:NSEvent.EventType){
      let q=w.contentView!.convert(p,to:nil)
      guard let e=NSEvent.mouseEvent(with:type,location:q,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1) else{fail("无效指针")}
      w.sendEvent(e)
    }
    func touch(_ w:NSWindow,_ p:NSPoint,_ end:NSPoint?=nil) async throws{
      // An app switch during separate asynchronous down/up calls can eat the
      // down event. Dispatch the entire fixture gesture in the same main turn.
      // No global mouse events. No replay if the click misses the target.
      if !w.isKeyWindow || !NSApp.isActive {
        NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
        for _ in 0..<60 {
          if NSApp.isActive && w.isKeyWindow {break}
          try await pause(35)
        }
      }
      check(w.isKeyWindow && NSApp.isActive,"gesture targets key fixture window")
      pointer(w,p,.mouseMoved)
      pointer(w,p,.leftMouseDown)
      if let end {pointer(w,end,.leftMouseDragged)}
      pointer(w,end ?? p,.leftMouseUp)
      try await pause(130)
    }
    func select(_ n:QuickNotes,_ selector:String) async throws {
      _=try await js(n,"const b=document.querySelector(sel);if(!b)throw Error(sel);b.click()",["sel":selector])
      try await pause(70)
    }
    if args.contains("--notes-sample"){
      showNotes(preview:false);guard let n=noteReview else{fail("未能打开样例")}
      try await waitReady(n)
      try await verify(n,"state.items.length===2 && state.items[0].refs.length===1 && isDemo()","sample has two comments")
      try await photoOf(n.viewer,"sample")
      handle("notesHelp")
      try await waitFor(n,"$('tips').open && $('tips').innerText.includes('参考特征')","native help opens without replacing active annotations")
      try await photoOf(n.viewer,"help")
      try await select(n,"#tips [data-close]")
      try await select(n,"#preview")
      try await verify(n,"$('out').open && $('prompt').textContent.includes('地点下移')","example preview")
      try await photoOf(n.viewer,"preview")
      try await select(n,"#send")
      try await waitFor(n,"!copyBusy","preview receipt")
      check(board.data(forType:.png) != nil,"sample reaches private clipboard")
      if let d=board.data(forType:.png),photo{try d.write(to:dir.appendingPathComponent("export.png"))}
      try await select(n,"#out [data-close]")
      guard let viewer=n.viewer,let data=try? Data(contentsOf:root.appendingPathComponent("Notes/reference.png")) else{fail("缺少内置测试图")}
      _=try await js(n,"await replaceBase(img);add(rect(.20,.25,.30,.18));return true",["img":data.base64EncodedString()])
      board.clearContents();board.setString("312123",forType:.string)
      key(viewer,9,"v",[.command])
      try await waitFor(n,"!isDemo() && state.items[0].text==='312123'","standalone user image has positional title")
      board.clearContents();board.setData(data,forType:.png)
      key(viewer,9,"v",[.command])
      try await waitFor(n,"state.items[0].refs.length===1 && !loading","attach without assigning a feature")
      key(viewer,36,"\r")
      try await waitFor(n,"state.active===-1 && state.items[0].refs.length===1","Return preserves text and optional reference")
      key(viewer,9,"v",[.command]);try await pause(175)
      try await verify(n,"state.items.length===1 && state.items[0].text==='312123' && state.items[0].refs.length===1 && $('toast').textContent.includes('先点编号')","paste without a selected note keeps original and comments")
      key(viewer,36,"\r",[.command])
      try await waitFor(n,"!copyBusy && delivered && latestCopy?.items[0]?.text==='312123'","copied standalone image remembered")
      check(lastNotes===n && !n.dirty,"standalone viewer remembered after copy")
      viewer.performClose(nil);try await pause(150)
      check(n.viewer==nil && !n.closed && noteReview==nil,"standalone viewer closes without losing copy")
      dispatchShortcut(.showBoard)
      try await waitFor(n,"$('out').open && !isDemo() && promptText().includes('312123') && !promptText().includes('只借用')","reopen standalone copy with no inferred traits")
      try await photoOf(n.viewer,"standalone")
      return
    }
    let size=NSSize(width:compact ? 790:1150,height:compact ? 531:742)
    guard let bytes=try? Data(contentsOf:root.appendingPathComponent("Lake.png")),let lake=validatedImage(bytes),
          let still=trainingPicture(size,lake:lake),let available=pointerScreen?.visibleFrame else{fail("无示例图片")}
    let useDirect = !args.contains("--notes-key") && !args.contains("--text-tools")
    var earlier:QuickNotes?
    if !useDirect && !args.contains("--text-tools") {
      showNotes(preview:false);guard let draft=noteReview else{fail("无法打开批注草稿")}
      try await waitReady(draft)
      _=try await js(draft,"const el=document.querySelector('.comment');el.value='保留这份草稿';el.dispatchEvent(new Event('input'))")
      try await pause(150)
      check(draft.dirty,"earlier draft exists")
      earlier=draft
      if args.contains("--notes-window") && !args.contains("--both-visible"){draft.minimize();try await pause(420)}
    }
    let frame=NSRect(x:round(available.midX-size.width/2),y:round(available.midY-size.height/2),width:size.width,height:size.height)
    installOverlay(still,frame:frame,tutorial:false,type:useDirect ? "describe":"area")
    guard let editor=quickEditor,let w=overlay else{fail("无原生窗口")}
    if args.contains("--text-tools") {
      try await checkTextTools(editor,w,photo:photo);return
    }
    let originalLevel:NSWindow.Level=args.contains("--pin-level") ? .popUpMenu:NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.screenSaverWindow)))
    if args.contains("--notes-ime") {w.level=originalLevel}
    let r=trainingRect(size)
    editor.hints=false
    editor.begin(at:r.origin);editor.end(at:r.origin.plus(r.width,r.height))
    if !useDirect {
      check(editor.comments==nil && !editor.strip.isHidden,"plain screenshot still native")
      try await photoOf(w,"strip")
      key(w,5,"g")
      guard let cold=editor.comments else{fail("未触发冷启动")}
      check(!cold.ready,"renderer starting")
      pointer(w,r.origin.plus(40,40),.rightMouseDown)
      check(cold.closed && editor.comments==nil && editor.selection==r && !editor.strip.isHidden,"cold right click keeps original selection")
      editor.choose(.cover);editor.begin(at:r.origin.plus(26,24));editor.end(at:r.origin.plus(135,61))
      check(editor.marks.count==1,"privacy mark committed")
      if args.contains("--notes-window"){
        editor.choose(.text);editor.begin(at:r.origin.plus(45,96))
        editor.caption.insertText("保留文字",replacementRange:editor.caption.selectedRange())
        key(w,36,"\r")
        check(editor.marks.last?.kind == .text,"text committed before G")
      }
      key(w,5,"g")
    }
    guard let n=editor.comments else{fail("批注没有打开")}
    try await waitReady(n)
    if args.contains("--notes-window"){
      guard let panel=n.viewer else{fail("未生成独立的 批注窗")}
      if args.contains("--default-theme"){
        check(StudioPreferences().theme=="dark" && panel.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua,"default window is dark")
        try await verify(n,"document.documentElement.dataset.scheme==='dark'","default AI interface is dark")
      }
      check(overlay==nil && !busy && w.contentView==nil && !w.isVisible && n.editor==nil && editor.comments==nil,"release the original overlay after the crop decodes")
      check(panel.contentView===n.web && noteReview===n && view==nil && window==nil && panel.styleMask.contains(.miniaturizable),"detached note window without batch workspace")
      check(StudioPreferences.decode(Data(#"{"theme":"dark","size":"large","density":"compact","start":"empty","focus":false,"hints":false,"copy":"text","shortcut":"F"}"#.utf8))?.usesNoteWindow==true,"v2 preferences decode with default window")
      if compact {panel.setContentSize(NSSize(width:640,height:438));try await pause(180)}
      try await verify(n,"!inline() && !isDemo() && state.items.length===0 && $('empty').offsetWidth>0 && $('minimize').offsetHeight>0 && !!$('toggleKey').textContent","own image starts empty with visible minimize and shortcut")
      let pixel=still.pixelRect(r)
      try await verify(n,"state.base.naturalWidth===\(Int(pixel.width)) && state.base.naturalHeight===\(Int(pixel.height))","window receives the selected pixels only")
      if !useDirect {
        let result=try await js(n,"const c=document.createElement('canvas');c.width=1;c.height=1;const g=c.getContext('2d');g.drawImage(state.base,90,70,1,1,0,0,1,1);return [...g.getImageData(0,0,1,1).data].join(',')")
        check(result as? String=="20,23,28,255","mask survives transfer to separate window")
      }
      func target(_ x:Double,_ y:Double,_ sel:String="#shot") async throws->NSPoint{
        let body="const b=document.querySelector(sel).getBoundingClientRect();return [b.x+x*b.width,b.y+y*b.height]"
        guard let values=try await js(n,body,["sel":sel,"x":x,"y":y]) as? [Double],values.count==2 else{fail("无法取得测试框")}
        return NSPoint(x:values[0],y:n.web.isFlipped ? values[1]:n.web.bounds.height-values[1])
      }
      func front() async throws {
        if !panel.isMiniaturized && panel.isVisible && (!NSApp.isActive || !panel.isKeyWindow){
          NSApp.activate(ignoringOtherApps:true)
          panel.makeKeyAndOrderFront(nil)
        }
        for _ in 0..<65 {
          if !panel.isMiniaturized && panel.isKeyWindow && NSApp.isActive {break}
          try await pause(32)
        }
        if !panel.isKeyWindow {
          print("restore status",n.serial,NSApp.isActive,panel.isMiniaturized,panel.isVisible,"key",keyedNotes?.serial ?? -1,"recent",noteReview?.serial ?? -1,"pending",resumeNotes?.serial ?? -1)
        }
        check(panel.isKeyWindow && !panel.isMiniaturized && panel.isVisible && panel.contentView===n.web,"same window returns to front")
        try await pause(135)
      }
      func minimized() async throws{
        for _ in 0..<65 {if panel.isMiniaturized && !panel.isKeyWindow{break};try await pause(35)}
        check(panel.isMiniaturized && !panel.isKeyWindow && !busy && n.viewer===panel,"minimized with live web view, capture is free")
        try await pause(360)
      }
      func toolbarFit() async throws{
        try await verify(n,"[...document.querySelectorAll('#toolbar,.panelEnd,.refTitle,.chipList,.refOps,#notes,.thread.active')].every(e=>e.scrollWidth<=e.clientWidth+1) && $('shot').getBoundingClientRect().right<$('notes').getBoundingClientRect().left","sidebar never covers target and controls fit")
        try await verify(n,"[...document.querySelectorAll('#toolbar button')].filter(b=>b.offsetWidth).every(b=>[...b.children].some(n=>n.getBoundingClientRect().width>0)||b.innerText.trim())","no blank controls at narrow widths")
        try await verify(n,"[...document.querySelectorAll('#toolbar svg,#notes svg,#sideHeader svg')].filter(e=>e.getBoundingClientRect().width>0).every(e=>e.getBoundingClientRect().width===16 && e.getBoundingClientRect().height===16 && e.childElementCount>0)","visible action glyphs are 16 x 16 Lucide")
      }
      try await front()
      try await toolbarFit()
      try await photoOf(panel,"empty")
      if !useDirect {
        check(n.dirty && !n.windowShouldClose(panel),"protect unexported native marks on close")
        try await verify(n,"state.nativeMarks && plainMarked() && !$('copy').disabled && !$('preview').disabled","native text enables export without an AI note")
        _=try await js(n,"await replaceBase(state.base.src.split(',')[1]);return true")
        try await waitFor(n,"$('decision').open","replacing original text asks first")
        try await select(n,"#decision [data-close]")
        try await select(n,"#help");try await select(n,"#loadDemo")
        try await waitFor(n,"$('decision').open","loading example protects marked original")
        try await select(n,"#decision [data-close]")
        try await select(n,"#preview")
        try await verify(n,"$('out').open && $('showText').parentElement.hidden && previewCanvas.width===state.base.naturalWidth && previewCanvas.height===state.base.naturalHeight","zero extra rows preview full resolution, no empty text tab")
        var rendered:Data?
        n.testReceipt={kind,d in if kind=="save"{rendered=d}}
        try await select(n,"#download")
        try await waitFor(n,"delivered && !copyBusy","native image saved on its own")
        try await select(n,"#send")
        try await waitFor(n,"latestCopy?.nativeMarks && !copyBusy","native image copied on its own")
        let expected=editor.shot.output(editor.selection,editor.marks).flatMap{png($0)}
        check(expected != nil && expected==rendered && expected==board.data(forType:.png),"no rescaling or recompression of marked original")
        try await select(n,"#out [data-close]")
      }
      let from=try await target(0.968,0.95),to=try await target(0.703,0.764)
      try await touch(panel,from,to)
      try await waitFor(n,"state.active===0 && state.items[0].r.w>.2 && document.activeElement.matches('.comment')","reverse drag on image focuses first comment")
      if args.contains("--notes-ime"){
        try await checkPinyin(panel){try await js(n,"return isComposing") as? Bool==true}
        try await verify(n,"state.active===0 && /[一-鿿]/.test(state.items[0].text)","Pinyin in detached note window")
        key(panel,36,"\r")
        try await waitFor(n,"state.active===-1","Return closes the composer after candidate confirmation")
        return
      }
      try await photoOf(panel,"composer")
      // Focus may have changed between the pointer gesture and the keyboard
      // fixture. Target only our test window before dispatching a paste.
      if !NSApp.isActive || !panel.isKeyWindow {try await front()}
      board.clearContents();board.setString("按钮位置和文案保持不变。",forType:.string)
      key(panel,9,"v",[.command])
      try await waitFor(n,"state.items[0].text==='按钮位置和文案保持不变。' && state.active===0","private pasted note")
      _=try await js(n,"const el=document.querySelector('.comment');el.setSelectionRange(2,2);window.fixtureImage=snapBox($('shot'));window.fixtureField=el;window.fixtureHistory=past.length")
      try await photoOf(panel,"typed")
      let minButton=try await target(0.5,0.5,"#minimize")
      try await touch(panel,minButton)
      try await minimized()
      check(n.dirty && board.string(forType:.string)=="按钮位置和文案保持不变。","collapse leaves clipboard and draft alone")
      updateStatus()
      check(commands[.showBoard]?.title.contains("继续批注")==true && commands[.showBoard]?.menu?.title=="更多操作","more menu offers resume")
      guard let bar=noteReturnBar else{fail("没有继续批注按钮")}
      check(bar.panel.isVisible && !bar.panel.isKeyWindow && bar.serials.first==n.serial &&
        bar.panel.collectionBehavior.contains(.canJoinAllSpaces) && bar.panel.collectionBehavior.contains(.fullScreenAuxiliary) &&
        bar.panel.styleMask.contains(.nonactivatingPanel) && bar.resume.caption=="继续批注","floating control is visible across Spaces without focus")
      check(available.contains(bar.panel.frame),"return button is in the usable screen")
      let limit=NoteReturnBar.clamp(.init(x:-9999,y:9999),size:bar.panel.frame.size,in:available)
      check(available.contains(NSRect(origin:limit,size:bar.panel.frame.size)),"drag stays clear of Dock and menu bar")
      if let earlier,earlier.viewer?.isMiniaturized==true {
        check(bar.serials==[n.serial,earlier.serial] && bar.more.caption=="2","separate drafts with newest first")
        let picker=foldedNoteMenu()
        check(picker.items.first?.tag==n.serial && picker.items[1].tag==earlier.serial,"chooser targets original window IDs")
      }
      let idleVersion=board.changeCount
      try await photoOf(bar.panel,"continue")
      pulse(duration:0.15)
      try await pause(200)
      check(bar.panel.isVisible && board.changeCount==idleVersion,"normal feedback timeout does not remove resume or read a new paste")
      let oldFrame=bar.panel.frame
      (bar.strip.subviews.first as? SnapGrip)?.travel?(-37,-25)
      check(bar.panel.frame.minX==oldFrame.minX-37 && bar.panel.frame.minY==oldFrame.minY+25,"handle moves the panel")
      let parked=bar.panel.frame
      let refIndex=n.active
      let refShot=sampleDesign(size)
      installOverlay(refShot,frame:frame,tutorial:false,type:"area")
      guard quickEditor != nil else{fail("无法开始第二次普通截图")}
      check(!bar.panel.isVisible,"resume stays out of the capture")
      releaseOverlay(restore:false)
      check(bar.panel.isVisible && n.active==refIndex,"cancelled screenshot restores resume")
      installOverlay(refShot,frame:frame,tutorial:false,type:"area")
      guard let another=quickEditor else{fail("无法再次开始普通截图")}
      check(!bar.panel.isVisible,"second screenshot also hides resume")
      let refRect=SamplePair.detail(size)
      another.begin(at:refRect.origin);another.end(at:refRect.origin.plus(refRect.width,refRect.height))
      guard another.comments==nil,let ref=refShot.output(another.selection,[]),let refPNG=png(ref),copyPNG(refPNG,to:board) else{fail("第二张参考图无效")}
      dispatchShortcut(.showBoard)
      check(another.comments==nil && !another.selection.isEmpty && n.active==refIndex,"toggle during a capture cannot create an unrelated document")
      try await photoOf(overlay,"another")
      releaseOverlay(restore:false)
      check(bar.panel.isVisible && bar.panel.frame==parked && n.viewer===panel,"copy restores the same button at its dragged position")
      let returnVersion=board.changeCount
      bar.resume.performClick(nil)
      try await front()
      check(!bar.panel.isVisible && !foldedNotes.contains(where:{$0===n}) && board.changeCount==returnVersion,"one click opens the intended draft without consuming the clipboard")
      try await waitFor(n,"document.activeElement===fixtureField && fixtureField.selectionStart===2 && fixtureField.selectionEnd===2 && state.active===0 && past.length===fixtureHistory && !state.items[0].refs.length && !document.querySelector('dialog[open]')","switch back retains caret, draft and undo, does not auto-paste")
      try await photoOf(panel,"resumed")
      key(panel,9,"v",[.command])
      try await waitFor(n,"state.items[0].refs.length===1 && !loading && state.items[0].text==='按钮位置和文案保持不变。'","explicit Command-V targets the same annotation")
      try await verify(n,"!features(state.items[0].refs[0]).length && !document.querySelector('.chipList').offsetHeight && document.activeElement.selectionStart===2","traits optional, caret stable after adding an image")
      try await photoOf(panel,"optional")
      try await select(n,"[data-do='features']")
      try await verify(n,"[...document.querySelectorAll('.chipList button')].map(b=>b.textContent.trim()).join(',')==='尺寸,颜色,风格,构图'","only the four requested features")
      try await select(n,"[data-feature='1']")
      try await verify(n,"features(state.items[0].refs[0]).join()==='颜色' && JSON.stringify(fixtureImage)===JSON.stringify(snapBox($('shot')))","choosing a feature keeps the image still")
      try await toolbarFit();try await photoOf(panel,"reference")
      if args.contains("--traits"){
        try await select(n,".addTrait")
        board.clearContents();board.setString("圆角",forType:.string)
        _=try await js(n,"$('traitName').focus()")
        key(panel,9,"v",[.command])
        try await waitFor(n,"$('traitName').value==='圆角' && state.items[0].refs.length===1","pasting label text does not add an image")
        _=try await js(n,"$('traitHint').value='只参考按钮的圆角半径';")
        try await photoOf(panel,"trait-edit")
        try await select(n,"#traitSave")
        try await waitFor(n,"promptText().includes('颜色、圆角（只参考按钮的圆角半径）')","custom tag added to reference")
        try await photoOf(panel,"traits")
        if let earlier {try await waitFor(earlier,"library()[0]?.name==='圆角' && state.items[0].text==='保留这份草稿'","sync traits to other draft without changing text")}
        _=try await js(n,"openTrait(document.querySelector('[data-custom]'));$('traitName').value='按钮圆角';await saveTrait()")
        try await verify(n,"promptText().includes('按钮圆角（只参考按钮的圆角半径）')","rename preserves selection")
        try await select(n,"[data-do='features']")
        _=try await js(n,"openTrait(document.querySelector('[data-custom]'));$('traitDelete').click();$('proceed').click()")
        try await waitFor(n,"!library().length && !promptText().includes('圆角') && features(state.items[0].refs[0]).join()==='颜色'","delete preserves default selections")
        return
      }
      let version=board.changeCount
      try await front();dispatchShortcut(.showBoard);try await minimized()
      hideNoteReturn()
      updateStatus()
      check(noteReturnBar?.panel.isVisible != true && commands[.showBoard]?.menu?.title=="更多操作","dismiss leaves the menu route intact")
      dispatchShortcut(.showBoard);try await front()
      check(board.changeCount==version,"shortcut toggle leaves clipboard intact")
      try await verify(n,"state.active===0 && state.items[0].refs.length===1 && state.items[0].refs[0].tags[0]==='颜色'","tag survives collapse")
      key(panel,46,"m",[.command]);try await minimized()
      check(noteReturnBar?.panel.isVisible==true && noteReturnBar?.serials.first==n.serial,"next Command-M re-enables resume")
      guard let menu=commands[.showBoard] else{fail("缺少继续批注菜单")}
      action(menu);try await front()
      try await select(n,"[data-do='grabref']")
      check(referencePick?.index==0 && n.pendingRef && !panel.isVisible,"native capture keeps target number in window mode")
      dispatchShortcut(.showBoard);try await front()
      check(referencePick==nil && !n.pendingRef && !busy,"cancel capture restores detached annotation")
      try await select(n,"[data-do='grabref']")
      guard let pending=referencePick else{fail("没有参考图捕获目标")}
      pending.capturing=true;pending.chooser?.orderOut(nil)
      installOverlay(refShot,frame:frame,tutorial:false,type:"noteReference")
      guard let reference=quickEditor else{fail("没有框选参考图窗口")}
      let part=NSRect(x:r.minX+14,y:r.minY+20,width:164,height:100)
      reference.begin(at:part.origin);reference.end(at:part.origin.plus(part.width,part.height))
      try await front()
      try await waitFor(n,"state.items[0].refs.length===2 && !loading && state.active===0 && promptText().includes('参考图 1 只借用颜色') && promptText().includes('本处附有参考图 2。')","direct reference returns to same window, independent blank feature")
      try await select(n,"[data-ref='1'] [data-do='features']")
      try await select(n,"[data-ref='1'] [data-feature='2']")
      try await select(n,"[data-ref='1'] [data-feature='3']")
      try await verify(n,"promptText().includes('参考图 2 只借用风格、构图') && features(state.items[0].refs[0]).join()==='颜色'","independent multi-select on second image")
      try await toolbarFit()
      try await verify(n,"[...document.querySelectorAll('[data-ref=\"1\"] .chipList button')].every(el=>{const r=el.getBoundingClientRect();return r.width>0 && el.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2))})","last row reachable above sticky footer")
      try await verify(n,"document.querySelector('.comment').getBoundingClientRect().top>=document.querySelector('.threadTitle').getBoundingClientRect().bottom","two reference rows leave short input visible")
      try await photoOf(panel,"two")
      try await verify(n,"[...document.querySelectorAll('.reference')].every(r=>r.querySelector('.thumb').offsetWidth>=r.clientWidth-2)","references use full sidebar width")
      try await select(n,"#preview")
      try await verify(n,"$('out').open && !$('arrangement').hidden && $('vertical').getAttribute('aria-pressed')==='true'","multi-image preview starts vertical")
      let tall=try await js(n,"return previewCanvas.height/previewCanvas.width") as? Double ?? 0
      try await select(n,"#compact")
      let flat=try await js(n,"return previewCanvas.height/previewCanvas.width") as? Double ?? 0
      check(tall>flat && flat>0,"compact preview is shorter")
      try await select(n,"#vertical")
      _=try await js(n,"$('receipt').scrollTop=$('receipt').scrollHeight")
      try await photoOf(panel,"vertical-preview")
      var pairSave:Data?
      n.testReceipt={kind,d in if kind=="save"{pairSave=d}}
      try await select(n,"#download")
      try await waitFor(n,"!copyBusy && delivered","two-reference vertical save")
      try await select(n,"#send")
      try await waitFor(n,"!copyBusy && latestCopy?.items[0]?.refs?.length===2","two-reference vertical copy")
      guard let pairSave,let pair=validatedImage(pairSave) else{fail("双参考图导出失败")}
      check(pairSave==board.data(forType:.png) && abs(Double(pair.height)/Double(pair.width)-tall)<0.001,"saved PNG, preview, and copied image use the same layout")
      if photo {try pairSave.write(to:dir.appendingPathComponent("two-export.png"))}
      try await select(n,"#out [data-close]")
      try await select(n,"[data-ref='1'] [data-do='delref']")
      try await select(n,"[data-do='done']")
      try await waitFor(n,"state.active===-1 && document.querySelectorAll('.collapsed').length===1","done collapses to the persistent index")
      try await touch(panel,try await target(0.263,0.82))
      try await waitFor(n,"state.active===1 && document.activeElement.matches('.comment')","adding second pin after resume")
      board.clearContents();board.setString("地点下移 8 px，标题不动。",forType:.string)
      key(panel,9,"v",[.command])
      try await waitFor(n,"state.items[1].text.includes('地点下移')","second note typed in correct location")
      try await pause(2050);try await photoOf(panel,"second-point")
      key(panel,36,"\r")
      try await waitFor(n,"state.active===-1 && document.querySelectorAll('#threads .collapsed').length===2","Enter shows both rows")
      try await photoOf(panel,"collapsed")
      try await select(n,"[data-index='0'] .collapsed")
      try await waitFor(n,"state.active===0 && document.activeElement.value.includes('按钮位置')","edit by row without hitting the tiny number")
      try await photoOf(panel,"specified")
      try await select(n,"#preview")
      try await waitFor(n,"$('out').open && !!previewCanvas && promptText().includes('地点下移') && promptText().includes('颜色')","preview includes both instructions and selected trait")
      try await photoOf(panel,"preview")
      var saved:Data?
      n.testReceipt={kind,d in if kind=="save"{saved=d}}
      try await select(n,"#download")
      try await waitFor(n,"!copyBusy && delivered","PNG save receipt")
      try await select(n,"#send")
      try await waitFor(n,"!copyBusy && latestCopy?.items.length===2","private copy receipt")
      guard let output=board.data(forType:.png),let image=validatedImage(output) else{fail("不能复制合成图")}
      check(saved==output && image.width>1200 && lastNotes===n && !n.dirty,"PNG save and explicit copy agree")
      if photo {try output.write(to:dir.appendingPathComponent("export.png"))}
      key(panel,53,"\u{1b}")
      try await waitFor(n,"!$('out').open","Escape dismisses preview only")
      _=try await js(n,"const e=document.querySelector('.comment');e.value='草稿';e.dispatchEvent(new Event('input'))")
      try await pause()
      key(panel,13,"w",[.command]);try await pause()
      check(n.dirty && n.viewer===panel,"Command-W protects unexported edits")
      try await select(n,"#undo")
      key(panel,36,"\r",[.command])
      try await waitFor(n,"!copyBusy && delivered && latestCopy.items[0].text.includes('按钮位置')","undo and copy via Command-Return")
      key(panel,13,"w",[.command]);try await pause(180)
      check(lastNotes===n && n.viewer==nil,"Command-W closes the copied document")
      check(!foldedNotes.contains(where:{$0===n}) && (earlier != nil || noteReturnBar==nil),"closed documents never leave phantom buttons")
      if let earlier,args.contains("--both-visible") {
        check(earlier.dirty && earlier.viewer != nil,"two live windows keep their own drafts")
        dispatchShortcut(.showBoard)
        try await waitFor(n,"$('out').open && state.items.length===2 && !isDemo()","last closed copy takes precedence over automatic focus")
        check(noteReview===n && n.viewer?.isVisible==true,"last copy is visible ahead of earlier draft")
        earlier.show();try await pause(130)
        try await verify(earlier,"state.items[0].text==='保留这份草稿'","closing second window preserves first draft")
        print("PASS two visible documents, return to last minimized document and preserve previous draft")
        return
      }
      dispatchShortcut(.showBoard);try await pause(280)
      try await waitFor(n,"$('out').open && state.items.length===2 && !isDemo()","review last copied annotations")
      try await photoOf(n.viewer,"reopen")
      if let earlier {
        check(earlier.dirty && otherNoteWindows.contains(where:{$0===earlier}),"previous draft retained in other windows")
        guard let row=statusMenu.items.first(where:{$0.representedObject as? String=="noteWindows"})?.submenu?.items.first(where:{$0.tag==earlier.serial}) else{fail("旧稿没有菜单入口")}
        check(row.title.contains("已收起") && noteReturnBar?.serials==[earlier.serial],"earlier window accessible after new annotation")
        guard let choice=foldedNoteMenu().items.first else{fail("没有收起窗口菜单")}
        chooseFoldedNote(choice);try await pause(380)
        check(noteReturnBar==nil,"last restored window clears the floating control")
        check(noteReview===earlier && earlier.viewer?.isVisible==true,"previous draft accessible from menu")
        try await verify(earlier,"state.items[0].text==='保留这份草稿'","no previous draft overwritten")
      }
      print("PASS detached annotations, minimize, restore, clipboard, direct reference, export and previous drafts")
      return
    }
    check(w===overlay && view==nil && window==nil && n.viewer==nil,"same capture panel, no board or native editor window")
    try await verify(n,"state.items.length===0 && !isDemo() && inline()","new crop starts empty")
    try await verify(n,"state.base.naturalWidth === "+String(Int(still.pixelRect(r).width))+" && state.base.naturalHeight === "+String(Int(still.pixelRect(r).height)),"only selected pixels are imported")
    if !useDirect {
      let result=try await js(n,"const c=document.createElement('canvas');c.width=1;c.height=1;const g=c.getContext('2d');g.drawImage(state.base,90,70,1,1,0,0,1,1);return [...g.getImageData(0,0,1,1).data].join(',')")
      check(result as? String=="20,23,28,255","cover survives bridge")
    }
    try await photoOf(w,"empty")
    if photo,#available(macOS 14.4,*) {
      guard let data=try? Data(contentsOf:dir.appendingPathComponent("empty.png")),
            let shot=validatedImage(data) else{fail("窗口样例无效")}
      let visible=ScreenStill(pixels:shot,size:size)
      func components(_ p:NSPoint)->(CGFloat,CGFloat,CGFloat){
        let c=visible.color(at:p,marks:[])?.usingColorSpace(.sRGB) ?? .white
        return(c.redComponent,c.greenComponent,c.blueComponent)
      }
      let outside=components(NSPoint(x:51,y:95))
      let button=components(NSPoint(x:r.maxX-136,y:r.maxY-42))
      check(outside.0<0.8 && outside.0>0.22 && button.0<0.32 && button.2<0.42,"visible native background and dark button, no white sheet")
      if !useDirect {
        let hidden=components(r.origin.plus(45,35))
        check(hidden.0<0.16 && hidden.2<0.17,"privacy mask visible on real panel")
      }
    }
    let a=r.origin.plus(r.width-166,r.height-79),b=r.origin.plus(r.width-17,r.height-17)
    try await touch(w,b,a)
    try await waitFor(n,"state.active===0 && state.items[0].r.w>.2 && document.activeElement.matches('.comment')","real panel reverse drag focuses composer")
    if args.contains("--notes-ime"){
      try await checkPinyin(w){try await js(n,"return isComposing") as? Bool==true}
      try await verify(n,"state.active===0 && /[一-鿿]/.test(state.items[0].text)","Pinyin commits Chinese without closing the comment")
      key(w,36,"\r")
      try await waitFor(n,"state.active===-1","composer closes only after confirmation")
      try await pause(110)
      check(w.level==originalLevel,"restore exact capture or pinned image level")
      return
    }
    try await photoOf(w,"composer")
    board.clearContents();board.setString("短句输入",forType:.string)
    key(w,9,"v",[.command])
    try await waitFor(n,"state.items[0].text==='短句输入'","native command-V text")
    _=try await js(n,"const e=document.querySelector('.comment');e.value='';e.dispatchEvent(new Event('input'))")
    let refShot=sampleDesign(size)
    guard let ref=refShot.output(SamplePair.detail(size),[]),let refPNG=png(ref) else{fail("无参考图")}
    board.clearContents();board.setData(refPNG,forType:.png)
    board.setString("1",forType:.init("org.nspasteboard.ConcealedType"))
    check(n.paste()["error"] != nil,"sensitive paste rejected")
    board.clearContents();board.setData(refPNG,forType:.png)
    key(w,9,"v",[.command])
    try await waitFor(n,"state.items[0].refs.length===1 && !loading","native command-V reference image")
    try await verify(n,"document.querySelector('.disclose').getAttribute('aria-expanded')==='false' && !document.querySelector('.chipList').offsetHeight","features are optional and initially tucked away")
    try await photoOf(w,"optional")
    key(w,36,"\r")
    try await waitFor(n,"state.active===-1 && !features(state.items[0].refs[0]).length && !state.items[0].text","image only and Return without unwanted tags")
    dispatchShortcut(.showBoard)
    try await waitFor(n,"$('out').open && $('prompt').textContent.includes('本处附有参考图。') && !promptText().includes('只借用')","neutral preview without tags")
    try await select(n,"#showText")
    try await select(n,"#send")
    try await waitFor(n,"!copyBusy","untagged text receipt")
    check(board.string(forType:.string)?.contains("本处附有参考图。")==true,"untagged text copy")
    try await select(n,"#showImage")
    var optionalPNG:Data?
    n.testReceipt={ kind,d in if kind=="save"{optionalPNG=d} }
    try await select(n,"#download")
    try await waitFor(n,"!copyBusy","untagged PNG receipt")
    guard let plain=optionalPNG,validatedImage(plain) != nil else{fail("无特征的图没有生成")}
    if photo {try plain.write(to:dir.appendingPathComponent("optional-export.png"))}
    key(w,53,"\u{1b}")
    try await waitFor(n,"!$('out').open","close optional image preview")
    try await select(n,"[data-pin='0']")
    try await select(n,"[data-do='features']")
    try await verify(n,"[...document.querySelectorAll('.chipList button')].map(b=>b.textContent.trim()).join(',')==='尺寸,颜色,风格,构图'","only four optional reference features")
    try await select(n,"[data-feature='1']")
    try await verify(n,"autoInstruction(state.items[0]).includes('颜色')","feature alone creates instruction")
    try await photoOf(w,"reference")
    try await select(n,"[data-do='features']")
    try await photoOf(w,"specified")
    try await select(n,"[data-do='features']")
    let oldCard=try await js(n,"return Math.round(snapBox($('notes')).x)") as? Int ?? 0
    try await select(n,"[data-do='grabref']")
    check(referencePick?.index==0 && !w.isVisible && n.pendingRef,"switch to reference keeps exact destination")
    try await photoOf(referencePick?.chooser,"switch")
    dispatchShortcut(.showBoard)
    check(referencePick==nil && overlay===w && !n.pendingRef && w.isVisible,"cancel reference returns to same overlay")
    try await select(n,"[data-do='grabref']")
    guard let pending=referencePick else{fail("未开始第二次参考图截取")}
    pending.capturing=true;pending.chooser?.orderOut(nil)
    installOverlay(refShot,frame:frame,tutorial:false,type:"noteReference")
    guard let second=quickEditor else{fail("没有参考图框选浮层")}
    let area=NSRect(x:r.minX+16,y:r.maxY-105,width:127,height:57)
    second.begin(at:area.origin);second.end(at:area.origin.plus(area.width,area.height))
    check(overlay===w && referencePick==nil && n.editor===editor,"auto return after native reference selection")
    try await waitFor(n,"state.items[0].refs.length===2 && state.items[0].refs[1].im.naturalWidth===254","second screenshot attached without clipboard")
    try await verify(n,"promptText().includes('参考图 1 只借用颜色') && promptText().includes('本处附有参考图 2。') && !autoInstruction(state.items[0])","mixed optional choices stay independent")
    try await photoOf(w,"mixed")
    try await select(n,"[data-ref='1'] [data-do='features']")
    try await select(n,"[data-ref='1'] [data-feature='2']")
    try await verify(n,"promptText().includes('参考图 1 只借用颜色') && promptText().includes('参考图 2 只借用风格')","two references remain independent")
    try await photoOf(w,"two")
    try await verify(n,"[...document.querySelectorAll('[data-ref=\"1\"] .chipList button')].every(b=>{const r=b.getBoundingClientRect();return r.width>0 && r.bottom<=document.querySelector('.panelEnd').getBoundingClientRect().top && b.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2))})","second feature row fully visible and clickable above footer")
    try await verify(n,"[...document.querySelectorAll('#toolbar,.refOps,.panelEnd,.refTitle,.chipList')].every(el=>el.scrollWidth<=el.clientWidth+1)","toolbars and text labels fit")
    if !compact {
      let newCard=try await js(n,"return Math.round(snapBox($('notes')).x)") as? Int ?? 1000
      check(abs(oldCard-newCard)<55,"second attachment keeps card on the same side")
    }
    try await select(n,"[data-ref='1'] [data-do='delref']")
    try await select(n,"[data-do='done']")
    try await waitFor(n,"state.active===-1 && $('notes').hidden","footer close before next point")
    try await pause(2600) // let the removal notification clear for the next illustration
    try await touch(w,r.origin.plus(156,r.height-65))
    try await waitFor(n,"state.active===1 && state.items.length===2","native point annotation")
    board.clearContents();board.setString("地点下移 8 px，标题不动。",forType:.string)
    key(w,9,"v",[.command])
    try await waitFor(n,"state.items[1].text.includes('地点下移')","typing belongs to the second point")
    try await photoOf(w,"second-point")
    key(w,36,"\r")
    try await waitFor(n,"state.active===-1 && $('notes').hidden","Return collapses without copying")
    check(board.string(forType:.string)?.contains("标题不动")==true,"Return preserves existing clipboard")
    try await photoOf(w,"collapsed")
    dispatchShortcut(.showBoard)
    try await waitFor(n,"$('out').open && !!previewCanvas","global preview on the same screen")
    try await photoOf(w,"preview")
    try await select(n,"#showText")
    try await select(n,"#send")
    try await waitFor(n,"!copyBusy","text receipt")
    check(board.string(forType:.string)?.contains("只借用参考图的颜色")==true && board.string(forType:.string)?.contains("地点下移")==true,"private text clipboard has both instructions")
    try await select(n,"#showImage")
    var saved:Data?
    n.testReceipt={ kind,d in if kind=="save"{saved=d} }
    try await select(n,"#download")
    try await waitFor(n,"!copyBusy","test save receipt")
    check(saved != nil && !n.dirty,"save acknowledged")
    key(w,53,"\u{1b}")
    try await waitFor(n,"!$('out').open","Escape closes preview")
    key(w,36,"\r",[.command])
    for _ in 0..<120 {if lastNotes===n{break};try await pause(60)}
    check(!busy && lastNotes===n && overlay==nil && n.editor==nil && editor.comments==nil,"command-Return releases capture")
    guard let d=board.data(forType:.png),let image=validatedImage(d) else{fail("未复制合成图片")}
    check(d==saved && image.width>1200 && image.height>500,"saved bytes and private clipboard PNG agree")
    if photo{try d.write(to:dir.appendingPathComponent("export.png"))}
    if let earlier,let other=earlier.viewer {
      // Reproduce AppKit restoring the underlying window without a user gesture.
      other.makeKeyAndOrderFront(nil)
      try await pause(160)
      check(resumeNotes===n && earlier.dirty && otherNoteWindows.contains(where:{$0===earlier}),"recent copy survives automatic focus of an older draft")
    }
    dispatchShortcut(.showBoard)
    try await waitFor(n,"!inline() && state.items.length===2 && $('out').open","review contains original pair")
    check(noteReview===n && n.viewer?.isVisible==true,"reopen last annotations")
    try await select(n,"#out [data-close]")
    try await select(n,"[data-pin='0']")
    try await photoOf(n.viewer,"reopen")
    if let earlier {
      check(earlier.dirty && earlier.viewer != nil && otherNoteWindows.contains(where:{$0===earlier}),"old draft retained separately, recent copy opens first")
      try await verify(earlier,"state.items[0].text==='保留这份草稿'","earlier note content preserved")
    }
    check(view==nil && window==nil,"review never opened or changed batch workspace")
    print("PASS native notes, local overlays, private clipboard, export and review")
  }
}
