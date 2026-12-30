import AppKit

// TextKit 1 is shared by the live insertion view and the flattened image.
// Sizes and wrapping use the screenshot's coordinate space, never its pixel scale.
struct CaptionStyle:Equatable {
  var family = ""
  var size:CGFloat = 18
  var bold=false,italic=false,outline=false
  var font:NSFont {
    let system=NSFont.systemFont(ofSize:size,weight:bold ? .bold:.regular)
    if family.isEmpty {return system}
    if family=="monospace" {return .monospacedSystemFont(ofSize:size,weight:bold ? .bold:.regular)}
    let manager=NSFontManager.shared
    return manager.font(withFamily:family,traits:bold ? .boldFontMask:[],weight:bold ? 9:5,size:size) ??
      manager.font(withFamily:family,traits:[],weight:5,size:size) ?? system
  }
  var title:String {
    if family.isEmpty {return "系统字体"}
    if family=="monospace" {return "等宽字体"}
    return NSFontManager.shared.localizedName(forFamily:family,face:nil)
  }
  var inset:NSSize {NSSize(width:4,height:3)}
  var tail:CGFloat {ceil(italic ? size*0.23:1)}
  func attributes(_ ink:NSColor)->[NSAttributedString.Key:Any] {
    var result:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:ink,.ligature:0]
    if italic {result[.obliqueness]=0.20}
    if outline {
      let rgb=ink.usingColorSpace(.sRGB) ?? .black
      let brightness=0.299*rgb.redComponent+0.587*rgb.greenComponent+0.114*rgb.blueComponent
      result[.strokeColor]=brightness>0.59 ? NSColor.black:NSColor.white
      result[.strokeWidth] = -6.5
    }
    return result
  }
}

// Many CJK characters are made of intersecting component paths. A single
// fill-and-stroke pass also outlines the interior joins. Paint underneath
// first and then fill the very same glyphs with TextKit's chosen ink.
private final class CaptionManager:NSLayoutManager {
  override func showCGGlyphs(_ glyphs:UnsafePointer<CGGlyph>,positions:UnsafePointer<CGPoint>,
      count:Int,font:NSFont,textMatrix:CGAffineTransform,attributes:[NSAttributedString.Key:Any],in context:CGContext){
    if attributes[.strokeWidth] != nil && attributes[.strokeColor] != nil {
      context.saveGState()
      context.setTextDrawingMode(.stroke)
      context.setLineJoin(.round)
      super.showCGGlyphs(glyphs,positions:positions,count:count,font:font,textMatrix:textMatrix,attributes:attributes,in:context)
      context.setTextDrawingMode(.fill)
      super.showCGGlyphs(glyphs,positions:positions,count:count,font:font,textMatrix:textMatrix,attributes:attributes,in:context)
      context.restoreGState()
    } else {
      super.showCGGlyphs(glyphs,positions:positions,count:count,font:font,textMatrix:textMatrix,attributes:attributes,in:context)
    }
  }
}

struct CaptionLayout {
  let storage:NSTextStorage, manager:NSLayoutManager, container:NSTextContainer
  let style:CaptionStyle
  let size:NSSize
  init(_ value:String,style:CaptionStyle,ink:NSColor,width:CGFloat) {
    self.style=style
    let store=NSTextStorage(string:value,attributes:style.attributes(ink))
    let lm=CaptionManager()
    let tc=NSTextContainer(containerSize:NSSize(width:max(1,width),height:CGFloat.greatestFiniteMagnitude))
    tc.lineFragmentPadding=0;tc.lineBreakMode = .byWordWrapping
    tc.widthTracksTextView=false;tc.heightTracksTextView=false
    lm.addTextContainer(tc);store.addLayoutManager(lm);lm.ensureLayout(for:tc)
    storage=store;manager=lm;container=tc
    let r=lm.usedRect(for:tc)
    let rows=value.hasSuffix("\n") || value.isEmpty ? lm.extraLineFragmentRect.maxY:r.maxY
    let h=max(lm.defaultLineHeight(for:style.font),max(r.maxY,rows))
    size=NSSize(width:ceil(r.maxX)+style.inset.width*2+style.tail,height:ceil(h)+style.inset.height*2)
  }
  func paint(at p:NSPoint) {
    let range=manager.glyphRange(for:container)
    let origin=p.plus(style.inset.width,style.inset.height)
    manager.drawBackground(forGlyphRange:range,at:origin)
    manager.drawGlyphs(forGlyphRange:range,at:origin)
  }
}

final class SnapCaption:NSTextView {
  weak var host:QuickView?
  private var down:NSPoint?
  private let backing:NSTextStorage
  private let typingUndo=UndoManager()
  override var undoManager:UndoManager? {typingUndo}
  var stringValue:String {
    get {string}
    set {string=newValue;host?.sizeCaption()}
  }
  init() {
    let store=NSTextStorage()
    backing=store
    let lm=CaptionManager(),tc=NSTextContainer(containerSize:NSSize(width:200,height:CGFloat.greatestFiniteMagnitude))
    store.addLayoutManager(lm);lm.addTextContainer(tc)
    super.init(frame:.init(x:0,y:0,width:200,height:32),textContainer:tc)
    tc.widthTracksTextView=false;tc.heightTracksTextView=false
    tc.lineFragmentPadding=0;tc.lineBreakMode = .byWordWrapping
    isHorizontallyResizable=false;isVerticallyResizable=false
    drawsBackground=false;isRichText=false;importsGraphics=false
    allowsUndo=true;usesFontPanel=false;usesRuler=false;isAutomaticTextReplacementEnabled=false
    isAutomaticQuoteSubstitutionEnabled=false;isAutomaticDashSubstitutionEnabled=false
    isAutomaticSpellingCorrectionEnabled=false;isAutomaticLinkDetectionEnabled=false
    isContinuousSpellCheckingEnabled=false;isGrammarCheckingEnabled=false
    setAccessibilityLabel("截图文字。回车确认，Shift 加回车换行，拖动边框移动。")
    toolTip="回车确认　⇧回车换行　拖动边框移动　Esc 取消"
  }
  required init?(coder:NSCoder){fatalError()}
  func format(_ style:CaptionStyle,ink:NSColor){
    guard !hasMarkedText() else{return}
    let r=selectedRange()
    let attributes=style.attributes(ink)
    let all=NSRange(location:0,length:(string as NSString).length)
    textContainerInset=style.inset
    font=style.font;textColor=ink;insertionPointColor=ink
    textStorage?.setAttributes(attributes,range:all)
    setSelectedRange(r)
    typingAttributes=attributes
    needsDisplay=true
  }
  override func didChangeText(){
    super.didChangeText()
    host?.sizeCaption()
    host?.syncUndo()
    DispatchQueue.main.async{[weak self] in self?.host?.syncUndo()}
  }
  override func keyDown(with event:NSEvent){
    if !hasMarkedText(),[36,76].contains(event.keyCode),!event.modifierFlags.intersection([.shift,.option]).isEmpty {
      insertText("\n",replacementRange:selectedRange());return
    }
    super.keyDown(with:event)
    host?.syncUndo()
  }
  override func doCommand(by selector:Selector) {
    guard let host,!hasMarkedText() else {super.doCommand(by:selector);return}
    if selector == #selector(NSResponder.cancelOperation(_:)) {host.finishText(true);return}
    if selector == #selector(NSResponder.insertNewline(_:)) {
      let flags=NSApp.currentEvent?.modifierFlags ?? []
      if !flags.intersection([.shift,.option]).isEmpty {insertText("\n",replacementRange:selectedRange())}
      else {host.finishText()}
      return
    }
    if selector == #selector(NSResponder.insertLineBreak(_:)) || selector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
      insertText("\n",replacementRange:selectedRange());return
    }
    super.doCommand(by:selector)
  }
  override func resetCursorRects(){
    super.resetCursorRects()
    for rect in [NSRect(x:0,y:0,width:bounds.width,height:4),NSRect(x:0,y:bounds.height-4,width:bounds.width,height:4),
                 NSRect(x:0,y:0,width:4,height:bounds.height),NSRect(x:bounds.width-4,y:0,width:4,height:bounds.height)] {
      addCursorRect(rect,cursor:.openHand)
    }
  }
  override func mouseDown(with event:NSEvent){
    let local=convert(event.locationInWindow,from:nil)
    if !hasMarkedText() && !bounds.insetBy(dx:4,dy:4).contains(local) {
      down=event.locationInWindow;NSCursor.closedHand.set();return
    }
    super.mouseDown(with:event)
  }
  override func mouseDragged(with event:NSEvent){
    guard let previous=down,let host else {super.mouseDragged(with:event);return}
    let p=event.locationInWindow
    host.moveCaption(by:NSPoint(x:p.x-previous.x,y:previous.y-p.y))
    down=p
  }
  override func mouseUp(with event:NSEvent){
    if down != nil {down=nil;NSCursor.openHand.set();return}
    super.mouseUp(with:event)
  }

}
