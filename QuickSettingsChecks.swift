import AppKit
import WebKit
extension Delegate {
  func verifySettings(){
    guard testing else{return}
    Task { @MainActor in
      do {
        let web=self.view!
        @MainActor func check(_ js:String)async throws{
          let value:Any?=try await withCheckedThrowingContinuation{done in
            web.callAsyncJavaScript(js,arguments:[:],in:nil,in:.page){done.resume(with:$0)}
          }
          guard value as? Bool==true else{fail("工具栏设置检查失败 "+js)}
        }
        try await check("document.querySelector('[data-page=toolbar]').click();return document.querySelectorAll('[data-switch]').length===15")
        try await Task.sleep(nanoseconds:380_000_000)
        if #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"){
          try await check("return document.querySelector('#previewBar').naturalWidth>1000")
          let snapshot=try await editorSnapshot()
          try snapshot.write(to:URL(fileURLWithPath:fileSystem.currentDirectoryPath).appendingPathComponent("toolbar.png"))
        }
        try await check("document.querySelector('[data-switch=pen]').click();document.querySelector('[data-id=select]').click();document.querySelector('[data-move=right]').click();return true")
        try await Task.sleep(nanoseconds:200_000_000)
        try await check("return document.querySelector('#previewBar').dataset.order===Array.from(document.querySelectorAll('#ordering button'),b=>b.dataset.id).join(',') && document.querySelector('#previewBar').naturalWidth>0")
        let saved=preferences.captureBar
        guard saved.first=="rect",!saved.contains("pen"),StudioPreferences.decode(preferences.data)?.captureBar==saved,
              CaptureBar.validated(["rect","rect"])==CaptureBar.standard else{fail("设置未写入")}
        let source=sampleDesign(.init(width:960,height:660))
        let editor=QuickView(source,tutorial:false,hints:true,toolbar:saved)
        editor.selection=NSRect(x:30,y:30,width:720,height:420);editor.settledSelection()
        guard let image=CaptureBar.preview(saved),image.size==editor.strip.frame.size,let data=image.representation(using:.png,properties:[:]) else{fail("预览尺寸不一致")}
        try await check("const p=document.querySelector('#previewBar');return p.src.split(',')[1]==='"+data.base64EncodedString()+"'")
        if #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"){
          try await editorSnapshot().write(to:URL(fileURLWithPath:"custom.png"))
        }
        let keys=editor.strip.subviews.compactMap{$0.identifier?.rawValue}.filter{saved.contains($0)}
        guard keys==saved,editor.tools[.pen]?.superview==nil,editor.briefToggle.caption=="批注" else{fail("截图工具顺序不符")}
        try await check("document.querySelector('#restoreTools').click();return true")
        try await Task.sleep(nanoseconds:200_000_000)
        guard preferences.captureBar==CaptureBar.standard else{fail("无法恢复工具栏")}
        let empty=QuickView(source,tutorial:false,hints:false,toolbar:[])
        guard empty.primary.superview===empty.strip,empty.strip.subviews.last is SnapButton else{fail("固定操作丢失")}
        try await check("document.querySelector('[data-page=history]').click();document.querySelector('#pref-historyEntry').value='menu';document.querySelector('#pref-historyEntry').dispatchEvent(new Event('change'));return !document.querySelector('#pref-keepHistory').checked")
        try await Task.sleep(nanoseconds:220_000_000)
        guard preferences.historyRoute=="menu",!clips.enabled else{fail("剪贴板入口未保存")}
        try await check("const el=document.querySelector('#pref-historyEntry');el.value='both';el.dispatchEvent(new Event('change'));return el.options.length===2")
        try await Task.sleep(nanoseconds:180_000_000)
        guard preferences.historyRoute=="both",!clips.enabled else{fail("悬停选项未保存")}
        if #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"){
          try await editorSnapshot().write(to:URL(fileURLWithPath:"history-settings.png"))
        }
        try await check("document.querySelector('[data-page=about]').click();return document.querySelector('.aboutIntro h3').textContent==='拾图 · PicCue' && document.querySelector('#aboutAuthor').textContent==='ash.yan' && document.querySelector('#authorProfile').textContent==='github.com/ashyan-0319'")
        if let email = Bundle.main.object(forInfoDictionaryKey:"AshSnapContactEmail") as? String, !email.isEmpty {
          let board = NSPasteboard.withUniqueName()
          testBoard = board
          defer { testBoard=nil;board.releaseGlobally() }
          try await Task.sleep(nanoseconds:250_000_000)
          if #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"){
            try await editorSnapshot().write(to:URL(fileURLWithPath:"about.png"))
          }
          try await check("document.querySelector('#copyContact').click();return document.querySelector('#emailAuthor').textContent===window.contactEmail")
          try await Task.sleep(nanoseconds:300_000_000)
          guard board.string(forType:.string)==email else{fail("复制邮箱不一致")}
          try await check("return document.querySelector('#contactStatus').textContent==='已复制邮箱'")
          print("PASS 关于页署名、邮箱与私有剪贴板复制")
        }
        print("PASS 工具栏显示、顺序、实际截图按钮、偏好持久化、固定操作和重置")
        exit(0)
      } catch {fail("设置测试 "+String(describing:error))}
    }
  }
}
