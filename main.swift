import AppKit
import Carbon
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import WebKit

// The editor is local-only. The bridge exposes named actions, never file paths or commands.
let testing = CommandLine.arguments.contains("--self-test")
let maxPixels = 32_000_000
let fileSystem = FileManager.default
func png(_ image: CGImage) -> Data? {
  let bitmap = NSBitmapImageRep(cgImage: image)
  bitmap.size = NSSize(width: image.width, height: image.height)
  return bitmap.representation(using: .png, properties: [:])
}
func validatedImage(_ data: Data) -> CGImage? {
  guard data.count < 120_000_000, let src = CGImageSourceCreateWithData(data as CFData, nil),
    let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
    let w = meta[kCGImagePropertyPixelWidth] as? Int,
    let h = meta[kCGImagePropertyPixelHeight] as? Int,
    w > 0, h > 0, max(w, h) <= 16384, w * h <= maxPixels
  else { return nil }
  return CGImageSourceCreateThumbnailAtIndex(
    src, 0,
    [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: max(w, h),
    ] as CFDictionary)
}
final class Delegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate,
  NSWindowDelegate
{
  let clips=ClipStore()
  var historyPanel:HistoryPanel?
  var tourWindow:NSWindow?
  let tourState=PictureSteps()
  var window: StudioWindow!
  var view: WKWebView!
  var item: NSStatusItem!
  var hot: HotKey? // Only used by the isolated registration check.
  lazy var shortcuts = ShortcutRegistry(testing ? ShortcutProfile() : .load(.standard,legacy:preferences.shortcut),
                                       store:testing ? nil : .standard)
  var shortcutPanel:ShortcutPanel?
  var statusMenu=NSMenu()
  var trackingStatusMenu=false
  var commands=[SnapCommand:NSMenuItem]()
  var feedback:SnapPanel?
  var statusGeneration=0
  var screenAccess=ScreenAccessGate()
  var screenCheckToken=0
  var trayGeneration=0
  var stickyTrayConfirmation=false
  var hiddenPins=false
  var captureGeneration=0
  var delaying=false
  var preferredRegions=[UInt32:NSRect]()
  var activeDisplay:UInt32?
  var testDispatch:((SnapCommand)->Void)?
  var testBoard:NSPasteboard?
  var activeClipboardCount:Int?
  weak var activeClipboardPin:SnapPanel?
  var noteReview:QuickNotes?,lastNotes:QuickNotes?
  var otherNoteWindows=[QuickNotes]()
  var nextNoteSerial=1
  weak var resumeNotes:QuickNotes?
  var foldSequence=0
  var noteReturnBar:NoteReturnBar?
  var noteReturnOrigin:NSPoint?
  var noteReturnHidden=false
  var referencePick:PendingReference?
  var notesDidFinish:(()->Void)?
  var busy=false {didSet {if oldValue != busy {syncNoteReturn();syncIsland();if busy {tourWindow?.orderOut(nil)}}}}
  var ready=false
  var waitingCalls=[(String,String,String)]()
  var preferences = StudioPreferences.load()
  var overlay: SnapPanel?, tray: SnapPanel?, trayStatus: NSTextField?
  var pins = [SnapPanel]()
  var comparison:PinComparison?
  lazy var traits=ReferenceTraits(store:testing ? nil:.standard)
  weak var editingPin:SnapPanel?
  var previousApp: NSRunningApplication?
  var boardWasVisible=false
  var root: URL { Bundle.main.resourceURL!.appendingPathComponent("Web") }
  func applicationDidFinishLaunching(_ notification: Notification) {
    if testing {
      #if arch(x86_64)
      print("AshSnap self-test cpu=x86_64")
      #elseif arch(arm64)
      print("AshSnap self-test cpu=arm64")
      #else
      #error("Unsupported macOS architecture")
      #endif
    }
    if testing && !CommandLine.arguments.contains("--default-theme") {
      preferences.theme=CommandLine.arguments.contains("--dark") ? "dark":"light"
    }
    if testing && CommandLine.arguments.contains("--large") { preferences.size = "large" }
    if testing && CommandLine.arguments.contains("--history") {
      runHistoryChecks()
    } else if testing && CommandLine.arguments.contains("--notes") && !CommandLine.arguments.contains("--quick") {
      runNoteTests()
    } else if testing && CommandLine.arguments.contains("--permissions") {
      runPermissionChecks()
    } else if testing && CommandLine.arguments.contains("--pin-compare") {
      runCompareChecks()
    } else if testing && CommandLine.arguments.contains("--keys") {
      runShortcutTest()
    } else if testing && CommandLine.arguments.contains("--settings") {
      menus();show()
    } else if testing {
      runQuickTest()
    } else {
      menus()
      bindShortcuts()
      if CommandLine.arguments.contains("--registration-summary") {
        // Local launch verification only. Never log the user's key choices.
        FileHandle.standardOutput.write(Data((shortcuts.registrationSummary+"\n").utf8))
      }
      setTheme()
      applyHistoryPreferences()
      if CommandLine.arguments.contains("--authorize-screen") {
        DispatchQueue.main.async { self.checkScreenAccess() }
      } else if CommandLine.arguments.contains("--check-screen-access") {
        logScreenAccess(CGPreflightScreenCaptureAccess())
      } else if !UserDefaults.standard.bool(forKey:PictureSteps.seenKey) { showTour() }
      else if preferences.start == "example" { showNotes(preview:false) }
      else { startupHint() }
    }
  }
  private let contactEmail = Bundle.main.object(forInfoDictionaryKey:"AshSnapContactEmail") as? String ?? ""
  // Preferences are the only page hosted by this window.
  func loadSettings() {
    guard view == nil else {return}
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let emailJSON = (try? JSONEncoder().encode(contactEmail)).map { String(decoding:$0,as:UTF8.self) } ?? "\"\""
    config.userContentController.addUserScript(
      WKUserScript(
        source:
          "window.initialPrefs=\(preferences.script);window.nativeBar=\(CaptureBar.webSpec);window.contactEmail=\(emailJSON)",
        injectionTime: .atDocumentStart, forMainFrameOnly: true))
    if testing {
      config.userContentController.addUserScript(
        WKUserScript(
          source:
            "addEventListener('error',e=>window.webkit.messageHandlers.ash.postMessage({op:'error',value:String(e.message)+' / '+e.lineno}))",
          injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    config.userContentController.add(self, name: "ash")
    view = WKWebView(frame: .zero, configuration: config)
    view.navigationDelegate = self
    view.allowsBackForwardNavigationGestures = false
    let rect = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    let size = NSSize(width: min(1160, rect.width - 44), height: min(790, rect.height - 58))
    window = StudioWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
    )
    window.title = "拾图设置"
    window.backgroundColor = .windowBackgroundColor
    view.underPageBackgroundColor = .windowBackgroundColor
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.titlebarSeparatorStyle = .none
    window.contentView = view
    window.updateLights()
    setTheme()
    window.minSize = NSSize(width:680,height:496)
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.setContentSize(.init(width:min(880,rect.width-28),height:min(640,rect.height-52)))
    window.center()
    if !testing {
      window.setFrameAutosaveName("AshSnap.preferences.v1")
    }
    view.loadFileURL(root.appendingPathComponent("index.html"), allowingReadAccessTo: root)
    if testing {
      if CommandLine.arguments.contains("--compact") {window.setContentSize(.init(width:700,height:520))}
      DispatchQueue.main.asyncAfter(deadline:.now()+30){self.fail("设置加载超时")}
    }
  }
  func windowDidResize(_ notification: Notification) { window.updateLights() }
  func windowDidBecomeKey(_ notification: Notification) { window.updateLights() }
  func windowDidExitFullScreen(_ notification: Notification) { window.updateLights() }
  func show() {
    closeTray();dismissFeedback()
    loadSettings()
    if window.isMiniaturized { window.deminiaturize(nil) }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if let ref=referencePick,!ref.capturing {ref.chooser?.orderFrontRegardless()}
    else if let overlay { overlay.makeKeyAndOrderFront(nil) }
    else if tourWindow?.isVisible==true {tourWindow?.makeKeyAndOrderFront(nil)}
    else if !busy {
      if let folded=foldedNotes.first {resumeFoldedNote(folded.serial)}
      else if shortcutPanel?.window.isVisible==true {shortcutPanel?.show()}
      else if let review=noteReview {review.show()}
      else if window?.isVisible == true {show()}
      else {openShortcuts()}
    }
    return true
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !testing else { return .terminateNow }
    if referencePick != nil {restoreNoteParent();return .terminateCancel}
    if let session=quickEditor?.comments {
      session.notify("请先复制批注，或返回截图工具后再退出。")
      return .terminateCancel
    }
    if let session=([noteReview].compactMap{$0}+otherNoteWindows).first(where:{$0.dirty || $0.blocked}) {
      session.show();session.notify("请复制或保存批注，或关闭窗口放弃修改，再退出。")
      return .terminateCancel
    }
    if delaying {cancelDelay()}
    if overlay != nil {
      if let e=quickEditor,!e.tutorial,(!e.marks.isEmpty || e.editingCaption) {e.say("先保存或按 Esc 取消截图，再退出。");return .terminateCancel}
      releaseOverlay(restore:false)
    } else if busy { return .terminateCancel }
    return .terminateNow
  }
  func menus() {
    func menu(_ name: String, _ parent: NSMenu) -> NSMenu {
      let i = parent.addItem(withTitle: name, action: nil, keyEquivalent: "")
      let m = NSMenu(title: name)
      i.submenu = m
      return m
    }
    @discardableResult func add(
      _ m: NSMenu, _ name: String, _ act: String, _ key: String = "",
      _ mods: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
      let i = m.addItem(withTitle: name, action: #selector(action(_:)), keyEquivalent: key)
      i.target = self
      i.representedObject = act
      i.keyEquivalentModifierMask = mods
      return i
    }
    let main = NSMenu()
    NSApp.mainMenu = main
    let app = menu("拾图", main)
    add(app, "原屏标注练习", "quickPractice")
    add(app, "显示或收起 批注", "showBoard")
    add(app, "检查截图权限…", "checkScreenAccess")
    add(app, "全局快捷键…", "shortcuts")
    add(app, "临时显示截图浮条", "launcher")
    add(app, "设置…", "preferences", ",")
    add(app, "开源许可", "licenses")
    app.addItem(.separator())
    app.addItem(withTitle: "隐藏拾图", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "退出拾图", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let file = menu("文件", main)
    add(file, "框选截图", "area", "n")
    add(file, "截取窗口范围", "window", "w", [.command, .shift])
    add(file, "截取主屏幕", "full")
    add(file, "延时 3 秒框选", "delay")
    file.addItem(.separator())
    add(file, "打开图片…", "open", "o")
    add(file, "保存 PNG…", "save", "s")
    file.addItem(
      withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = menu("编辑", main)
    add(edit, "撤销", "undo", "z")
    add(edit, "重做", "redo", "z", [.command, .shift])
    edit.addItem(.separator())
    edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    add(edit, "复制", "copy", "c")
    add(edit, "粘贴", "paste", "v")
    edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let win = menu("窗口", main)
    NSApp.windowsMenu = win
    add(win, "显示设置", "preferences")
    win.addItem(
      withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    makeStatusMenu()
  }
  @objc func action(_ item: NSMenuItem) {
    guard let type = item.representedObject as? String else{return}
    if let command = SnapCommand(rawValue:type) {
      dispatchShortcut(command);return
    }
    if type=="cancelDelay" {cancelDelay();return}
    if let panel=comparison,panel.isKeyWindow,panel.needsSecond,item.menu?.supermenu === NSApp.mainMenu {
      if type=="paste" {panel.pasteSecond();return}
      if type=="open" {panel.chooseFile();return}
    }
    if let session=keyedNotes {
      if ["paste","undo","redo","save","open"].contains(type){session.command(type);return}
      if type=="copy" {
        NSApp.sendAction(#selector(NSText.copy(_:)),to:session.web.window?.firstResponder,from:nil);return
      }
    }
    if busy {
      if quickEditor?.tutorial == true && ["preferences","shortcuts","launcher","open","paste","checkScreenAccess"].contains(type) {
        if !testing {FirstVisit.record("skipped",in:.standard)}
        releaseOverlay(restore:false)
      } else {return}
    }
    if ["copy","paste","undo","redo"].contains(type),window?.isKeyWindow==true {
      NSApp.sendAction(Selector(type + ":"), to: nil, from: nil)
      return
    }
    handle(type)
  }
  func handle(_ type: String) {
    if busy { return }
    switch type {
    case "area", "window", "full", "cursor", "delay": capture(type)
    case "show": show()
    case "showBoard": showNotes()
    case "notesHelp":
      showNotes(preview:false)
      noteReview?.openHelp()
    case "history":openHistory()
    case "tour":showTour()
    case "quickPractice": startPractice()
    case "launcher": if tray==nil {launcher()} else {closeTray()}
    case "shortcuts": openShortcuts()
    case "checkScreenAccess": checkScreenAccess()
    case "resumeComparison": comparison?.reveal()
    case "clearPins": closePins()
    case "unlockPins": unlockPins()
    case "licenses":
      NSWorkspace.shared.open(Bundle.main.resourceURL!.appendingPathComponent("Notices"))
    case "privacy":
      if let u = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
      {
        NSWorkspace.shared.open(u)
      }
    case "preferences":show()
    case "toolbar":show();call("toolbar")
    case "open":showNotes(preview:false)

    default: break
    }
  }
  func stamp() -> String {
    let fmt = DateFormatter()
    fmt.dateFormat = "yyyyMMdd-HHmmss"
    return fmt.string(from: Date())
  }
  func call(_ name: String, _ value: String = "", _ data: String = "") {
    if !ready {
      waitingCalls.append((name,value,data))
      loadSettings()
      return
    }
    view.callAsyncJavaScript(
      "return await window.ashReceive(kind,value,data)",
      arguments: ["kind": name, "value": value, "data": data], in: nil, in: .page
    ) { r in
      if case .failure(let err) = r { NSLog("AshSnap %@: %@", name, err.localizedDescription) }
    }
  }
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
      let body = message.body as? [String: Any], let op = body["op"] as? String
    else { return }
    let value = body["value"] as? String ?? ""
    if op == "ready" {
      ready=true;syncShortcuts()
      let calls=waitingCalls;waitingCalls.removeAll()
      for (op,v,d) in calls {call(op,v,d)}
      if testing {verifySettings()}
      return
    }
    if op == "dragWindow" { window.titleGesture(); return }
    if op == "preferences" { changePreferences(value); return }
    if op == "authorProfile", !testing, let profile=URL(string:"https://github.com/ashyan-0319") {
      if !NSWorkspace.shared.open(profile) {call("contactStatus","browser")}
      return
    }
    if op == "copyContact", !contactEmail.isEmpty {
      guard let board = testing ? testBoard : NSPasteboard.general else {return}
      board.clearContents()
      call("contactStatus",board.setString(contactEmail,forType:.string) ? "copied":"failed")
      return
    }
    if op == "emailAuthor", !contactEmail.isEmpty, !testing {
      guard let url = URL(string:"mailto:\(contactEmail)"), NSWorkspace.shared.open(url) else {
        call("contactStatus","unavailable")
        return
      }
      return
    }
    if op == "barPreview" {
      let keys=preferences.captureBar
      if value==keys.joined(separator:","),let data=CaptureBar.preview(keys)?.representation(using:.png,properties:[:]) {
        call("barPreview",value,data.base64EncodedString())
      }
      return
    }
    if op == "shortcutPanel", !testing {openShortcuts();return}
    if op == "resetShortcuts", !testing {shortcuts.restoreDefaults();return}
    if op=="error" && testing {fail(value)}
    if op=="action",["quickPractice","notesHelp","privacy","checkScreenAccess","licenses","tour","history"].contains(value),!testing {
      if value=="quickPractice" || value=="notesHelp" {window.orderOut(nil)}
      handle(value)
    }
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    let allowed =
      action.request.url?.standardizedFileURL.path
      == root.appendingPathComponent("index.html").standardizedFileURL.path
    decisionHandler(allowed ? .allow : .cancel)
  }
  // Diagnostics request only this app's own window. Never enumerate the user's desktop.
  @available(macOS 14.4, *)
  @MainActor func editorSnapshot(_ target: NSWindow? = nil) async throws -> Data {
    let items = try await SCShareableContent.currentProcess
    guard
      let own = items.windows.first(where: {
        $0.windowID == CGWindowID((target ?? window).windowNumber)
          && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
      })
    else { throw CocoaError(.fileReadUnknown) }
    let filter = SCContentFilter(desktopIndependentWindow: own)
    let config = SCStreamConfiguration()
    config.width = Int(own.frame.width * 2)
    config.height = Int(own.frame.height * 2)
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    let cg = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: config)
    guard let data = png(cg) else { throw CocoaError(.fileReadCorruptFile) }
    return data
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    ready=false
    webView.reload()
  }
  func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
  }
  func copyPNG(_ d: Data, to board: NSPasteboard) -> Bool {
    board.clearContents()
    return board.setData(d, forType: .png)
  }
}

let app = NSApplication.shared
let delegate = Delegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
