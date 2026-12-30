import AppKit

// Never take clicks, create a text caret or join the screenshot's output pixels.
final class ToolbarLabel:NSView {
  let text:String
  private let caption:NSAttributedString
  init(_ help:String) {
    let parts=help.components(separatedBy:"　")
    text=parts.count==2 ? parts[0]+" ("+parts[1]+")":help
    caption=NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:13),.foregroundColor:NSColor(white:0.13,alpha:1)])
    super.init(frame:NSRect(x:0,y:0,width:ceil(caption.size().width)+12,height:23))
    setAccessibilityElement(false)
  }
  required init?(coder:NSCoder){fatalError()}
  override func hitTest(_ point:NSPoint)->NSView? {nil}
  override func draw(_ dirtyRect:NSRect){
    let shape=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:3,yRadius:3)
    NSColor(white:0.975,alpha:1).setFill();shape.fill()
    NSColor(white:0,alpha:0.19).setStroke();shape.lineWidth=1;shape.stroke()
    caption.draw(at:.init(x:6,y:round((bounds.height-caption.size().height)/2)))
  }
}

// Floating and screen-level panels need their own non-interactive tooltip.
// Only one label is allowed per panel, including secondary editing strips.
final class ToolbarHints {
  private weak var target:NSView?
  private var pending:DispatchWorkItem?
  private(set) var label:ToolbarLabel?
  private var bubble:NSPanel?
  private var lastShown:TimeInterval = -.infinity

  func enter(_ item:NSView) {
    guard item.superview is SnapStrip else{return}
    dismiss()
    target=item
    let work=DispatchWorkItem { [weak self,weak item] in
      guard let self,let item,self.target===item else{return}
      self.present(item)
    }
    pending=work
    let rapid=ProcessInfo.processInfo.systemUptime-lastShown<0.45
    DispatchQueue.main.asyncAfter(deadline:.now()+(rapid ? 0.08:0.30),execute:work)
  }
  func exit(_ item:NSView) {
    if target===item || target?.superview===item {dismiss()}
  }
  func dismiss() {
    pending?.cancel();pending=nil;target=nil
    if let label {
      lastShown=ProcessInfo.processInfo.systemUptime
      if bubble==nil {label.removeFromSuperview()}
      self.label=nil
    }
    guard let panel=bubble else{return}
    bubble=nil
    panel.parent?.removeChildWindow(panel)
    panel.orderOut(nil)
  }
  static func place(_ size:NSSize,button:NSRect,strip:NSRect,inside area:NSRect)->NSRect {
    let x=max(area.minX,min(round(button.midX-size.width/2),area.maxX-size.width))
    let up=strip.maxY+10,down=strip.minY-10-size.height
    let useTop=down<area.minY
    return NSRect(origin:.init(x:x,y:max(area.minY,min(useTop ? up:down,area.maxY-size.height))),size:size)
  }
  private func present(_ item:NSView) {
    guard let win=item.window as? SnapPanel,win.isVisible,!win.ignoresMouseEvents,
          !item.isHiddenOrHasHiddenAncestor,let strip=item.superview as? SnapStrip,
          let screen=win.screen else{return}
    let text=(item as? SnapButton)?.hint ?? (item as? SnapGrip)?.hint ?? ""
    guard !text.isEmpty else{return}
    let button=win.convertToScreen(item.convert(item.bounds,to:nil))
    let bar=win.convertToScreen(strip.convert(strip.bounds,to:nil))
    let area=(NSScreen.screens.first{$0.frame.contains(NSPoint(x:button.midX,y:button.midY))} ?? screen).visibleFrame.insetBy(dx:5,dy:5)
    let surface=ToolbarLabel(text)
    let size=surface.frame.size
    label=surface
    if let editor=win.contentView as? QuickView {
      let visible=win.convertToScreen(editor.convert(editor.bounds,to:nil)).intersection(area)
      let rect=Self.place(size,button:button,strip:bar,inside:visible)
      surface.frame=editor.convert(win.convertFromScreen(rect),from:nil)
      editor.addSubview(surface,positioned:.above,relativeTo:nil)
      return
    }
    let rect=Self.place(size,button:button,strip:bar,inside:area)
    let tip=NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    tip.isReleasedWhenClosed=false;tip.isOpaque=false;tip.backgroundColor = .clear
    tip.hidesOnDeactivate=false;tip.hasShadow=true;tip.ignoresMouseEvents=true
    tip.animationBehavior = .none;tip.level=win.level;tip.appearance=win.effectiveAppearance
    tip.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
    tip.contentView=surface;bubble=tip
    win.addChildWindow(tip,ordered:.above)
  }
}
