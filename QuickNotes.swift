import AppKit
import WebKit
import UniformTypeIdentifiers

// One short-lived, offline renderer per annotated selection. The underlying
// screen belongs to QuickView. Only ScreenStill.output is allowed across here.
private final class NoteMessages: NSObject, WKScriptMessageHandlerWithReply {
  weak var client: QuickNotes?
  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                             replyHandler reply: @escaping (Any?, String?) -> Void) {
    guard let client, message.webView === client.web,
          message.frameInfo.isMainFrame,
          message.frameInfo.request.url?.standardizedFileURL == client.page.standardizedFileURL,
          let body=message.body as? [String:Any], let op=body["op"] as? String else {
      reply(nil,"无效的批注请求");return
    }
    client.receive(op,body:body,reply:reply)
  }
}

final class NoteWindow:NSWindow {
  weak var notes:QuickNotes?
  override func sendEvent(_ event:NSEvent) {
    if event.type == .leftMouseDown || event.type == .keyDown,let notes,let owner=notes.owner,owner.resumeNotes != nil {
      owner.resumeNotes=nil
      owner.focusNotes(notes)
    }
    super.sendEvent(event)
  }
  override func performKeyEquivalent(with event:NSEvent)->Bool {
    if notes?.key(event)==true {return true}
    return super.performKeyEquivalent(with:event)
  }
  override func cancelOperation(_ sender:Any?){notes?.command("escape")}
}

final class QuickNotes:NSObject,WKNavigationDelegate,NSWindowDelegate {
  weak var owner:Delegate?
  weak var editor:QuickView?
  let web:WKWebView
  let page:URL
  let separateOnCapture:Bool
  var returnApp:NSRunningApplication?
  var serial=0,foldOrder=0
  private var initialImage:Data?
  var ready=false,dirty=false,didCopy=false,blocked=false,closed=false
  var count=0,active = -1
  private var hasOriginalMarks=false
  var viewer:NoteWindow?
  var inline:Bool {editor != nil}
  var displayed:Bool {web.window?.isKeyWindow == true && !web.isHidden}
  private(set) var editingText=false
  var pendingRef=false
  private var helpRequested=false
  var testReceipt:((String,Data?)->Void)?
  private var quitConfirmed=false,restoreLast=false
  init(owner:Delegate, editor:QuickView?=nil, image:Data?=nil) {
    self.owner=owner;self.editor=editor;self.initialImage=image
    separateOnCapture=editor != nil && owner.preferences.usesNoteWindow
    returnApp=owner.previousApp
    page=owner.root.appendingPathComponent("Notes/notes.html")
    let config=WKWebViewConfiguration(),handler=NoteMessages()
    config.websiteDataStore = .nonPersistent()
    config.preferences.javaScriptCanOpenWindowsAutomatically=false
    config.userContentController.addScriptMessageHandler(handler,contentWorld:.page,name:"notes")
    web=WKWebView(frame:editor?.bounds ?? NSRect(x:0,y:0,width:1040,height:700),configuration:config)
    super.init()
    handler.client=self
    web.isHidden=true;web.autoresizingMask=[.width,.height]
    web.navigationDelegate=self
    web.allowsBackForwardNavigationGestures=false
    web.allowsMagnification=false
    web.underPageBackgroundColor = .clear
    // The macOS WebView supports the drawsBackground binding. Keep the
    // unselected part of the user's screen in AppKit, behind transparent HTML.
    if web.responds(to:NSSelectorFromString("setDrawsBackground:")) || web.responds(to:NSSelectorFromString("_setDrawsBackground:")){
      web.setValue(false,forKey:"drawsBackground")
    }
  }
  func options()->[String:Any] {
    let p=owner?.preferences ?? StudioPreferences()
    return ["theme":p.theme,"size":p.size,"density":p.density,"focus":p.focus,"hints":p.hints,
            "traits":owner?.traits.entries ?? [],"toggleKey":owner?.noteToggleKey ?? ""]
  }
  func start(){
    guard let owner else{return}
    web.loadFileURL(page,allowingReadAccessTo:owner.root)
    DispatchQueue.main.asyncAfter(deadline:.now()+15){ [weak self] in
      guard let self,!self.ready,!self.closed else{return}
      self.recover("批注加载超时，请重试。")
    }
  }
  func webView(_ webView: WKWebView,decidePolicyFor action:WKNavigationAction,
               decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
    let local=action.request.url?.standardizedFileURL==page.standardizedFileURL
    decisionHandler(local && action.targetFrame?.isMainFrame==true && action.navigationType == .other ? .allow:.cancel)
  }
  func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){recover("批注界面加载失败。")}
  func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){recover("无法打开批注界面。")}
  func webViewWebContentProcessDidTerminate(_ webView:WKWebView){recover("批注进程已停止，请重新打开。")}
  func recover(_ message:String){
    guard !closed,let owner else{return}
    if testing {owner.fail("Notes: "+message)}
    if owner.referencePick?.session===self {owner.restoreNoteParent()}
    if let editor {
      owner.returnToCrop(self)
      editor.say(message)
    }else{
      dispose()
      if owner.noteReview===self {owner.noteReview=nil}
      owner.otherNoteWindows.removeAll{$0===self}
      if owner.lastNotes===self {owner.lastNotes=nil}
      owner.updateStatus()
      owner.pulse(message,error:true)
    }
  }
  func dispose(){
    closed=true;testReceipt=nil
    web.navigationDelegate=nil;web.stopLoading();web.removeFromSuperview()
    web.configuration.userContentController.removeScriptMessageHandler(forName:"notes",contentWorld:.page)
    viewer?.orderOut(nil);viewer?.delegate=nil;viewer?.contentView=nil;viewer=nil
    editor=nil;initialImage=nil
  }
  func windowDidBecomeKey(_ notification:Notification) {
    guard !closed,viewer != nil else{return}
    // AppKit can automatically focus the window behind the minimized one.
    // The next shortcut should still bring back the window just put aside.
    if let waiting=owner?.resumeNotes,waiting !== self {return}
    owner?.focusNotes(self)
  }
  func windowDidResignKey(_ notification:Notification){owner?.updateStatus()}
  func windowWillMiniaturize(_ notification:Notification){owner?.resumeNotes=self}
  func windowDidMiniaturize(_ notification:Notification){
    if viewer?.isMiniaturized==true {owner?.foldNote(self)}
  }
  func windowDidDeminiaturize(_ notification:Notification){
    if let w=viewer,!closed,!pendingRef {
      foldOrder=0
      owner?.resumeNotes=nil
      owner?.focusNotes(self)
      w.makeKeyAndOrderFront(nil)
      w.makeFirstResponder(web)
    }
    owner?.updateStatus()
  }
  func minimize() {
    guard let owner,let w=viewer,!closed,!pendingRef,!blocked,!w.isMiniaturized else{return}
    owner.focusNotes(self);owner.resumeNotes=self
    if w.styleMask.contains(.fullScreen) {w.orderOut(nil);owner.foldNote(self)}
    else {w.miniaturize(nil)}
    if !testing,let app=returnApp,!app.isTerminated {app.activate(options:[])}
    owner.updateStatus()
  }
  func windowShouldClose(_ sender:NSWindow)->Bool {
    if blocked || pendingRef {return false}
    if dirty && !quitConfirmed {
      if testing{return false}
      let a=NSAlert()
      a.messageText="关闭并放弃这张图的修改？"
      a.informativeText="还有未复制或保存的标注。可以继续编辑，按 ⌘S 保存图片，或收起窗口稍后再改。"
      a.addButton(withTitle:"继续编辑");a.addButton(withTitle:"放弃批注")
      guard a.runModal() == .alertSecondButtonReturn else{return false}
      quitConfirmed=true
    }
    return true
  }
  func windowWillClose(_ notification:Notification){
    guard let owner else{return}
    if owner.noteReview===self {owner.noteReview=nil}
    if owner.resumeNotes===self {owner.resumeNotes=nil}
    foldOrder=0
    viewer?.delegate=nil;viewer?.contentView=nil;viewer=nil
    owner.otherNoteWindows.removeAll{$0===self}
    if owner.lastNotes !== self {dispose()}
    else {restoreLast=true;quitConfirmed=false;dirty=false;owner.resumeNotes=self}
    owner.updateStatus()
  }
  func show(preview:Bool=false){
    guard !closed,let owner,!inline else{return}
    foldOrder=0;owner.resumeNotes=nil
    if !testing,let front=NSWorkspace.shared.frontmostApplication,
       front.processIdentifier != ProcessInfo.processInfo.processIdentifier {returnApp=front}
    if let viewer {
      // Keep this web view, DOM selection, numbering and history intact.
      owner.focusNotes(self)
      if viewer.isMiniaturized{viewer.deminiaturize(nil)}
      NSApp.activate(ignoringOtherApps:true);viewer.makeKeyAndOrderFront(nil);viewer.makeFirstResponder(web)
      if preview,ready,count>0 || hasOriginalMarks{command("preview")}
      return
    }
    let frame=owner.pointerScreen?.visibleFrame ?? .init(x:0,y:0,width:1200,height:800)
    let size=NSSize(width:max(640,min(1120,frame.width-42)),height:max(432,min(700,frame.height-74)))
    let w=NoteWindow(contentRect:.init(origin:.zero,size:size),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
    w.collectionBehavior.insert(.moveToActiveSpace)
    w.title="拾图 AI · 批注";w.notes=self;w.delegate=self;w.isReleasedWhenClosed=false
    w.minSize = .init(width:640,height:460);w.titlebarSeparatorStyle = .none
    w.contentView=web
    w.setFrameOrigin(.init(x:round(frame.midX-w.frame.width/2),y:round(frame.midY-w.frame.height/2)))
    viewer=w;owner.focusNotes(self)
    NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
    if ready {
      web.isHidden=false
      if separateOnCapture && !restoreLast {
        w.makeFirstResponder(web);return
      }
      let restore=restoreLast
      restoreLast=false
      web.callAsyncJavaScript("return window.noteApp.switchMode('board',prefs,restore)",arguments:["prefs":options(),"restore":restore],in:nil,in:.page){[weak self] result in
        guard let self else{return}
        if case .failure=result {self.recover("未能打开批注预览。");return}
        w.makeFirstResponder(self.web)
        if preview && (restore || self.count>0 || self.hasOriginalMarks){self.command("preview")}
      }
    }else {start()}
  }
  func boot(){
    guard !ready,!closed else{return}
    var payload:[String:Any]=["mode":inline && !separateOnCapture ? "inline":"board","options":options()]
    if let e=editor {
      payload["nativeMarks"]=separateOnCapture && !e.marks.isEmpty
      let s=e.selection
      payload["frame"]=["x":s.minX,"y":s.minY,"w":s.width,"h":s.height]
    }
    if let d=initialImage {payload["image"]=d.base64EncodedString()}
    initialImage=nil
    web.callAsyncJavaScript("return await window.noteApp.start(input)",arguments:["input":payload],in:nil,in:.page){ [weak self] result in
      guard let self,!self.closed else{return}
      guard case .success(let success)=result,success as? Bool==true else{
        if testing {print("notes boot",result)}
        self.recover("无法载入选区，请缩小范围再试。");return
      }
      self.ready=true
      self.editor?.status.isHidden=true
      if self.separateOnCapture {
        self.owner?.moveCropIntoWindow(self)
      }else{
        self.web.isHidden=false
        self.web.window?.makeFirstResponder(self.web)
      }
      if self.helpRequested {self.openHelp()}
    }
  }
  func openHelp(){
    helpRequested = !ready
    if ready {command("help")}
  }
  func applyPreferences(){
    guard ready,!closed else{return}
    web.callAsyncJavaScript("window.noteApp.preferences(prefs)",arguments:["prefs":options()],in:nil,in:.page,completionHandler:nil)
  }
  func command(_ name:String){
    guard ready,!blocked,!closed,!pendingRef else{return}
    web.callAsyncJavaScript("await window.noteApp.command(name);return true",arguments:["name":name],in:nil,in:.page){ [weak self] result in
      if testing,case .failure(let error)=result,self?.closed==false {self?.owner?.fail("Notes command \(name): \(error)")}
    }
  }
  func notify(_ text:String){
    web.callAsyncJavaScript("window.noteApp.notify(text)",arguments:["text":text],in:nil,in:.page,completionHandler:nil)
  }
  func key(_ e:NSEvent)->Bool{
    let flags=e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let controlPaste=flags.intersection([.control,.command,.option,.shift]) == .control && e.keyCode==9
    guard controlPaste || (flags.contains(.command) && !flags.contains(.control) && !flags.contains(.option)) else{return false}
    if let input=web.window?.firstResponder as? NSTextInputClient,input.hasMarkedText(){return false}
    let key=e.charactersIgnoringModifiers?.lowercased() ?? ""
    let action:String
    if controlPaste {action="paste"}
    else if [36,76].contains(e.keyCode){action="copy"}
    else{
      switch key{
      case "v":action="paste"
      case "s":action="save"
      case "m" where !inline:if !e.isARepeat {minimize()};return true
      case "w" where !inline:if !e.isARepeat {viewer?.performClose(nil)};return true
      case "w":action="escape"
      case "o":action="open"
      case "z":action=flags.contains(.shift) ? "redo":"undo"
      case "a","x","c":
        let selector=["a":"selectAll:","x":"cut:","c":"copy:"][key]!
        NSApp.sendAction(Selector(selector),to:web.window?.firstResponder,from:nil)
        return true
      default:return false
      }
    }
    if !e.isARepeat{command(action)}
    return true
  }
  var clipboard:NSPasteboard? {
    if testing{return owner?.testBoard}
    return .general
  }
  static func fileData(_ url:URL)->Data? {
    guard url.isFileURL,(url.host ?? "").isEmpty,
          ["png","jpg","jpeg","tif","tiff","webp","heic"].contains(url.pathExtension.lowercased()),
          let attr=try? url.resourceValues(forKeys:[.isRegularFileKey,.volumeIsLocalKey,.fileSizeKey,.isSymbolicLinkKey]),
          attr.isRegularFile==true,attr.isSymbolicLink != true,attr.volumeIsLocal==true,(attr.fileSize ?? Int.max)<120_000_000
      else{return nil}
    return try? Data(contentsOf:url,options:.mappedIfSafe)
  }
  func prepared(_ input:[Data],single:Bool=false)->[String:Any]{
    guard !input.isEmpty,input.count <= (single ? 1:12) else{return ["error":single ? "请只选一张原图。":"一次最多添加 12 张参考图。"]}
    var out=[String](),pixels=0
    for data in input {
      guard let cg=validatedImage(data) else {return ["error":"暂时无法读取这张图片，请检查格式和大小。"]}
      pixels+=cg.width*cg.height
      guard pixels<=(single ? maxPixels:48_000_000),let bytes=png(cg) else{return ["error":"参考图太大，请选取局部。"]}
      out.append(bytes.base64EncodedString())
    }
    return ["files":out]
  }
  func preparedURLs(_ urls:[URL],single:Bool=false)->[String:Any]{
    guard !urls.isEmpty,urls.count<=(single ? 1:12) else{return ["error":"请减少图片数量。"]}
    var list=[Data](),sum=0
    for u in urls {
      guard let bytes=Self.fileData(u) else{return ["error":"请选择本机的 PNG、JPEG、HEIC、TIFF 或 WebP 图片。"]}
      sum+=bytes.count;guard sum<130_000_000 else{return ["error":"所选文件总量过大，请分次添加。"]}
      list.append(bytes)
    }
    var result=prepared(list,single:single)
    if result["files"] != nil {result["paths"]=urls.map{$0.path}}
    return result
  }
  func paste()->[String:Any] {
    guard let board=clipboard else{return ["error":"剪贴板不可用。"]}
    let version=board.changeCount
    let protected=["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","com.agilebits.onepassword"]
    if (board.types ?? []).contains(where:{protected.contains($0.rawValue)}) {return ["error":"为保护隐私，不读取标为敏感或临时的剪贴板内容。"]}
    let result:[String:Any]
    if let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty{
      result=preparedURLs(urls)
    }else if let raw=board.data(forType:.png) ?? board.data(forType:.tiff) {
      result=prepared([raw])
    }else if let text=board.string(forType:.string){
      result=["text":String(text.prefix(400))]
    }else{return ["error":"请先复制一张图片或一段文字。"]}
    return version==board.changeCount ? result:["error":"剪贴板已变化，请再贴一次。"]
  }
  func pickFiles(_ base:Bool)->[String:Any] {
    guard !testing,let w=web.window else{return ["cancel":true]}
    blocked=true;defer{blocked=false}
    let p=NSOpenPanel()
    p.canChooseDirectories=false;p.canChooseFiles=true;p.allowsMultipleSelection = !base
    p.allowedContentTypes=[.png,.jpeg,.tiff,.heic,.webP];p.prompt=base ? "打开原图":"添加参考图"
    if inline {w.orderOut(nil)}
    defer{w.makeKeyAndOrderFront(nil);w.makeFirstResponder(web)}
    guard p.runModal() == .OK else{return ["cancel":true]}
    return preparedURLs(p.urls,single:base)
  }
  func save(_ data:Data)->[String:Any] {
    if testing {testReceipt?("save",data);return ["ok":true]}
    guard let w=web.window else{return ["cancel":true]}
    blocked=true;defer{blocked=false}
    let p=NSSavePanel();p.allowedContentTypes=[.png];p.nameFieldStringValue="拾图-批注-"+(owner?.stamp() ?? "")+".png"
    if inline {w.orderOut(nil)}
    defer{w.makeKeyAndOrderFront(nil);w.makeFirstResponder(web)}
    guard p.runModal() == .OK,let url=p.url else{return ["cancel":true]}
    do{try data.write(to:url,options:.atomic);return ["ok":true]}
    catch{return ["error":"未能保存，请换一个位置。"]}
  }
  func receive(_ op:String,body:[String:Any],reply:@escaping (Any?,String?)->Void){
    guard let owner,!closed else{reply(nil,"批注已关闭");return}
    func result(_ values:[String:Any]){ reply(values,nil) }
    func ok(){result(["ok":true])}
    func problem(_ text:String){result(["error":text])}
    if op=="ready" {ok();boot();return}
    if op=="state" {
      active=body["active"] as? Int ?? -1;count=body["count"] as? Int ?? 0
      hasOriginalMarks=body["original"] as? Bool == true
      // A WKWebView stays first responder while the DOM focus moves between
      // the canvas, text field and controls. Only the active field needs IME.
      let typing=body["typing"] as? Bool == true
      if typing != editingText {
        editingText=typing
        if let editor, editor.comments===self {
          (editor.window as? SnapPanel)?.syncTextInputLevel()
        }
      }
      let changed=body["dirty"] as? Bool ?? false
      if changed && !dirty {didCopy=false}
      dirty=changed
      ok();return
    }
    if op=="demo",!inline {
      let urls=["example.png","reference.png"].map{page.deletingLastPathComponent().appendingPathComponent($0)}
      let payload=urls.compactMap{try? Data(contentsOf:$0).base64EncodedString()}
      if payload.count==2 {result(["files":payload])}else{problem("示例图片不可用。")}
      return
    }
    guard ready,!pendingRef,!blocked else{problem("请稍后重试。");return}
    switch op {
    case "trait":
      let response=owner.traits.update(body)
      result(response)
      if response["error"]==nil {owner.syncTraits(except:self)}
    case "minimize" where !inline:
      ok();DispatchQueue.main.async{[weak self] in self?.minimize()}
    case "paste":result(paste())
    case "openBase" where !inline:result(pickFiles(true))
    case "openRefs" where active>=0:result(pickFiles(false))
    case "capture":
      guard let index=body["index"] as? Int,index>=0,index==active else{problem("请先选中一条批注。");return}
      if owner.armNoteReference(self,index:index){ok()}else{problem("无法开始框选，请稍后重试。")}
    case "text":
      guard let text=body["text"] as? String,text.utf8.count<64_000,!text.isEmpty,let board=clipboard else{problem("说明不可用。");return}
      board.clearContents()
      if board.setString(text,forType:.string){ok();if testing{testReceipt?("text",nil)}}
      else{problem("未能复制说明，请手动选择。")}
    case "image","save":
      guard let s=body["image"] as? String,s.utf8.count<92_000_000,let data=Data(base64Encoded:s),
            data.starts(with:[137,80,78,71,13,10,26,10]),validatedImage(data) != nil else{problem("合成图生成失败，请缩小范围。");return}
      if op=="save"{result(save(data));return}
      guard let board=clipboard,owner.copyPNG(data,to:board) else{problem("复制未成功，试试保存 PNG。");return}
      didCopy=true;ok()
      if testing {testReceipt?("image",data)}
    case "remember" where !inline && didCopy:
      owner.rememberNotes(self);ok()
    case "finish" where inline && didCopy:
      ok();DispatchQueue.main.async{[weak self] in if let self,self.didCopy{owner.finishNotes(self)}}
    case "back" where inline:ok();DispatchQueue.main.async{[weak self] in if let self{owner.returnToCrop(self)}}
    case "close" where !inline:ok();DispatchQueue.main.async{[weak self] in self?.viewer?.performClose(nil)}
    default:problem("暂时无法完成这个操作。")
    }
  }
}
