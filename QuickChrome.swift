import AppKit

final class SnapPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  // A screenshot normally covers menus. macOS draws the Pinyin candidate
  // panel below both that level and the pinned-image editor. Keep this same
  // panel over ordinary windows while editing, then restore its exact level.
  private var levelBeforeTyping:NSWindow.Level?
  func syncTextInputLevel() {
    guard let editor=contentView as? QuickView else {return}
    let typing=firstResponder is NSTextView || editor.comments?.editingText==true
    if typing {
      if levelBeforeTyping==nil && level.rawValue>NSWindow.Level.floating.rawValue {
        levelBeforeTyping=level
        level = .floating
      }
    } else if let saved=levelBeforeTyping {
      levelBeforeTyping=nil
      level=saved
    }
  }
  @discardableResult override func makeFirstResponder(_ responder:NSResponder?)->Bool {
    let accepted=super.makeFirstResponder(responder)
    if accepted {syncTextInputLevel()}
    return accepted
  }
  let toolbarHints=ToolbarHints()
  override func orderOut(_ sender:Any?) {
    toolbarHints.dismiss()
    super.orderOut(sender)
  }
  override func sendEvent(_ event:NSEvent) {
    switch event.type {
    case .leftMouseDown,.rightMouseDown,.otherMouseDown,.leftMouseDragged,.scrollWheel,.magnify,.keyDown:
      toolbarHints.dismiss()
    default:break
    }
    // Route trackpad input before normal responder/child-window dispatch.
    // A nonactivating pin need not be key, and a hover strip may be above it.
    if event.type == .magnify || event.type == .scrollWheel,
       let pin=(contentView as? PinSurface) ?? (parent?.contentView as? PinSurface),
       pin.window?.ignoresMouseEvents==false {
      if event.type == .magnify {pin.magnify(with:event)}
      else {pin.scrollWheel(with:event)}
      return
    }
    super.sendEvent(event)
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let editor = contentView as? QuickView, editor.equivalent(event) { return true }
    if let pin=contentView as? PinSurface,pin.performKeyEquivalent(with:event) {return true}
    return super.performKeyEquivalent(with: event)
  }
}

class SnapSurface: NSView {
  override var isFlipped: Bool { true }
  var dark: Bool { effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua }
  var corner: CGFloat = 11
  override func draw(_ dirtyRect: NSRect) {
    let shape = NSBezierPath(roundedRect: bounds.insetBy(dx:0.5,dy:0.5),xRadius:corner,yRadius:corner)
    (dark ? NSColor(srgbRed:0.144,green:0.147,blue:0.158,alpha:0.992) : NSColor(white:1,alpha:0.99)).setFill()
    shape.fill()
    (dark ? NSColor.white.withAlphaComponent(0.19) : NSColor.black.withAlphaComponent(0.12)).setStroke()
    shape.lineWidth = 1; shape.stroke()
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance();needsDisplay = true
  }
  func lift() {
    let s = NSShadow()
    s.shadowOffset = NSSize(width:0,height:-3);s.shadowBlurRadius = 12
    s.shadowColor = NSColor.black.withAlphaComponent(0.24)
    wantsLayer = true; shadow = s
  }
}

final class SnapButton: NSButton {
  var hint:String="" {didSet{if hint != oldValue {setAccessibilityLabel(hint)}}}
  var run: (() -> Void)?
  var selected = false { didSet { needsDisplay = true } }
  var prominent = false { didSet { needsDisplay = true } }
  var tint: NSColor?
  var keycap=false
  var secondaryControl=false
  var glyph: String = "" { didSet { needsDisplay = true } }
  var caption: String = "" { didSet { needsDisplay = true } }
  var dot: NSColor? { didSet { needsDisplay = true } }
  private var over = false
  private var tracker: NSTrackingArea?
  init(_ symbol:String = "", _ label:String = "", width: CGFloat = 31, help:String = "", run:(() -> Void)? = nil) {
    super.init(frame:.init(x:0,y:0,width:width,height:31))
    self.glyph = symbol;self.caption = label;self.run = run
    title = label;isBordered = false;focusRingType = .none
    self.target = self;action = #selector(fire)
    hint = help.isEmpty ? label : help
    toolTip = hint
    setAccessibilityLabel(hint)
    setButtonType(.momentaryChange)
  }
  required init?(coder:NSCoder) { fatalError() }
  @objc private func fire() { if isEnabled { run?() } }
  override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracker { removeTrackingArea(tracker) }
    let area = NSTrackingArea(rect:.zero, options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil)
    addTrackingArea(area);tracker = area
  }
  override func mouseEntered(with event:NSEvent) {
    over=true;needsDisplay=true
    (window as? SnapPanel)?.toolbarHints.enter(self)
  }
  override func mouseExited(with event:NSEvent) {
    over=false;needsDisplay=true
    (window as? SnapPanel)?.toolbarHints.exit(self)
  }
  override func viewDidHide(){
    super.viewDidHide();over=false
    (window as? SnapPanel)?.toolbarHints.exit(self)
  }
  override func draw(_ dirtyRect: NSRect) {
    let dark = effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
    let accent = dark ? NSColor(srgbRed:0.43,green:0.71,blue:1,alpha:1) : .snapBlue
    // Resolve symbol colors at draw time, after the window has its appearance.
    let gray:CGFloat=dark ? 0.68:0.43
    let normal=secondaryControl ? NSColor(srgbRed:gray,green:gray,blue:gray,alpha:1) : (tint ?? .labelColor)
    let fg = !isEnabled ? NSColor.disabledControlTextColor : prominent ? .white : selected ? accent : normal
    let fill = prominent ? NSColor.snapBlue : selected ? accent.withAlphaComponent(dark ? 0.20:0.11) :
      (over || isHighlighted) && isEnabled ? NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.14:0.075) : .clear
    fill.setFill()
    NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:6,yRadius:6).fill()
    if keycap && !prominent {
      let path=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:6,yRadius:6)
      if !(over || isHighlighted) {NSColor.labelColor.withAlphaComponent(0.045).setFill();path.fill()}
      NSColor.separatorColor.setStroke();path.lineWidth=0.65;path.stroke()
    }
    if let dot {
      let path=NSBezierPath(ovalIn:NSRect(x:round(bounds.midX-8),y:round(bounds.midY-8),width:16,height:16))
      dot.setFill();path.fill()
      NSColor.labelColor.withAlphaComponent(0.19).setStroke();path.lineWidth=1;path.stroke()
      if selected {
        let ring=NSBezierPath(ovalIn:path.bounds.insetBy(dx:-2,dy:-2))
        accent.setStroke();ring.lineWidth=1.5;ring.stroke()
      }
      return
    }
    let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:13,weight:prominent ? .semibold:.medium),.foregroundColor:fg]
    let sz = (caption as NSString).size(withAttributes:attrs)
    let symW:CGFloat = glyph.isEmpty ? 0 : SnapIcon.side
    let gap:CGFloat = !caption.isEmpty && symW > 0 ? 5 : 0
    var left = round((bounds.width-sz.width-gap-symW)*0.5)
    if !glyph.isEmpty {
      let disclosure=glyph=="chevron.down" && !caption.isEmpty
      let x=disclosure ? left+ceil(sz.width)+gap:left
      SnapIcon.draw(glyph,at:NSPoint(x:x,y:round(bounds.midY-SnapIcon.side/2)),tint:fg)
      if !disclosure {left += symW+gap}
    }
    if !caption.isEmpty { (caption as NSString).draw(at:.init(x:round(left),y:round((bounds.height-sz.height)/2)),withAttributes:attrs) }
  }
}

func snapLabel(_ text:String, _ size: CGFloat=13, _ weight:NSFont.Weight = .regular, muted:Bool = false) -> NSTextField {
  let t = NSTextField(labelWithString:text)
  t.font = .systemFont(ofSize:size,weight:weight);t.textColor = muted ? .secondaryLabelColor : .labelColor
  t.lineBreakMode = .byTruncatingTail
  return t
}

final class SnapGrip: NSView {
  var hint=""
  override func mouseEntered(with event:NSEvent){(window as? SnapPanel)?.toolbarHints.enter(self)}
  override func mouseExited(with event:NSEvent){(window as? SnapPanel)?.toolbarHints.exit(self)}
  var travel: ((CGFloat,CGFloat)->Void)?
  var start = NSPoint.zero
  override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
  override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
  // The grip moves its own window. Measure both events in screen coordinates.
  override func mouseDown(with event:NSEvent) {
    start=window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
  }
  override func mouseDragged(with event:NSEvent) {
    let p=window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
    travel?(p.x-start.x,start.y-p.y);start=p
  }
  override func draw(_ dirtyRect:NSRect) {
    SnapIcon.draw("grip",at:NSPoint(x:floor(bounds.midX-8),y:round(bounds.midY-8)),tint:.tertiaryLabelColor)
  }
}

final class SnapStrip: SnapSurface {
  var compact=false
  private var current: CGFloat=5
  override init(frame:NSRect) { super.init(frame:frame) }
  required init?(coder:NSCoder) { fatalError() }
  override func viewDidHide(){
    super.viewDidHide()
    (window as? SnapPanel)?.toolbarHints.exit(self)
  }
  func add(_ item:NSView, pad:CGFloat = 1) {
    if let button=item as? SnapButton {button.toolTip=nil}
    if let grip=item as? SnapGrip {
      grip.hint=grip.toolTip ?? "拖动工具条";grip.toolTip=nil
      grip.setAccessibilityLabel(grip.hint)
      grip.addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:grip,userInfo:nil))
    }
    let h:CGFloat=compact ? 37:43
    if compact && item is SnapButton {
      item.setFrameSize(.init(width:item.frame.width==31 ? 27:item.frame.width,height:29))
    }
    item.setFrameOrigin(NSPoint(x:current,y:round((h-item.frame.height)/2)))
    current += item.frame.width+pad
    addSubview(item)
    setFrameSize(NSSize(width:current+4,height:h))
  }
  func divide() {
    let line=NSBox(frame:NSRect(x:0,y:0,width:1,height:18));line.boxType = .separator
    current += 4;add(line,pad:5)
  }
}
