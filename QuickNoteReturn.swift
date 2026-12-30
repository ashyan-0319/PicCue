import AppKit

// Only the window serials cross into the floating control. No image, text
// or pasteboard polling. The actual drafts stay in their original WKWebViews.
final class NoteReturnBar {
  let strip=SnapStrip(frame:.zero)
  let resume:SnapButton
  let more:SnapButton
  let panel:SnapPanel
  let serials:[Int]

  init(_ owner:Delegate,notes:[QuickNotes],screen:NSScreen) {
    serials=notes.map{$0.serial}
    let primary=serials[0]
    strip.compact=true;strip.corner=12
    let grip=SnapGrip(frame:NSRect(x:0,y:0,width:18,height:29))
    grip.toolTip="拖动到不挡画面的位置"
    strip.add(grip)
    resume=SnapButton("note.window","继续批注",width:88,help:"回到刚收起的批注窗口"){[weak owner] in
      owner?.resumeFoldedNote(primary)
    }
    resume.selected=true
    resume.setAccessibilityLabel("继续批注")
    strip.add(resume)
    let count=notes.count>1 ? String(notes.count):""
    more=SnapButton("chevron.down",count,width:count.isEmpty ? 31:48,help:"查看已收起的批注或隐藏这个按钮")
    more.secondaryControl=true
    strip.add(more)
    let area=screen.visibleFrame
    let size=strip.frame.size
    let origin=owner.noteReturnOrigin ?? NSPoint(x:area.maxX-size.width-20,y:area.minY+20)
    panel=snapPanel(NSRect(origin:Self.clamp(origin,size:size,in:area),size:size),view:strip,floating:true)
    panel.becomesKeyOnlyIfNeeded=true
    panel.setAccessibilityLabel("拾图 AI · 继续批注")
    more.run={ [weak self,weak owner] in
      guard let self,let owner,!owner.busy else{return}
      owner.foldedNoteMenu().popUp(positioning:nil,at:NSPoint(x:0,y:self.more.bounds.maxY+3),in:self.more)
    }
    grip.travel={ [weak self,weak owner] dx,dy in
      guard let self,let owner,let screen=owner.pointerScreen ?? self.panel.screen else{return}
      let p=Self.clamp(self.panel.frame.origin.plus(dx,-dy),size:self.panel.frame.size,in:screen.visibleFrame)
      self.panel.setFrameOrigin(p);owner.noteReturnOrigin=p
    }
  }
  static func clamp(_ p:NSPoint,size:NSSize,in area:NSRect)->NSPoint {
    NSPoint(x:round(max(area.minX+4,min(p.x,area.maxX-size.width-4))),
            y:round(max(area.minY+4,min(p.y,area.maxY-size.height-4))))
  }
}

extension Delegate {
  // A closed, copied document (lastNotes) is available for review, but is
  // never a minimized window. A reference capture also hides its parent
  // temporarily and must not create a second way to enter that session.
  var foldedNotes:[QuickNotes] {
    ([noteReview].compactMap{$0}+otherNoteWindows).filter{
      $0.foldOrder>0 && !$0.closed && !$0.pendingRef && $0.viewer != nil
    }.sorted{$0.foldOrder>$1.foldOrder}
  }

  func foldNote(_ session:QuickNotes) {
    guard !session.closed,session.viewer != nil,!session.pendingRef else{return}
    foldSequence+=1;session.foldOrder=foldSequence
    resumeNotes=session
    noteReturnHidden=false
    updateStatus()
  }
  func resumeFoldedNote(_ serial:Int) {
    guard !busy,referencePick==nil,NSApp.modalWindow==nil,
          let target=foldedNotes.first(where:{$0.serial==serial}) else{return}
    closeTray();dismissFeedback()
    target.show()
  }
  @objc func chooseFoldedNote(_ row:NSMenuItem){resumeFoldedNote(row.tag)}
  @objc func hideNoteReturn(){
    noteReturnHidden=true
    syncNoteReturn()
  }
  func foldedNoteMenu()->NSMenu {
    let menu=NSMenu(title:"已收起的批注")
    for note in foldedNotes {
      let state=note.active>=0 ? "正在编辑第 "+String(note.active+1)+" 条":String(note.count)+" 条批注"
      let item=menu.addItem(withTitle:"窗口 "+String(note.serial)+"　"+state,action:#selector(chooseFoldedNote(_:)),keyEquivalent:"")
      item.tag=note.serial;item.target=self
      if note.dirty {item.title+=" · 未完成"}
    }
    menu.addItem(.separator())
    let hide=menu.addItem(withTitle:"本次隐藏按钮，保留菜单栏入口",action:#selector(hideNoteReturn),keyEquivalent:"")
    hide.target=self
    return menu
  }

  func syncNoteReturn(){
    // Hide before the screen is frozen, including delayed/cancelled captures
    // and pin editing. Normal status pulses do not own this panel.
    guard !busy,referencePick==nil,!noteReturnHidden else{
      noteReturnBar?.panel.orderOut(nil);return
    }
    let notes=foldedNotes
    guard !notes.isEmpty else {
      noteReturnBar?.panel.orderOut(nil);noteReturnBar=nil;return
    }
    guard let screen=noteReturnOrigin.flatMap({p in NSScreen.screens.first{$0.frame.contains(p)}}) ?? pointerScreen else{return}
    if noteReturnBar?.serials != notes.map({$0.serial}) {
      noteReturnBar?.panel.orderOut(nil)
      noteReturnBar=NoteReturnBar(self,notes:notes,screen:screen)
    }
    guard let bar=noteReturnBar else{return}
    let key=noteToggleKey
    bar.resume.hint=resumeNotes===notes.first && !key.isEmpty ? "继续批注　"+key:"继续批注"
    if !bar.panel.isVisible {bar.panel.orderFrontRegardless()}
  }
  func applicationDidChangeScreenParameters(_ notification:Notification) {
    syncIsland()
    if let origin=noteReturnOrigin,!NSScreen.screens.contains(where:{$0.visibleFrame.contains(origin)}) {noteReturnOrigin=nil}
    noteReturnBar?.panel.orderOut(nil);noteReturnBar=nil
    syncNoteReturn()
  }
}
