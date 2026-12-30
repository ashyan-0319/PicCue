import AppKit

// Hold the current annotation, not a global list of reference images. A
// second capture has exactly one destination, stored before switching apps.
final class PendingReference {
  let session:QuickNotes, index:Int
  let panel:SnapPanel?, front:NSRunningApplication?, display:UInt32?
  let returnBoard:Bool
  weak var pin:SnapPanel?
  var chooser:SnapPanel?
  var capturing=false
  init(_ s:QuickNotes,index:Int,from d:Delegate){
    session=s;self.index=index;panel=d.overlay;front=d.previousApp ?? s.returnApp;display=d.activeDisplay
    returnBoard=d.boardWasVisible;pin=d.editingPin
  }
}
extension Delegate {
  var keyedNotes:QuickNotes? {
    if let n=quickEditor?.comments {return n}
    if let n=(NSApp.keyWindow as? NoteWindow)?.notes,n.displayed{return n}
    return nil
  }
  var noteToggleKey:String {
    if testing {return shortcuts.profile[.showBoard]?.display ?? ""}
    return shortcuts.label(.showBoard) ?? ""
  }
  func focusNotes(_ session:QuickNotes) {
    guard !session.closed,session.viewer != nil else{return}
    if session.serial==0 {session.serial=nextNoteSerial;nextNoteSerial+=1}
    if noteReview !== session {
      retainNoteWindow()
      otherNoteWindows.removeAll{$0===session}
      noteReview=session
    }
    updateStatus()
  }
  func retainNoteWindow(){
    guard let previous=noteReview else{return}
    if previous.viewer != nil && !previous.closed && !otherNoteWindows.contains(where:{$0===previous}) {
      otherNoteWindows.append(previous)
    }
    noteReview=nil
  }
  func moveCropIntoWindow(_ session:QuickNotes){
    // Keep the original overlay cancellable until the cropped PNG has decoded.
    // Then release the whole screen, including pixels outside the selection.
    guard let e=quickEditor,e.comments===session,session.editor===e,session.ready else{return}
    rememberRegion(e)
    e.comments=nil;session.editor=nil;session.web.removeFromSuperview()
    releaseOverlay(restore:false)
    session.show()
  }
  func beginNotes(_ editor:QuickView) {
    guard editor===quickEditor,!editor.tutorial,!editor.referenceOnly,editor.comments==nil,
          editor.motion == .idle,!editor.selection.isEmpty else{return}
    if editor.recognition != nil {_=editor.cancelRecognition()}
    editor.finishText();guard editor.caption.isHidden else{return}
    guard let crop=editor.shot.output(editor.selection,editor.marks),let d=png(crop) else{
      editor.say("无法打开批注，请缩小选区。");return
    }
    editor.hiddenTools=true;editor.swatches.isHidden=true
    editor.magnifying=false;editor.selectedMark=nil;editor.sampleColor=nil;editor.refresh()
    let memo=QuickNotes(owner:self,editor:editor,image:d)
    editor.comments=memo;editor.addSubview(memo.web)
    DispatchQueue.main.asyncAfter(deadline:.now()+0.4){ [weak editor,weak memo] in
      guard let memo,!memo.closed,!memo.ready else{return}
      editor?.say("正在准备批注…",for:10)
    }
    memo.start()
  }
  func returnToCrop(_ session:QuickNotes) {
    guard let e=quickEditor,e.comments===session,!session.pendingRef else{return}
    e.comments=nil;session.dispose()
    e.hiddenTools=false;e.status.isHidden=true;e.tool = .select;e.refresh()
    overlay?.makeFirstResponder(e)
  }
  func finishNotes(_ session:QuickNotes) {
    guard let e=quickEditor,e.comments===session,session.didCopy,!session.pendingRef else{return}
    rememberRegion(e)
    e.comments=nil;session.editor=nil;session.web.removeFromSuperview()
    // Closing the overlay can make the older draft behind it key. Preserve
    // the just-copied target until the user explicitly interacts with a draft.
    retainNoteWindow()
    rememberNotes(session)
    resumeNotes=session
    releaseOverlay()
    if !testing{pulse("已复制合成图 · 在 AI 对话框按 ⌘V 粘贴")}
    notesDidFinish?()
  }
  func rememberNotes(_ session:QuickNotes) {
    if let old=lastNotes,old !== session,old.viewer==nil {old.dispose()}
    lastNotes=session
    if session.viewer != nil {session.viewer?.title="拾图 AI · 批注"}
  }
  func showNotes(preview:Bool=true) {
    guard !busy else{return}
    closeTray();dismissFeedback()
    if let current=resumeNotes ?? noteReview,!current.closed {
      current.show(preview:preview && current===lastNotes && current.viewer==nil)
      return
    }
    let session=lastNotes ?? otherNoteWindows.last ?? QuickNotes(owner:self)
    session.show(preview:preview && session===lastNotes && session.viewer==nil)
  }
  func armNoteReference(_ session:QuickNotes,index:Int)->Bool {
    guard referencePick==nil,!session.pendingRef,session.active==index,index>=0,
          session.inline ? quickEditor?.comments===session:(!busy && session.viewer != nil),
          let screen=pointerScreen else{return false}
    let parent=PendingReference(session,index:index,from:self)
    session.pendingRef=true;referencePick=parent
    session.web.window?.orderOut(nil)
    overlay=nil;previousApp=nil;boardWasVisible=false;activeDisplay=nil;editingPin=nil
    busy=true;closeTray();dismissFeedback()
    let bar=SnapStrip(frame:.zero)
    let grip=SnapGrip(frame:.init(x:0,y:0,width:16,height:30))
    grip.toolTip="拖动到不遮挡的位置"
    grip.travel={ [weak parent] x,y in
      guard let window=parent?.chooser else{return}
      window.setFrameOrigin(window.frame.origin.plus(x,-y))
    }
    bar.add(grip)
    let title=snapLabel("切到参考画面 · 加到批注 "+String(index+1),13,.medium)
    title.sizeToFit();bar.add(title,pad:12)
    let key=shortcuts.label(.describe)
    let start=SnapButton("viewfinder","框选参考图"+(key.map{"  "+$0} ?? ""),width:key==nil ? 103:155,
        help:"在当前屏幕框选，松开后回到原批注"){[weak self] in self?.startNoteReference()}
    start.prominent=true;bar.add(start)
    bar.add(SnapButton("","返回",width:52,help:"取消取图，返回原批注"){[weak self] in self?.restoreNoteParent()})
    let area=screen.visibleFrame
    let frame=NSRect(x:round(area.midX-bar.frame.width/2),y:area.maxY-62,width:bar.frame.width,height:bar.frame.height)
    let hint=snapPanel(frame,view:bar,floating:true)
    parent.chooser=hint
    if !testing,let front=parent.front,!front.isTerminated {front.activate(options:[])}
    hint.orderFrontRegardless()
    updateStatus()
    return true
  }
  func startNoteReference(){
    guard let parent=referencePick,!parent.capturing,!testing else{return}
    parent.capturing=true;parent.chooser?.orderOut(nil)
    busy=false;capture("noteReference")
    if !busy {restoreNoteParent(error:"参考截图尚未开始，批注已保留。")}
  }
  func restoreNoteParent(_ data:Data?=nil,error:String?=nil){
    guard let parent=referencePick else{return}
    referencePick=nil
    parent.chooser?.orderOut(nil);parent.chooser=nil
    overlay?.orderOut(nil);overlay?.contentView=nil;overlay=parent.panel
    previousApp=parent.panel==nil ? nil:parent.front;activeDisplay=parent.display;boardWasVisible=parent.returnBoard
    editingPin=parent.pin;busy=parent.panel != nil
    let session=parent.session;session.pendingRef=false
    guard !session.closed else{return}
    NSApp.activate(ignoringOtherApps:true)
    let host:NSWindow?=parent.panel ?? session.viewer
    host?.makeKeyAndOrderFront(nil);host?.makeFirstResponder(session.web)
    if let bytes=data {
      let a:[String:Any]=["index":parent.index,"data":bytes.base64EncodedString()]
      session.web.callAsyncJavaScript("return await window.noteApp.resume(index,data)",arguments:a,in:nil,in:.page){ result in
        guard case .success(let ok)=result,ok as? Bool==true else{
          session.notify("无法添加参考图，批注已保留。");return
        }
      }
    }
    if let error {session.notify(error)}
    updateStatus()
  }
  func takeNoteReference(_ editor:QuickView) {
    guard referencePick?.capturing==true,editor===quickEditor,editor.referenceOnly else{return}
    guard let crop=editor.shot.output(editor.selection,editor.marks),let bytes=png(crop) else{
      restoreNoteParent(error:"参考图太大或选区为空，原批注已保留。");return
    }
    restoreNoteParent(bytes)
  }
}
