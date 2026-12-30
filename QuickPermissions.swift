import AppKit
import ScreenCaptureKit

// Permission checks never invoke grab(). The first failed check may be followed
// by a system prompt. Never take a delayed screenshot when the user returns.
struct ScreenAccessGate {
  enum Decision: Equatable { case ready, grantedNow, waiting, instructions }
  private(set) var requested = false
  mutating func evaluate(preflight: () -> Bool, request: () -> Bool) -> Decision {
    if preflight() { return .ready }
    guard !requested else { return .instructions }
    requested = true
    _ = request()
    return preflight() ? .grantedNow : .waiting
  }
}

enum CaptureFailure: Error, Equatable {
  case denied, display, stopped, service(Int)
  static func classify(_ error: Error) -> CaptureFailure {
    if let failure = error as? CaptureFailure { return failure }
    let e = error as NSError
    guard e.domain == SCStreamErrorDomain else { return .service(e.code) }
    switch e.code {
    case -3801: return .denied
    case -3813, -3814, -3815: return .display
    case -3817: return .stopped
    default: return .service(e.code)
    }
  }
}

extension Delegate {
  func logScreenAccess(_ granted: Bool) {
    guard !testing, CommandLine.arguments.contains("--authorize-screen") ||
            CommandLine.arguments.contains("--check-screen-access") else { return }
    let line = granted ? "screen-access=granted\n" : "screen-access=not-granted\n"
    FileHandle.standardOutput.write(Data(line.utf8))
  }

  func checkScreenAccess() {
    guard !testing, !busy, NSApp.modalWindow == nil, window?.attachedSheet == nil else { return }
    closeTray()
    _ = ensureScreenAccess(forCapture: false)
  }

  func ensureScreenAccess(forCapture: Bool) -> Bool {
    guard !testing else { return false }
    screenCheckToken += 1
    let decision = screenAccess.evaluate(preflight: CGPreflightScreenCaptureAccess,
                                         request: CGRequestScreenCaptureAccess)
    switch decision {
    case .ready, .grantedNow:
      logScreenAccess(true)
      if decision == .ready && forCapture { return true }
      announceScreenAccess()
    case .waiting:
      // The system may still be presenting its own dialog. Do not steal focus
      // or put an application alert on top of it.
      logScreenAccess(false)
      pulse("请允许「拾图 AI」录制屏幕 · 右击拾图图标可检查权限", error: true, duration: 4)
      watchScreenAccess(token: screenCheckToken, remaining: 45)
    case .instructions:
      logScreenAccess(false)
      showScreenInstructions()
    }
    return false
  }

  private func announceScreenAccess() {
    pulse("截图权限已开启 · " + captureHint, duration: 3, explicit: true)
  }

  // Bounded, one-shot check after an explicit request only. No pixels, window
  // lists, clipboard reads, or permission requests on the timer.
  private func watchScreenAccess(token: Int, remaining: Int) {
    guard remaining > 0, !testing else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, token == self.screenCheckToken else { return }
      if CGPreflightScreenCaptureAccess() {
        self.logScreenAccess(true)
        if !self.busy && NSApp.modalWindow == nil { self.announceScreenAccess() }
      } else {
        self.watchScreenAccess(token: token, remaining: remaining - 1)
      }
    }
  }

  func screenInstructions() -> NSAlert {
    let alert = NSAlert()
    alert.messageText = "还没有获得截图权限"
    alert.informativeText = """
      打开「隐私与安全性」中的「屏幕与系统录音」或「屏幕录制」，开启「拾图 AI」。若列表里没有它，点「＋」添加当前应用。

      开关已经打开？请先保存本组图片，再退出并重新打开拾图。右击菜单栏的拾图图标，选择「检查截图权限」即可确认。
      """
    alert.addButton(withTitle: "打开系统设置")
    alert.addButton(withTitle: "在访达中显示拾图")
    alert.addButton(withTitle: "稍后").keyEquivalent = "\u{1b}"
    return alert
  }

  private func showScreenInstructions() {
    guard !testing, NSApp.modalWindow == nil else { return }
    dismissFeedback()
    let alert = screenInstructions()
    NSApp.activate(ignoringOtherApps: true)
    switch alert.runModal() {
    case .alertFirstButtonReturn:
      handle("privacy")
      watchScreenAccess(token: screenCheckToken, remaining: 45)
    case .alertSecondButtonReturn:
      NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    default: break
    }
  }

  func reportCaptureFailure(_ error: Error) {
    switch CaptureFailure.classify(error) {
    case .denied:
      if CGPreflightScreenCaptureAccess() {
        pulse("系统拒绝了本次截图（-3801）· 保存后重新打开拾图", error: true, duration: 4)
      } else { showScreenInstructions() }
    case .display: pulse("截图来源不可用，请移到可用屏幕重试", error: true)
    case .stopped: pulse("本次截图已停止")
    case .service(let code): pulse("截图失败（\(code)）· 请稍后重试", error: true)
    }
  }
}
