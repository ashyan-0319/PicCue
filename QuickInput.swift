import AppKit

extension QuickView {
  var step: QuickStep { QuickStep(rect:selection,marks:marks) }
  func record(_ previous: QuickStep? = nil) {
    revision+=1
    past.append(previous ?? step)
    if past.count > 64 {past.removeFirst()}
    future.removeAll()
  }
  func restore(_ entry: QuickStep) {
    revision+=1
    selection=entry.rect;marks=entry.marks;selectedMark=nil;draft=nil;motion = .idle
    refresh()
  }
  func history(_ redo:Bool) {
    guard motion == .idle else{return}
    if editingCaption {
      guard !caption.hasMarkedText(),let manager=caption.undoManager else{return}
      if redo {if manager.canRedo {manager.redo()}}
      else if manager.canUndo {manager.undo()}
      if editingCaption {caption.format(captionStyle,ink:tone);sizeCaption();window?.makeFirstResponder(caption)}
      syncUndo();return
    }
    if redo {
      guard let s = future.popLast() else{return}
      past.append(step);restore(s)
    } else {
      guard let s = past.popLast() else{return}
      future.append(step);restore(s)
    }
  }
  func perform(_ action:QuickAction) {
    guard motion == .idle,comments==nil else {return}
    if referenceOnly && action != .cancel && action != .reference {return}
    if editingSticker && action == .pin {
      perform(.commitPin)
      return
    }
    if action != .cancel {
      finishText()
      guard caption.isHidden, !selection.isEmpty else{return}
    }
    done?(action)
  }
  var handles:[NSPoint] {
    if editingSticker {return []}
    let r=selection
    return [.init(x:r.minX,y:r.minY),.init(x:r.midX,y:r.minY),.init(x:r.maxX,y:r.minY),
            .init(x:r.maxX,y:r.midY),.init(x:r.maxX,y:r.maxY),.init(x:r.midX,y:r.maxY),
            .init(x:r.minX,y:r.maxY),.init(x:r.minX,y:r.midY)]
  }
  func convertEvent(_ e:NSEvent) -> NSPoint {convert(e.locationInWindow,from:nil).bounded(bounds)}
  override func mouseMoved(with event:NSEvent) {
    guard comments==nil else{return}
    hover=convertEvent(event)
    if !hidePrompt && !tutorial && selection.isEmpty && hover.y>bounds.maxY-82 && abs(hover.x-bounds.midX)<185 {
      hidePrompt=true;needsDisplay=true
    }
    if (magnifying || tool == .eyedropper) && (selection.isEmpty || selection.contains(hover)) {
      pointLens(at:hover)
    } else if (modeWindows || autoTarget || findControls) && selection.isEmpty {
      let next=target(at:hover) ?? .zero
      if next != currentWindow {currentWindow=next;needsDisplay=true}
    } else if sampleColor != nil {sampleColor=nil;needsDisplay=true}
  }
  override func flagsChanged(with event:NSEvent) {
    guard motion == .idle,caption.isHidden,comments==nil else{return}
    magnifying=event.modifierFlags.contains(.option)
    if magnifying {pointLens(at:convertEvent(event))}
    else if tool != .eyedropper {sampleColor=nil;needsDisplay=true}
  }
  override func mouseDown(with event:NSEvent) {
    begin(at:convertEvent(event),clicks:event.clickCount)
  }
  func begin(at p:NSPoint, clicks:Int=1) {
    guard comments==nil else{return}
    if !caption.isHidden {finishText();return}
    if !swatches.isHidden {swatches.isHidden=true;refresh();return}
    window?.makeFirstResponder(self)
    anchor=p;selectedMark=nil;status.isHidden=true
    hidePrompt=true
    if selection.isEmpty {
      if tool == .eyedropper && !tutorial {
        pointLens(at:p)
        if sampleColor != nil {done?(.copyColor)}
        return
      }
      grabbed=step;motion = .pick;return
    }
    if tool == .eyedropper && selection.contains(p) {
      sampleColor=shot.color(at:p,marks:marks)
      if sampleColor != nil {perform(.copyColor)}
      choose(.select);return
    }
    grabbed=step
    if let i=handles.firstIndex(where:{hypot($0.x-p.x,$0.y-p.y)<=7}) {
      sizing=i;motion = .adjust;return
    }
    if !selection.contains(p) {
      if editingSticker {say("回车更新贴图，Esc 放弃本次修改。");return}
      if selection.insetBy(dx:-5,dy:-5).contains(p) {motion = .move;return}
      if !marks.isEmpty {
        say("拖动边角可调整选区，按 V 可移动，Esc 取消。");return
      }
      movedBar=nil;motion = .pick;return
    }
    let hit=marks.indices.reversed().first(where:{marks[$0].hits(p)})
    if let i=hit,(clicks==2 || tool == .text),marks[i].kind == .text {
      tone=marks[i].color;thickness=marks[i].line;startText(marks[i].a,index:i,caret:p);return
    }
    if clicks==2 && hit==nil && [.arrow,.line,.rect,.ellipse,.pen].contains(tool) {
      perform(confirmAction);return
    }
    switch tool {
    case .select:
      selectedMark=hit
      if let i=hit {tone=marks[i].color;thickness=marks[i].line;if marks[i].kind == .text {captionStyle=marks[i].captionStyle};motion = .moveMark}
      else if clicks == 2 {perform(confirmAction)}
      else if !editingSticker {motion = .move}
    case .number:
      let n=(marks.filter{$0.kind == .number}.compactMap{Int($0.value)}.max() ?? 0)+1
      let q=selection.width>=24 && selection.height>=24 ? p.bounded(selection.insetBy(dx:12,dy:12)):p
      record();marks.append(QuickMark(kind:.number,a:q,b:q,color:tone,line:thickness,value:String(n)))
    case .text: startText(p)
    default:
      motion = .draw
      draft = QuickMark(kind:tool,a:p,b:p,color:tone,line:thickness,path:[p])
    }
    needsDisplay=true
    if motion == .idle {refresh()}
  }
  override func mouseDragged(with event:NSEvent) { move(to:convertEvent(event),locked:event.modifierFlags.contains(.shift)) }
  func move(to p:NSPoint,locked:Bool=false) {
    guard let saved=grabbed else{return}
    let start=saved.rect, q=p.bounded(selection), dx=p.x-anchor.x,dy=p.y-anchor.y
    switch motion {
    case .idle:return
    case .pick: selection=anchor.rect(to:p)
    case .adjust:
      var a=NSPoint(x:start.minX,y:start.minY),b=NSPoint(x:start.maxX,y:start.maxY)
      if [0,6,7].contains(sizing) {a.x=min(p.x,b.x-8)}
      if [2,3,4].contains(sizing) {b.x=max(p.x,a.x+8)}
      if [0,1,2].contains(sizing) {a.y=min(p.y,b.y-8)}
      if [4,5,6].contains(sizing) {b.y=max(p.y,a.y+8)}
      selection=a.rect(to:b)
    case .move:
      let x=min(bounds.maxX-start.maxX,max(-start.minX,dx)),y=min(bounds.maxY-start.maxY,max(-start.minY,dy))
      selection=start.offsetBy(dx:x,dy:y)
      // Changing the crop must not move a privacy cover away from its pixels.
      marks=saved.marks
    case .moveMark:
      if let i=selectedMark {
        let m=saved.marks[i],r=m.extent
        marks[i]=m.shifted(x:min(selection.maxX-r.maxX,max(selection.minX-r.minX,dx)),y:min(selection.maxY-r.maxY,max(selection.minY-r.minY,dy)))
      }
    case .draw:
      if tool == .pen {draft?.path.append(q)}
      if locked && (tool == .rect || tool == .ellipse) {
        let side=min(abs(q.x-anchor.x),abs(q.y-anchor.y))
        draft?.b=anchor.plus(dx<0 ? -side:side,dy<0 ? -side:side)
      } else if locked && (tool == .arrow || tool == .line) {
        let angle=round(atan2(dy,dx)/(.pi/4))*(.pi/4)
        draft?.b = anchor.plus(cos(angle)*hypot(dx,dy),sin(angle)*hypot(dx,dy)).bounded(selection)
      } else {draft?.b=q}
    }
    if motion == .draw || motion == .moveMark {needsDisplay=true}
    else {refresh()}
  }
  override func mouseUp(with event:NSEvent) {end(at:convertEvent(event),locked:event.modifierFlags.contains(.shift))}
  func end(at p:NSPoint,locked:Bool=false) {
    guard motion != .idle, let original=grabbed else{return}
    move(to:p,locked:locked)
    var acceptedPick=false
    if motion == .pick {
      if !tutorial && original.rect.isEmpty && (autoTarget || modeWindows || findControls) && hypot(p.x-anchor.x,p.y-anchor.y)<4,
         let hit=target(at:anchor) {
        selection=hit;acceptedPick=true
      } else if selection.width < 8 || selection.height < 8 {
        selection=original.rect;say("按住鼠标拖出一个框，Esc 取消。")
      } else if tutorial && (!selection.contains(NSPoint(x:sampleTarget.minX+sampleTarget.width*0.84,y:sampleTarget.minY+sampleTarget.height*0.86)) || selection.width < sampleTarget.width*0.45 || selection.height < sampleTarget.height*0.4) {
        selection=original.rect;say("沿虚线框住整张卡片，也可以点「帮我框选」。")
      } else {
        if !original.rect.isEmpty {record(original)}
        acceptedPick=true
      }
    } else if motion == .draw,let m=draft {
      if hypot(m.b.x-m.a.x,m.b.y-m.a.y)>2 || (m.kind == .pen && m.path.count>3) {
        record(original);marks.append(m)
      }else{say("按住拖动即可绘制。")}
    } else if abs(p.x-anchor.x)+abs(p.y-anchor.y)>0.5 {record(original)}
    if [.move,.adjust].contains(motion) && selection != original.rect {
      if marks.contains(where:{$0.kind == .cover && !selection.contains($0.extent)}) {
        say("遮挡已固定在原位置，部分区域在框外。请检查选区。")
      } else if marks.contains(where:{!selection.contains($0.extent)}) {
        say("部分标注在选区外，导出时只保留框内部分。")
      }
    }
    draft=nil;grabbed=nil;motion = .idle
    if acceptedPick && !selection.isEmpty {revision+=1;settledSelection()} else {refresh()}
  }
  func cancelOne() {
    if let comments {
      if comments.ready {comments.command("escape")} else {comments.owner?.returnToCrop(comments)}
      return
    }
    if cancelRecognition(){return}
    if motion != .idle,let s=grabbed {restore(s);grabbed=nil;return}
    if !caption.isHidden {finishText(true);return}
    if !swatches.isHidden {swatches.isHidden=true;refresh();return}
    if selectedMark != nil {selectedMark=nil;refresh();return}
    if tool == .eyedropper && !selection.isEmpty {choose(.select);return}
    perform(.cancel)
  }
  override func cancelOperation(_ sender:Any?) {cancelOne()}
  override func rightMouseDown(with event:NSEvent) {
    if comments != nil {cancelOne();return}
    if cancelRecognition(){return}
    if !selection.isEmpty && !tutorial && motion == .idle && caption.isHidden && swatches.isHidden && selectedMark==nil {
      // A fresh crop still supports one-click reselect with the default tool.
      let blankRectangle = tool == .rect && !editingSticker && marks.isEmpty
      if tool != .select && !blankRectangle {choose(.select);return}
      if editingSticker {
        if !marks.isEmpty {say("回车更新贴图，Esc 放弃修改。")}
        else {cancelOne()}
        return
      }
      if !marks.isEmpty {say("已有标注，可拖动边角调整，Esc 退出。");return}
      record();selection = .zero;movedBar=nil;hiddenTools=false
      currentWindow=target(at:hover) ?? .zero
      refresh();return
    }
    cancelOne()
  }
  override func otherMouseDown(with event:NSEvent) {
    if comments==nil && event.buttonNumber==2 && selection.contains(convertEvent(event)) {perform(.pin)}
  }
  func equivalent(_ event:NSEvent) -> Bool {
    if let comments{return comments.key(event)}
    let flags=event.modifierFlags
    guard flags.contains(.command) else{return false}
    let key=event.charactersIgnoringModifiers?.lowercased() ?? ""
    if editingCaption,window?.firstResponder===caption {
      if caption.hasMarkedText(){return false}
      switch key {
      case "b":editCaptionStyle{$0.bold.toggle()}
      case "i":editCaptionStyle{$0.italic.toggle()}
      case "-":scaleCaption(-1)
      case "+","=":scaleCaption(1)
      case "z":history(flags.contains(.shift))
      case "c" where caption.selectedRange().length==0:
        if !event.isARepeat {perform(editingSticker ? .copyImage:.copy)}
        return true
      case "\r":finishText()
      default:break
      }
      if ["b","i","-","+","=","z","\r"].contains(key){return true}
    }
    if window?.firstResponder is NSTextView, ["a","x","c","v","z"].contains(key) {
      let selector=["a":"selectAll:","x":"cut:","c":"copy:","v":"paste:","z":flags.contains(.shift) ? "redo:":"undo:"][key]!
      NSApp.sendAction(Selector(selector),to:window?.firstResponder,from:nil);return true
    }
    if nudge(event.keyCode,flags:flags) {return true}
    switch key {
    case "t":if !(window?.firstResponder is NSTextView) {perform(.pin)}
    case "c":perform(editingSticker ? .copyImage:.copy)
    case "s":perform(.save)
    case "z":history(flags.contains(.shift))
    case "w":cancelOne()
    case "a":if selection.isEmpty {selection=bounds;settledSelection()}
    default:return false
    }
    return true
  }
  override func keyDown(with e:NSEvent) {
    if let comments {
      if e.keyCode==53 {if comments.ready {comments.command("escape")}else{comments.owner?.returnToCrop(comments)}}
      return
    }
    if equivalent(e) {return}
    if e.keyCode==53 {cancelOne();return}
    let key=e.charactersIgnoringModifiers?.uppercased()
    if motion != .idle {return}
    if key=="C" && (magnifying || tool == .eyedropper) && sampleColor != nil {
      if selection.isEmpty {done?(.copyColor)} else {perform(.copyColor)}
      return
    }
    if nudge(e.keyCode,flags:e.modifierFlags){return}
    if e.keyCode==49 && !selection.isEmpty {if !e.isARepeat {toggleTools()};return}
    if selection.isEmpty && !tutorial {
      if e.keyCode==48 || e.keyCode==49 {
        if tool == .eyedropper {choose(.select)}
        if e.isARepeat {return}
        if e.keyCode==48 {cycleTarget();return}
        modeWindows.toggle();autoTarget=false;findControls=false
        currentWindow=target(at:hover) ?? .zero
        needsDisplay=true
      }else if key=="I" {
        tool = .eyedropper;pointLens(at:hover)
      }else if key=="R" {pickPrevious()}
      return
    }
    guard !selection.isEmpty, motion == .idle else{return}
    if [36,76].contains(e.keyCode) {
      perform(confirmAction);return
    }
    if [51,117].contains(e.keyCode),let i=selectedMark,marks.indices.contains(i) {
      record();marks.remove(at:i);selectedMark=nil;refresh();return
    }
    if e.keyCode==48,let alternate=tool.alternate {choose(alternate);return}
    if key=="[" || key=="]" {changeStroke(key=="]" ? 1:-1);return}
    if key=="C" && !tutorial && !editingSticker {perform(.compare)}
    else if key=="X" && !tutorial {perform(.ocr)}
    else if key=="F" {perform(.pin)}
    else if key=="G" && !tutorial {perform(.annotate)}
    else if let t=QuickTool.allCases.first(where:{$0.help.2 == key}) {choose(t)}
  }
}
