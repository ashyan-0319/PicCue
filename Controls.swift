import AppKit
import WebKit

// Keep the actual macOS window buttons, with the document extending through the title bar.
final class StudioWindow: NSWindow {
  private var down: NSEvent?
  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { down = event }
    if event.type == .leftMouseUp { down = nil }
    super.sendEvent(event)
  }
  func titleGesture() {
    guard let event = down, NSEvent.pressedMouseButtons & 1 != 0,
      event.locationInWindow.y > frame.height - 50, !styleMask.contains(.fullScreen)
    else { return }
    down = nil
    if event.clickCount == 2 { performZoom(nil) } else { performDrag(with: event) }
  }
  func updateLights() {
    guard !styleMask.contains(.fullScreen),
      let close = standardWindowButton(.closeButton), let bar = close.superview,
      let holder = bar.superview, holder !== contentView, bar.frame.height <= 52
    else { return }
    if holder.frame.height < 48 {
      var r = holder.frame
      r.origin.y += r.height - 48
      r.size.height = 48
      holder.frame = r
    }
    if bar.frame.height != 48 { bar.frame = CGRect(x: 0, y: 0, width: holder.bounds.width, height: 48) }
    for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
      guard let button = standardWindowButton(kind) else { continue }
      button.setFrameOrigin(CGPoint(x: 14 + CGFloat(index) * 20, y: (48 - button.bounds.height) / 2))
    }
  }
}

enum CaptureBar {
  static let standard=["select","rect","arrow","pen","text","number","cover","eyedropper","colors","undo","pin","save","ocr","compare","annotate"]
  static func validated(_ tools:[String]?)->[String] {
    guard let tools,tools.count<=standard.count,Set(tools).count==tools.count,
          tools.allSatisfy(standard.contains) else{return standard}
    return tools
  }
}
struct StudioPreferences: Codable, Equatable {
  var keepHistory:Bool?=false
  var historyEntry:String?="both"
  var historyEnabled:Bool {keepHistory==true}
  var historyRoute:String {historyEntry=="island" ? "both":(historyEntry ?? "both")}
  var toolbar:[String]?=nil
  var captureBar:[String] {CaptureBar.validated(toolbar)}
  var theme = "dark"
  var size = "normal"
  var density = "regular"
  var start = "empty"
  var focus = true
  var hints = true
  var copy = "copy"
  var shortcut = "S"
  // v2 settings stored by previous builds omit this optional key.
  var annotation:String?="window"
  var usesNoteWindow:Bool {annotation != "inline"}
  static let key = "studioPreferences.v3"
  static func decode(_ data: Data?) -> Self? {
    guard let data, let p = try? JSONDecoder().decode(Self.self, from: data),
      ["system","light","dark"].contains(p.theme), ["normal","large"].contains(p.size),
      ["regular","compact"].contains(p.density), ["example","empty"].contains(p.start),
      ["menu","both"].contains(p.historyRoute),
      ["window","inline"].contains(p.annotation ?? "window"),
      ["copy","files","text"].contains(p.copy), ["S","D","F","off"].contains(p.shortcut)
    else { return nil }
    var migrated=p
    if migrated.historyEntry=="island" {migrated.historyEntry="both"}
    return migrated
  }
  var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
  var script: String { String(decoding: data, as: UTF8.self) }
  // The old default was system. Adopt the new dark default once. A choice
  // made in this version, including "system", must survive every relaunch.
  static func saved(in store:UserDefaults) -> Self? {
    if let current=decode(store.data(forKey:key)){return current}
    for oldKey in ["studioPreferences.v2","studioPreferences.v1"] {
      guard var settings=decode(store.data(forKey:oldKey)) else{continue}
      if settings.theme=="system"{settings.theme="dark"}
      if settings.annotation==nil{settings.annotation="window"}
      store.set(settings.data,forKey:key)
      return settings
    }
    return nil
  }
  static func load() -> Self {
    if testing { return Self() }
    if let saved=saved(in:.standard) {return saved}
    var initial = Self()
    // Keep a previous, running 0.4 window usable without stealing its global hot key.
    if !NSRunningApplication.runningApplications(withBundleIdentifier: "local.ashyan.AshSnapStudio").isEmpty {
      initial.shortcut = "F"
    }
    UserDefaults.standard.set(initial.data, forKey: key)
    return initial
  }
}
extension Delegate {
  func setTheme() {
    let name: NSAppearance.Name? = preferences.theme == "system" ? nil :
      (preferences.theme == "dark" ? .darkAqua : .aqua)
    NSApp.appearance = name.flatMap { NSAppearance(named: $0) }
    window?.appearance = NSApp.appearance
    if preferences.theme == "system" { NSApp.appearance = nil; window?.appearance = nil }
    window?.updateLights()
  }
  func changePreferences(_ json: String) {
    guard let next = StudioPreferences.decode(Data(json.utf8)) else { return }
    let old = preferences
    preferences = next
    if !testing { UserDefaults.standard.set(next.data, forKey: StudioPreferences.key) }
    if old.theme != next.theme { setTheme() }
    if old.historyEnabled != next.historyEnabled || old.historyRoute != next.historyRoute { applyHistoryPreferences() }
    for session in [noteReview].compactMap({$0})+otherNoteWindows {session.applyPreferences()}
    if old.hints && !next.hints {dismissFeedback()}
  }
}

// The ephemeral WebKit store is intentionally not the source of truth for first run.
enum FirstVisit {
  static let key = "workspace.walkthrough.v1"
  static func needsTutorial(in defaults: UserDefaults) -> Bool {
    !["completed", "skipped"].contains(defaults.string(forKey: key) ?? "")
  }
  static func record(_ result: String, in defaults: UserDefaults) {
    guard ["completed", "skipped"].contains(result) else { return }
    defaults.set(result, forKey: key)
  }
}
