import SwiftUI
import AppKit

private final class IslandContent:NSView {
  override var isFlipped:Bool {true}
}
private final class IslandHost:NSHostingView<ClipBrowser> {
  override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
}
final class HistoryPanel:NSPanel {
  let docked:Bool
  let geometry:NotchGeometry
  let anchor:NSPoint
  let maximum:NSSize
  let compact:NSSize
  let bodySize:NSSize
  private let outline=CAShapeLayer()
  private let shell=IslandContent()
  private let store:ClipStore
  private var clock:Timer?
  private var hoverTimer:Timer?
  private var hover=NotchHover()
  private var presentation:CGFloat=0
  private(set) var full=false
  private(set) var automatic=false
  private(set) var nav:ClipNavigation?
  private var browser:NSView?
  var onAction:((String)->Void)?
  private weak var owner:Delegate?
  override var canBecomeKey:Bool {full}
  override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect{
    docked ? frameRect:super.constrainFrameRect(frameRect,to:screen)
  }
  init(owner:Delegate,screen:NSScreen,docked:Bool){
    self.docked=docked;store=owner.clips
    let g=NotchGeometry(screen)
    geometry=g
    let f=screen.visibleFrame
    let contentWidth:CGFloat=docked ? min(screen.frame.width-44,max(744,g.cutout.width+536)):min(f.width-24,store.enabled ? 744:380)
    bodySize=NSSize(width:contentWidth,height:store.enabled ? 256:282)
    // Keep the sensor between the two header groups. Move the header below it
    // if there isn't enough room on both sides.
    let extra:CGFloat=docked && g.hasCamera && (contentWidth<g.cutout.width+536 || g.cutout.height>44) ? g.cutout.height:0
    maximum=NSSize(width:round(contentWidth)+(docked ? 24:0),height:round(bodySize.height+extra))
    compact=docked ? NSSize(width:round(g.cutout.width)+10,height:round(g.cutout.height)):NSSize(width:72,height:23)
    let cx=owner.item?.button?.window?.frame.midX ?? f.midX
    let center=docked ? g.cutout.midX:min(f.maxX-maximum.width/2-10,max(f.minX+maximum.width/2+10,cx))
    anchor=NSPoint(x:center,y:docked ? screen.frame.maxY:f.maxY-6)
    super.init(contentRect:NSRect(x:center-compact.width/2,y:anchor.y-compact.height,width:compact.width,height:compact.height),
               styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    self.owner=owner
    isReleasedWhenClosed=false;isOpaque=false;backgroundColor = .clear;hasShadow=true
    animationBehavior = .none;hidesOnDeactivate=false
    level=docked ? NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1):.statusBar
    appearance=NSAppearance(named:.darkAqua)
    collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
    shell.wantsLayer=true;contentView=shell
    shell.layer?.backgroundColor=NSColor.black.cgColor
    shell.layer?.masksToBounds=true
    if docked {
      outline.fillColor=NSColor.black.cgColor
      shell.layer?.mask=outline
    }else{
      shell.layer?.cornerCurve = .continuous
      shell.layer?.borderColor=NSColor.white.withAlphaComponent(0.14).cgColor
      shell.layer?.borderWidth=0.75
    }
    onAction={[weak owner] command in owner?.historyAction(command)}
    paint(compact,progress:0)
    // No transparent hit window, event tap, keyboard listener or accessibility permission.
    if docked && !testing {
      let watcher=Timer(timeInterval:0.075,repeats:true){[weak self,weak owner] timer in
        guard let self,let owner else{timer.invalidate();return}
        self.track(NSEvent.mouseLocation,now:ProcessInfo.processInfo.systemUptime,
                   blocked:owner.trackingStatusMenu || NSEvent.pressedMouseButtons != 0 || NSApp.modalWindow != nil)
      }
      watcher.tolerance=0.012
      hoverTimer=watcher;RunLoop.main.add(watcher,forMode:.common)
    }
  }
  func track(_ point:NSPoint,now:TimeInterval,blocked:Bool=false){
    guard docked,!full || automatic else{return}
    let near=geometry.trigger.contains(point)
    let inside=frame.insetBy(dx:-3,dy:-4).contains(point)
    switch hover.update(now,atEdge:near,inPanel:inside,open:full,blocked:blocked) {
    case .open:store.readChanges();reveal(fromHover:true)
    case .close:fold(block:false)
    case .none:break
    }
  }
  func reveal(fromHover:Bool=false){
    automatic=fromHover
    if full {if !fromHover {makeKeyAndOrderFront(nil)};return}
    full=true;ignoresMouseEvents=false
    let navigation=ClipNavigation(store,pin:{[weak self] item in
      guard let self,self.full else{return}
      self.owner?.pinHistory(item,from:self)
    },action:{[weak self] cmd in self?.onAction?(cmd)})
    nav=navigation
    browser?.removeFromSuperview()
    let host=IslandHost(rootView:ClipBrowser(store:store,nav:navigation))
    host.sizingOptions=[];host.setFrameSize(bodySize);host.alphaValue=0
    shell.addSubview(host);browser=host
    if fromHover {orderFrontRegardless()}else{makeKeyAndOrderFront(nil)}
    animate(to:maximum,open:true,duration:0.30)
  }
  func fold(block:Bool=true){
    guard full else{return}
    full=false;automatic=false;ignoresMouseEvents=true
    hover.reset(block:block)
    animate(to:compact,open:false,duration:0.22)
  }
  private func paint(_ size:NSSize,progress:CGFloat){
    let w=round(size.width),h=round(size.height)
    presentation=progress
    CATransaction.begin();CATransaction.setDisableActions(true)
    setFrame(NSRect(x:round(anchor.x-w/2),y:anchor.y-h,width:w,height:h),display:false)
    if docked {
      let shoulder=min(h/3,5+7*progress)
      outline.frame=shell.bounds
      outline.path=NotchShape(topCornerRadius:shoulder,bottomCornerRadius:min(h/2,9+20*progress)).path(in:shell.bounds).cgPath
    }else{
      shell.layer?.cornerRadius=min(h/2,18+12*progress)
    }
    browser?.frame=NSRect(x:round((w-bodySize.width)/2),y:maximum.height-bodySize.height-12*(1-progress),width:bodySize.width,height:bodySize.height)
    browser?.alphaValue=min(1,max(0,(progress-0.48)*2))
    CATransaction.commit()
    shell.needsDisplay=true;invalidateShadow()
  }

  private func animate(to target:NSSize,open:Bool,duration:Double){
    clock?.invalidate()
    let start=frame.size,begin=ProcessInfo.processInfo.systemUptime,p=presentation
    let end:CGFloat=open ? 1:0
    let reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if reduced || target==start {
      paint(target,progress:end);finish();return
    }
    let timer=Timer(timeInterval:1.0/60,repeats:true){[weak self] timer in
      guard let self else{timer.invalidate();return}
      let t=min(1,(ProcessInfo.processInfo.systemUptime-begin)/duration)
      let (size,progress)=Self.interpolate(start,target,p,end,t)
      self.paint(size,progress:progress)
      if t>=1 {timer.invalidate();self.finish()}
    }
    clock=timer;RunLoop.main.add(timer,forMode:.common)
  }
  static func interpolate(_ a:NSSize,_ b:NSSize,_ p:CGFloat,_ end:CGFloat,_ t:Double)->(NSSize,CGFloat) {
    // Widen slightly ahead of the content, reversing the order on collapse.
    let q=1-pow(1-t,3),r=1-pow(1-t,4)
    let x=b.width>a.width ? r:q,y=b.width>a.width ? q:r
    return (.init(width:a.width+(b.width-a.width)*x,height:a.height+(b.height-a.height)*y),p+(end-p)*q)
  }
  private func finish(){
    if !full {
      orderOut(nil)
      browser?.removeFromSuperview();browser=nil;nav=nil
    }
  }
  func dispose(){
    clock?.invalidate();hoverTimer?.invalidate();full=false
    orderOut(nil);browser?.removeFromSuperview();browser=nil;nav=nil
  }
  override func resignKey(){super.resignKey();if full{fold()}}
  override func cancelOperation(_ sender:Any?){fold()}
  override func sendEvent(_ event:NSEvent){
    if event.type == .keyDown && full {
      switch event.keyCode {
      case 123:nav?.move(-1);return
      case 124:nav?.move(1);return
      case 36,76:nav?.accept();return
      case 3 where event.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty:
        nav?.pinSelected();return
      case 53:fold();return
      default:break
      }
    }
    super.sendEvent(event)
  }
}
extension Delegate {
  func applyHistoryPreferences(){
    let board:NSPasteboard?=preferences.historyEnabled ? (testing ? testBoard:NSPasteboard.general) : nil
    clips.configure(board,watch:!testing)
    syncIsland();updateStatus()
  }
  func syncIsland(){
    historyPanel?.dispose();historyPanel=nil
    guard !busy,clips.enabled,preferences.historyRoute != "menu",let screen=NSScreen.screens.first(where:{$0.safeAreaInsets.top>0}) ?? NSScreen.screens.first else{return}
    let panel=HistoryPanel(owner:self,screen:screen,docked:true)
    historyPanel=panel
  }
  func openHistory(){
    guard !busy,let screen=pointerScreen else{return}
    clips.readChanges()
    if historyPanel?.docked != true {
      historyPanel?.dispose()
      historyPanel=HistoryPanel(owner:self,screen:screen,docked:false)
    }
    historyPanel?.reveal()
  }
  func historyAction(_ command:String){
    historyPanel?.fold()
    switch command {
    case "settings":show();call("history")
    case "enable":
      var next=preferences;next.keepHistory=true
      changePreferences(next.script)
      if view != nil {call("historyOn")}
      openHistory()
    case "copied":if preferences.hints {pulse("已复制",duration:0.7)}
    case "failed":pulse("复制失败，请重试",error:true)
    default:break
    }
  }
}
