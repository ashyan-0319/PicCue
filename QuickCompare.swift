import AppKit
import WebKit
import UniformTypeIdentifiers

final class ComparisonSource {
  let pixels:CGImage
  weak var pin:SnapPanel?
  init(_ image:CGImage){pixels=image}
  init?(_ panel:SnapPanel){
    guard let surface=panel.contentView as? PinSurface,panel.isVisible else{return nil}
    pin=panel;pixels=surface.source
  }
}
extension Delegate {
  func comparePin(_ pin:SnapPanel) {
    guard !busy,pins.contains(pin),let first=ComparisonSource(pin),let frame=(pin.screen ?? pointerScreen)?.visibleFrame else{return}
    if let current=comparison,current.isVisible || current.needsSecond {
      if current.uses(pin){current.reveal()}else{current.accept(pin,at:1)}
      return
    }
    let others=pins.filter{$0 !== pin && $0.isVisible}
    startComparison(first,second:others.count==1 ? ComparisonSource(others[0]):nil,frame:frame)
  }
  func startComparison(_ first:ComparisonSource,second:ComparisonSource?=nil,frame:NSRect){
    // Only an explicit Compare action can fill the pending slot.
    if let current=comparison,current.needsSecond,!current.capturing {
      current.replace(first,at:1);current.reveal();return
    }
    comparison?.close()
    let window=PinComparison(owner:self,frame:frame)
    comparison=window
    window.present(first,second)
  }
  func captureSecond(){
    guard let w=comparison,!busy,!w.capturing else{return}
    w.capturing=true;w.orderOut(nil);refreshPinChoices()
    if testing {return}
    capture("comparison")
    if !busy {w.capturing=false;w.reveal()}
  }
  func finishComparisonCapture(_ image:CGImage?){
    let w=comparison
    releaseOverlay(restore:false)
    guard let w,w.capturing else{return}
    w.capturing=false
    if let image {w.replace(ComparisonSource(image),at:1)}
    w.reveal()
  }
  func refreshPinChoices(){
    for pin in pins {
      guard let s=pin.contentView as? PinSurface else{continue}
      s.hideControls();s.needsDisplay=true
    }
  }
  func showPinMenu(){
    guard let w=comparison,w.isVisible else{return}
    let menu=NSMenu()
    menu.addItem(.sectionHeader(title:"选择另一张贴图"))
    for (index,other) in pins.enumerated().reversed() where other.isVisible && !w.uses(other) {
      guard let s=other.contentView as? PinSurface else{continue}
      let im=s.source
      let item=menu.addItem(withTitle:"贴图 \(index+1)    \(im.width) × \(im.height)",action:#selector(choosePair(_:)),keyEquivalent:"")
      let scale=min(76/CGFloat(im.width),50/CGFloat(im.height))
      item.image=NSImage(cgImage:im,size:NSSize(width:CGFloat(im.width)*scale,height:CGFloat(im.height)*scale))
      item.representedObject=other;item.target=self
    }
    if menu.items.count==1 {menu.addItem(withTitle:"没有其他可见贴图",action:nil,keyEquivalent:"")}
    menu.popUp(positioning:nil,at:w.web.convert(w.mouseLocationOutsideOfEventStream,from:nil),in:w.web)
  }
  @objc func choosePair(_ item:NSMenuItem) {
    guard let pin=item.representedObject as? SnapPanel else{return}
    comparison?.accept(pin,at:1)
  }
}

private final class PairMessages:NSObject,WKScriptMessageHandlerWithReply {
  weak var target:PinComparison?
  func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage,
      replyHandler reply:@escaping(Any?,String?)->Void) {
    guard let target,target.web === message.webView,message.frameInfo.isMainFrame,
          message.frameInfo.request.url?.standardizedFileURL==target.page.standardizedFileURL,
          let owner=target.owner,owner.comparison===target,target.loaded,!target.capturing,
          let data=message.body as? String else{reply(false,nil);return}
    if ["capture","pins","later","file"].contains(data) {
      reply(true,nil)
      DispatchQueue.main.async{[weak target] in
        guard let target,let d=target.owner,d.comparison===target else{return}
        guard !d.busy,target.isVisible,target.attachedSheet==nil else{return}
        switch data {
        case "capture":d.captureSecond()
        case "pins":d.showPinMenu()
        case "later":target.putAside()
        case "file":target.chooseFile()
        default:break
        }
      }
      return
    }
    if data=="swap" {target.swapSources();reply(true,nil);return}
    guard !target.needsSecond,data.utf8.count<75_000_000,
          let raw=Data(base64Encoded:data),validatedImage(raw) != nil,
          let board=testing ? owner.testBoard:NSPasteboard.general else{reply(false,nil);return}
    reply(owner.copyPNG(raw,to:board),nil)
  }
}

final class PinComparison:NSWindow,WKNavigationDelegate {
  weak var owner:Delegate?
  let page:URL,web:WKWebView
  var loaded=false
  init(owner:Delegate,frame:NSRect){
    self.owner=owner
    page=owner.root.appendingPathComponent("Compare/index.html")
    let c=WKWebViewConfiguration(),handler=PairMessages()
    c.websiteDataStore = .nonPersistent()
    c.preferences.javaScriptCanOpenWindowsAutomatically=false
    c.userContentController.addScriptMessageHandler(handler,contentWorld:.page,name:"comparison")
    web=WKWebView(frame:.zero,configuration:c)
    let size=NSSize(width:min(930,frame.width-72),height:min(572,frame.height-88))
    super.init(contentRect:.init(origin:.zero,size:size),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    handler.target=self
    title="截图对比";titlebarSeparatorStyle = .none
    isReleasedWhenClosed=false;minSize = .init(width:480,height:340)
    level = .floating;collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
    setFrameOrigin(.init(x:round(frame.midX-self.frame.width/2),y:round(frame.midY-self.frame.height/2)))
    web.navigationDelegate=self
    web.allowsMagnification=false
    web.underPageBackgroundColor = .windowBackgroundColor
    contentView=web
  }
  private var sources=[ComparisonSource]()
  private var generation=0
  private var pageReady=false
  var capturing=false
  var needsSecond:Bool {sources.count==1}
  func uses(_ pin:SnapPanel)->Bool {sources.contains{$0.pin===pin}}
  func present(_ first:ComparisonSource,_ second:ComparisonSource?){
    sources=[first,second].compactMap{$0}
    web.loadFileURL(page,allowingReadAccessTo:page.deletingLastPathComponent().deletingLastPathComponent())
    reveal()
  }
  func reveal(){
    guard !capturing else{return}
    NSApp.activate(ignoringOtherApps:true)
    if isMiniaturized {deminiaturize(nil)}
    makeKeyAndOrderFront(nil);makeFirstResponder(web)
    owner?.refreshPinChoices();owner?.updateStatus()
    updatePins()
  }
  func updatePins(){
    guard needsSecond,loaded,let owner else{return}
    let available=owner.pins.contains{$0.isVisible && !uses($0)}
    web.callAsyncJavaScript("document.getElementById('pins').hidden = !available",arguments:["available":available],in:nil,in:.page,completionHandler:nil)
  }
  func putAside(){
    guard attachedSheet==nil,!capturing,!isMiniaturized else{return}
    if styleMask.contains(.fullScreen) {orderOut(nil)}else{miniaturize(nil)}
    owner?.refreshPinChoices()
  }
  func chooseFile(){
    guard !testing,needsSecond,attachedSheet==nil else{return}
    let dialog=NSOpenPanel()
    dialog.canChooseDirectories=false;dialog.allowsMultipleSelection=false
    dialog.allowedContentTypes=[.png,.jpeg,.tiff,.heic,.webP]
    dialog.prompt="加入对比"
    dialog.beginSheetModal(for:self){[weak self] response in
      guard response == .OK,let self,let url=dialog.url else{return}
      self.importSecond(QuickNotes.fileData(url))
    }
  }
  func pasteSecond(){
    guard needsSecond,attachedSheet==nil,let board=testing ? owner?.testBoard:NSPasteboard.general else{return}
    let version=board.changeCount
    let protected=["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","com.agilebits.onepassword"]
    guard !(board.types ?? []).contains(where:{protected.contains($0.rawValue)}) else{
      web.evaluateJavaScript("notice('无法粘贴标为敏感或临时的内容')");return
    }
    var data=board.data(forType:.png) ?? board.data(forType:.tiff)
    if data==nil,let str=board.string(forType:.fileURL),let url=URL(string:str){data=QuickNotes.fileData(url)}
    importSecond(version==board.changeCount ? data:nil)
  }
  func importSecond(_ data:Data?){
    guard owner?.comparison===self,needsSecond,!capturing,owner?.busy==false else{return}
    guard let data,let image=validatedImage(data) else{
      web.evaluateJavaScript("notice('无法读取图片，请换一张本机图片')");return
    }
    replace(ComparisonSource(image),at:1);reveal()
  }
  func dismissIfUsing(_ pin:SnapPanel){if uses(pin) {close()}}
  func dropSide(at p:NSPoint)->Int?{
    guard isVisible,!capturing,let view=contentView else{return nil}
    let area=convertToScreen(view.bounds)
    guard area.contains(p) else{return nil}
    return needsSecond || p.x>=area.midX ? 1:0
  }
  private var lastHighlight:Int?
  func highlight(_ side:Int?){
    guard lastHighlight != side else{return}
    lastHighlight=side
    web.callAsyncJavaScript("showDrop(index)",arguments:["index":side ?? -1],in:nil,in:.page,completionHandler:nil)
  }
  func accept(_ pin:SnapPanel,at index:Int){
    guard let owner,!owner.busy,owner.pins.contains(pin),let source=ComparisonSource(pin) else{return}
    if let previous=sources.firstIndex(where:{$0.pin===pin}){
      if previous != index && !needsSecond {web.evaluateJavaScript("document.getElementById('swap').click()")}
      else {web.evaluateJavaScript("notice('这张贴图已在面板里')")}
    }else {replace(source,at:index)}
    reveal()
  }
  func swapSources(){if sources.count==2 {sources.reverse()}}
  func replace(_ source:ComparisonSource,at index:Int){
    if needsSecond {sources.append(source)}else{sources[index]=source}
    owner?.updateStatus();owner?.refreshPinChoices()
    if pageReady {renderPair()}
  }
  override func close(){
    web.navigationDelegate=nil;web.stopLoading()
    if owner?.comparison===self {owner?.comparison=nil;owner?.refreshPinChoices();owner?.updateStatus()}
    super.close()
  }
  override func sendEvent(_ e:NSEvent){
    if e.type == .magnify,loaded,!needsSecond,!capturing {
      let delta=e.magnification
      guard delta.isFinite,delta != 0,!e.phase.contains(.cancelled) else{return}
      let point=web.convert(e.locationInWindow,from:nil)
      let args:[String:Any]=["factor":max(0.1,1+delta),"x":point.x,"y":web.isFlipped ? point.y:web.bounds.height-point.y]
      web.callAsyncJavaScript("zoomAt(factor,x,y)",arguments:args,in:nil,in:.page,completionHandler:nil)
      return
    }
    if e.type == .keyDown && e.keyCode==53 && attachedSheet==nil {if needsSecond {putAside()}else{close()};return}
    super.sendEvent(e)
  }
  override func performKeyEquivalent(with event:NSEvent)->Bool {
    if event.modifierFlags.intersection([.command,.option,.control,.shift]) == .command {
      switch event.charactersIgnoringModifiers?.lowercased(){
      case "m":if !event.isARepeat {putAside()};return true
      case "v" where needsSecond:pasteSecond();return true
      case "o" where needsSecond:chooseFile();return true
      case "w":close();return true
      case "c":web.evaluateJavaScript("document.getElementById('copy').click()");return true
      default:break
      }
    }
    return super.performKeyEquivalent(with:event)
  }
  func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,
    decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
    decisionHandler(action.targetFrame?.isMainFrame==true && action.navigationType == .other &&
      action.request.url?.standardizedFileURL==page.standardizedFileURL ? .allow:.cancel)
  }
  func failed(){
    guard let owner,owner.comparison===self else{return}
    close();owner.pulse("无法打开对比，请重试或缩小截图范围",error:true)
  }
  func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){failed()}
  func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){failed()}
  func webViewWebContentProcessDidTerminate(_ webView:WKWebView){failed()}
  func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
    pageReady=true;renderPair()
  }
  private func renderPair(){
    guard let owner else{return}
    generation+=1;loaded=false
    let token=generation,images=sources.map{$0.pixels},theme=owner.preferences.theme,size=owner.preferences.size
    let available=owner.pins.contains{$0.isVisible && !uses($0)}
    DispatchQueue.global(qos:.userInitiated).async { [weak self] in
      let pair=images.compactMap{png($0)?.base64EncodedString()}
      DispatchQueue.main.async {
        guard let self,self.owner?.comparison===self,self.generation==token else{return}
        guard pair.count==images.count else{self.failed();return}
        self.web.callAsyncJavaScript("return await startPair(images,theme,size,available)",arguments:["images":pair,"theme":theme,"size":size,"available":available],in:nil,in:.page){[weak self] result in
          guard let self,self.generation==token else{return}
          if case .success(let value)=result,value as? Bool==true {self.loaded=true;self.updatePins()}
          else {self.failed()}
        }
      }
    }
  }
}
