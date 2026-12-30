import AppKit
import ScreenCaptureKit

extension Delegate {
  func runPermissionChecks() -> Never {
    guard testing else { fail("权限测试只可在自测中运行") }
    func verify(_ result: Bool, _ step: String) {
      if !result { fail("权限自测失败 " + step) }
    }
    var gate = ScreenAccessGate()
    var allowed = false, count = 0
    func check() -> ScreenAccessGate.Decision {
      gate.evaluate(preflight: { allowed }, request: { count += 1; return false })
    }
    verify(check() == .waiting && count == 1, "首次等待系统")
    verify(check() == .instructions && count == 1, "不重复申请")
    allowed = true
    verify(check() == .ready && count == 1, "系统授权后恢复")
    allowed = false
    verify(check() == .instructions && count == 1, "撤销后不重复申请")
    gate = ScreenAccessGate()
    verify(gate.evaluate(preflight: { allowed }, request: { allowed = true; return true }) == .grantedNow,
           "授权时不自动截图")
    gate = ScreenAccessGate()
    verify(check() == .ready && count == 1 && !gate.requested, "重启后直接可用")
    func classify(_ c: Int) -> CaptureFailure {
      CaptureFailure.classify(NSError(domain: SCStreamErrorDomain, code: c))
    }
    verify(classify(-3801) == .denied && classify(-3817) == .stopped, "拒绝与停止")
    for c in [-3813,-3814,-3815] { verify(classify(c) == .display, "显示器 \(c)") }
    for c in [-3802,-3803,-3811,-3812,-3821,-3823] { verify(classify(c) == .service(c), "服务 \(c)") }
    verify(CaptureFailure.classify(NSError(domain: NSCocoaErrorDomain, code: -3801)) == .service(-3801),
           "不同错误域禁止误判")
    verify(CaptureFailure.classify(CaptureFailure.display) == .display, "拔出显示器")
    menus()
    verify(statusMenu.items.filter { ($0.representedObject as? String) == "checkScreenAccess" }.count == 1,
           "菜单栏有唯一检查入口")
    let instructions = screenInstructions()
    verify(instructions.buttons.count == 3 && instructions.buttons.last?.keyEquivalent == "\u{1b}",
           "设置、定位和取消")
    checkScreenAccess()
    capture("area")
    verify(!busy && !screenAccess.requested && screenCheckToken == 0 && overlay == nil && view == nil,
           "测试不申请权限、不截图、不创建参考板")
    print("PASS access state, prompt suppression, relaunch, revocation, error domains, menu, dry run")
    exit(0)
  }
}
