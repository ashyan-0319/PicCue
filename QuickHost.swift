import AppKit
import ScreenCaptureKit

extension Delegate {
  // The full image belongs solely to the overlay and is never sent to WebKit.
  func capture(_ type:String) {
    guard !busy, !testing, window?.attachedSheet == nil, NSApp.modalWindow == nil else { return }
    dismissFeedback();closeTray()
    guard ensureScreenAccess(forCapture:true) else {return}
    busy=true
    let owner=NSWorkspace.shared.frontmostApplication
    previousApp=owner?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil:owner
    boardWasVisible=previousApp == nil && window?.isVisible == true && window?.isMiniaturized != true
    window?.orderOut(nil)
    captureGeneration+=1
    let generation=captureGeneration
    if type=="delay" {
      delaying=true;updateStatus()
      if let key=shortcuts.label(.delay) {pulse("3 秒后截图 · 再按 "+key+" 取消",duration:1.6)}
      else {pulse("3 秒后截图 · 单击菜单栏图标取消",duration:1.6)}
    }
    let wait=type=="delay" ? 3.0 : 0.025
    DispatchQueue.main.asyncAfter(deadline:.now()+wait) { [weak self] in
      guard let self,self.captureGeneration==generation,self.busy else{return}
      self.delaying=false;self.dismissFeedback()
      if type=="delay" {
        let front=NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {self.previousApp=front}
      }
      Task { @MainActor in
        do {try await self.grab(type)}
        catch {
          if type=="comparison" {
            self.finishComparisonCapture(nil);self.reportCaptureFailure(error);return
          }
          if self.referencePick?.capturing==true {
            self.restoreNoteParent(error:"未能截取参考图，请检查截图权限后重试。");return
          }
          let returnBoard=self.boardWasVisible
          self.releaseOverlay(returnToBoard:returnBoard)
          self.reportCaptureFailure(error)
        }
      }
    }
  }
  func cancelDelay(){
    guard delaying else{return}
    captureGeneration+=1;delaying=false
    releaseOverlay(returnToBoard:boardWasVisible)
    pulse("已取消延时截图")
  }
  @MainActor func grab(_ type:String) async throws {
    guard !testing else{throw CocoaError(.userCancelled)}
    let screen=(type=="full" || type=="cursor") ? NSScreen.screens.first:pointerScreen
    guard let screen,let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else{throw CaptureFailure.display}
    let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
    guard let display=content.displays.first(where:{$0.displayID==number.uint32Value}) else{throw CaptureFailure.display}
    let process=ProcessInfo.processInfo.processIdentifier
    let own=content.applications.filter{$0.processID==process}
    let filter=SCContentFilter(display:display,excludingApplications:own,exceptingWindows:[])
    let config=SCStreamConfiguration()
    config.width=Int((screen.frame.width*screen.backingScaleFactor).rounded())
    config.height=Int((screen.frame.height*screen.backingScaleFactor).rounded())
    config.showsCursor=type=="cursor"
    config.colorSpaceName=CGColorSpace.sRGB
    let still=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
    let rects=content.windows.compactMap { window -> NSRect? in
      guard window.windowLayer==0,window.owningApplication?.processID != process else{return nil}
      let area=window.frame.intersection(display.frame)
      guard area.width>60,area.height>40 else{return nil}
      return area.offsetBy(dx:-display.frame.minX,dy:-display.frame.minY)
    }
    activeDisplay=number.uint32Value
    installOverlay(.init(pixels:still,size:screen.frame.size),frame:screen.frame,tutorial:false,windows:rects,type:type)
  }
  func rememberRegion(_ editor:QuickView) {
    if let surface=editingPin?.contentView as? PinSurface,editor.editingSticker {
      if !editor.marks.isEmpty,let flattened=editor.shot.output(editor.selection,editor.marks) {
        surface.replace(flattened);surface.originalText=nil
      }
      return
    }
    if let screen=activeDisplay,!editor.selection.isEmpty,!editor.tutorial {
      preferredRegions[screen]=editor.selection
    }
  }
  func releaseOverlay(returnToBoard:Bool=false,restore:Bool=true) {
    if referencePick?.capturing==true {restoreNoteParent();return}
    let shown = overlay
    if let notes=quickEditor?.comments {notes.dispose();quickEditor?.comments=nil}
    overlay=nil
    shown?.orderOut(nil);shown?.contentView=nil
    if let editingPin {
      if pins.contains(where:{$0===editingPin}) {editingPin.orderFrontRegardless()}
      self.editingPin=nil
    }
    activeDisplay=nil;busy=false
    if returnToBoard {show()}
    else if restore,let previousApp,!previousApp.isTerminated {previousApp.activate(options:[])}
    boardWasVisible=false;previousApp=nil
    updateStatus()
  }
  func handleQuick(_ action:QuickAction) {
    guard let e=quickEditor,let p=overlay else{return}
    if e.comparing {
      if action == .cancel {finishComparisonCapture(nil)}
      if action == .reference {
        guard let crop=e.shot.output(e.selection,e.marks) else{finishComparisonCapture(nil);return}
        finishComparisonCapture(crop)
      }
      return
    }
    if action == .compare,!e.tutorial,!e.editingSticker {
      guard let image=e.shot.output(e.selection,e.marks),let frame=(p.screen ?? pointerScreen)?.visibleFrame else{e.say("请缩小截图范围重试。");return}
      rememberRegion(e);releaseOverlay()
      startComparison(ComparisonSource(image),frame:frame)
      return
    }
    if action == .annotate {beginNotes(e);return}
    if action == .reference {takeNoteReference(e);return}
    if action == .cancel && e.referenceOnly {restoreNoteParent();return}
    if testing {return}
    if e.tutorial {
      if [.cancel,.finish,.start].contains(action) {
        FirstVisit.record(action == .cancel ? "skipped":"completed",in:.standard)
        releaseOverlay()
        if action == .start {capture("area")} else {startupHint()}
      } else if action == .copySize || action == .copyColor {
        e.say("练习中仅预览数值，剪贴板保持不变。")
      } else {e.say("这是练习示例。点「完成」后，实际截图即可使用。")}
      return
    }
    if action == .cancel {
      releaseOverlay(returnToBoard:boardWasVisible);return
    }
    if action == .copySize || action == .copyColor {
      let value = action == .copySize ? e.dimensions : e.sampleColor?.hexRGB
      guard let value else{return}
      let board=NSPasteboard.general;board.clearContents()
      let copied=board.setString(value,forType:.string)
      if copied && action == .copyColor && e.selection.isEmpty {
        releaseOverlay();pulse("已复制 "+value)
      }else{e.say(copied ? "已复制 "+value:"无法写入剪贴板")}
      return
    }
    if action == .commitPin,editingPin != nil {rememberRegion(e);releaseOverlay();return}
    guard let image=e.shot.output(e.selection,e.marks) else{e.say("图片过大，请缩小选区后重试。");return}
    if action == .ocr {recognizeCrop(image,e);return}
    if action == .pin {
      let r=e.selection
      let position=NSRect(x:p.frame.minX+r.minX,y:p.frame.maxY-r.maxY,width:r.width,height:r.height)
      pinImage(image,in:position)
      rememberRegion(e);releaseOverlay();return
    }
    guard let d=png(image) else{e.say("截图编码失败，请缩小选区。");return}
    switch action {
    case .copyImage,.copy:
      if copyPNG(d,to:.general) {rememberRegion(e);releaseOverlay();pulse()}
      else {e.say("复制失败，请保存 PNG。")}
    case .save:
      let panel=NSSavePanel()
      panel.allowedContentTypes=[.png];panel.nameFieldStringValue="拾图-"+stamp()+".png"
      p.orderOut(nil)
      if panel.runModal() == .OK,let url=panel.url {
        do {try d.write(to:url,options:.atomic);rememberRegion(e);releaseOverlay();pulse();return}
        catch {e.say("未能保存文件，请选择其他位置。")}
      }
      p.makeKeyAndOrderFront(nil);p.makeFirstResponder(e)
    default: break
    }
  }
}