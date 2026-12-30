import AppKit
import Carbon

// Global shortcuts are routed through Carbon. Editing a shortcut is local to
// ShortcutWindow. There is no keyboard monitor, event tap or clipboard watcher.
enum SnapCommand:String, CaseIterable {
  case area, window, full, delay, picker, pinClip, togglePins, describe, showBoard

  var label:String {
    switch self {
    case .area:return "框选截图"
    case .window:return "截取窗口范围"
    case .full:return "截取主屏幕"
    case .delay:return "延时 3 秒截图"
    case .picker:return "屏幕取色"
    case .pinClip:return "剪贴板贴图"
    case .togglePins:return "隐藏或显示贴图"
    case .describe:return "截图并批注"
    case .showBoard:return "显示或收起 批注"
    }
  }
  var icon:String {
    switch self {
    case .area:return "viewfinder"
    case .window:return "macwindow"
    case .full:return "display"
    case .delay:return "timer"
    case .picker:return "eyedropper"
    case .pinClip:return "pin"
    case .togglePins:return "eye.slash"
    case .describe:return "text.bubble"
    case .showBoard:return "rectangle.stack"
    }
  }
  var standard:SnapBinding {
    let key:Key
    switch self {
    case .area:key = .s
    case .window:key = .w
    case .full:key = .f
    case .delay:key = .d
    case .picker:key = .i
    case .pinClip:key = .p
    case .togglePins:key = .h
    case .describe:key = .g
    case .showBoard:key = .b
    }
    return SnapBinding(key,[.control,.shift])
  }
  static let sections:[(String,[SnapCommand])]=[
    ("截图",[.area,.window,.full,.delay,.picker]),
    ("贴图",[.pinClip,.togglePins]),
    ("批注",[.describe,.showBoard])
  ]
}

struct SnapBinding: Codable,Hashable {
  let code:UInt32
  let flags:UInt32
  var key:Key? {Key(carbonKeyCode:code)}
  var modifiers:NSEvent.ModifierFlags { .init(carbonFlags:flags) }
  init(_ key:Key,_ modifiers:NSEvent.ModifierFlags) {
    code=key.carbonKeyCode;flags=modifiers.carbonFlags
  }
  static let functions:[Key]=[.f1,.f2,.f3,.f4,.f5,.f6,.f7,.f8,.f9,.f10,.f11,.f12,.f13,.f14,.f15,.f16,.f17,.f18,.f19,.f20]
  static let letters:[Key]=[.a,.b,.c,.d,.e,.f,.g,.h,.i,.j,.k,.l,.m,.n,.o,.p,.q,.r,.s,.t,.u,.v,.w,.x,.y,.z,.zero,.one,.two,.three,.four,.five,.six,.seven,.eight,.nine]
  var functionNumber:Int? {key.flatMap{Self.functions.firstIndex(of:$0)}.map{$0+1}}
  var valid:Bool {
    guard let key,modifiers.carbonFlags==flags else{return false}
    if functionNumber != nil {return true}
    guard Self.letters.contains(key) else{return false}
    // Avoid turning normal text entry and common system editing commands into
    // global capture commands. Keep macOS screenshot keys with the system.
    let mods=modifiers
    if mods == [.command,.shift] && [.three,.four,.five,.six,.w,.b,.z,.r].contains(key){return false}
    if mods == [.control,.command] && [.q,.f].contains(key){return false}
    if mods == [.command,.option] && [.h,.m,.w,.d].contains(key){return false}
    return [NSEvent.ModifierFlags.control,.option,.shift,.command].filter{mods.contains($0)}.count >= 2
  }
  var display:String {
    var s=""
    if modifiers.contains(.control){s+="⌃"}
    if modifiers.contains(.option){s+="⌥"}
    if modifiers.contains(.shift){s+="⇧"}
    if modifiers.contains(.command){s+="⌘"}
    return s+(functionNumber.map{"F"+String($0)} ?? key?.description ?? "")
  }
  var menuKey:String {
    if let n=functionNumber,let u=Unicode.Scalar(NSF1FunctionKey+n-1) {return String(u)}
    return key?.description.lowercased() ?? ""
  }
  // Use the public keyboard settings API once per edit or startup, never on a
  // key press. Carbon flags for function keys can include the hardware fn bit.
  static func systemBindings()->Set<SnapBinding> {
    var raw:Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&raw)==noErr,
          let rows=raw?.takeRetainedValue() as? [[String:Any]] else{return []}
    return Set(rows.compactMap { item -> SnapBinding? in
      guard item[kHISymbolicHotKeyEnabled as String] as? Bool == true,
            let code=item[kHISymbolicHotKeyCode as String] as? UInt32,
            let key=Key(carbonKeyCode:code),
            let modifiers=item[kHISymbolicHotKeyModifiers as String] as? UInt32 else{return nil}
      return SnapBinding(key,NSEvent.ModifierFlags(carbonFlags:modifiers))
    })
  }
}

struct CaptureAndPin:Codable,Equatable {
  let area:SnapBinding?
  let pin:SnapBinding?
  static let single=CaptureAndPin(area:.init(.f1,[]),pin:.init(.f3,[]))
  static let standard=CaptureAndPin(area:SnapCommand.area.standard,pin:SnapCommand.pinClip.standard)
}
struct ShortcutProfile: Codable, Equatable {
  var previousPair:CaptureAndPin?
  var pair:CaptureAndPin {CaptureAndPin(area:self[.area],pin:self[.pinClip])}
  static let key="globalShortcuts.v2"
  var map=[String:SnapBinding]()
  var clickMenu=true
  var menuDefaultApplied:Bool?=true
  subscript(_ command:SnapCommand)->SnapBinding? {
    get {map[command.rawValue]}
    set {map[command.rawValue]=newValue}
  }
  init(legacy:String="S") {
    for command in SnapCommand.allCases {self[command]=command.standard}
    switch legacy {
    case "off":map.removeAll()
    case "F","D":
      // Preserve the old selection and keep the previous version's S free.
      let swap:SnapCommand = legacy == "F" ? .full:.delay
      self[.area]=swap.standard
      self[swap]=SnapBinding(legacy=="F" ? .m:.t,[.control,.shift])
    default:break
    }
  }
  static func load(_ defaults:UserDefaults,legacy:String)->Self {
    if let data=defaults.data(forKey:key),var decoded=try? JSONDecoder().decode(Self.self,from:data) {
       decoded.map.removeValue(forKey:"copyGroup")
       if decoded.menuDefaultApplied != true {decoded.clickMenu=true;decoded.menuDefaultApplied=true;decoded.save(defaults)}
       if
       decoded.map.allSatisfy({ SnapCommand(rawValue:$0.key) != nil && $0.value.valid }),
       Set(decoded.map.values).count==decoded.map.count {return decoded}
    }
    return Self(legacy:legacy)
  }
  func save(_ defaults:UserDefaults) {
    if let d=try? JSONEncoder().encode(self){defaults.set(d,forKey:Self.key)}
  }
}

final class ShortcutRegistry {
  private(set) var profile:ShortcutProfile
  private var active=[SnapCommand:HotKey]()
  private(set) var conflicts=Set<SnapCommand>()
  private var pressed=Set<SnapCommand>()
  var dispatch:((SnapCommand)->Void)?
  var refresh:(()->Void)?
  var reserved:()->Set<SnapBinding> = SnapBinding.systemBindings
  private(set) var restoredOnLaunch=false
  let defaults:UserDefaults?
  init(_ initial:ShortcutProfile,store:UserDefaults?) {profile=initial;defaults=store}
  func registered(_ command:SnapCommand)->Bool {active[command] != nil}
  func label(_ command:SnapCommand)->String? {
    guard registered(command) else{return nil}
    return profile[command]?.display
  }
  func owner(of binding:SnapBinding,except:SnapCommand)->SnapCommand? {
    SnapCommand.allCases.first{$0 != except && profile[$0]==binding}
  }
  func press(_ command:SnapCommand) {
    guard registered(command),pressed.insert(command).inserted else{return}
    dispatch?(command)
  }
  func release(_ command:SnapCommand){pressed.remove(command)}
  private func route(_ h:HotKey,to command:SnapCommand) {
    h.keyDownHandler={[weak self] in self?.press(command)}
    h.keyUpHandler={[weak self] in self?.release(command)}
  }
  private func install(_ combo:SnapBinding,for command:SnapCommand,excluding system:Set<SnapBinding>)->HotKey? {
    guard combo.valid,!system.contains(combo) else{return nil}
    if testing && combo.flags==0 && (combo.key == .f1 || combo.key == .f3) {return nil}
    // Keep ordinary combinations shared. Only user-selected function keys get
    // priority, so startup with the default profile never preempts another app.
    let h=HotKey(carbonKeyCode:combo.code,carbonModifiers:combo.flags,exclusive:combo.functionNumber != nil)
    guard HotKeysController.hotKeys.values.contains(where:{$0.identifier==h.identifier && $0.carbonEventHotKey != nil}) else{return nil}
    route(h,to:command)
    return h
  }
  func start() {
    let system=reserved()
    restoredOnLaunch=false
    // A previously selected pair must never restart with just one active key.
    // If a system shortcut was enabled while the app was closed, revert to the
    // user's previous pair when possible, keeping all other shortcuts intact.
    let preset=profile.previousPair
    if let original=preset,active[.area]==nil,active[.pinClip]==nil,
       applyPair(profile.pair,previous:original,excluding:system) != nil {
      if applyPair(original,previous:nil,excluding:system)==nil {
        restoredOnLaunch=true
        if let defaults {profile.save(defaults)}
      } else {
        conflicts.formUnion([.area,.pinClip])
      }
    }
    for command in SnapCommand.allCases where !registered(command) {
      if preset != nil && (command == .area || command == .pinClip) {continue}
      guard let binding=profile[command] else{continue}
      if let hot=install(binding,for:command,excluding:system) {
        active[command]=hot;conflicts.remove(command)
      }else{conflicts.insert(command)}
    }
    refresh?()
  }
  func stop(){active.removeAll();pressed.removeAll();conflicts.removeAll();restoredOnLaunch=false}
  private func changed() {
    if let defaults {profile.save(defaults)}
    refresh?()
  }
  func setClickMenu(_ enabled:Bool) {profile.clickMenu=enabled;changed()}
  @discardableResult func set(_ command:SnapCommand,_ binding:SnapBinding?)->String? {
    if let b=binding {
      guard b.valid else{return "请用两个修饰键加字母或数字，或按 F1 至 F20。"}
      if let other=owner(of:b,except:command){return b.display+" 已分配给「"+other.label+"」。请换一个组合。"}
      if b==profile[command] && registered(command){return nil}
      if b==profile[command],profile.previousPair != nil,command == .area || command == .pinClip {
        if let error=applyPair(profile.pair,previous:profile.previousPair,excluding:reserved()){return error}
        changed();return nil
      }
      guard let h=install(b,for:command,excluding:reserved()) else{return b.display+" 已被系统或其他应用占用。请换一个组合。"}
      active[command]=h
    }else{active.removeValue(forKey:command)}
    if command == .area || command == .pinClip {profile.previousPair=nil}
    profile[command]=binding
    pressed.remove(command);conflicts.remove(command);changed()
    return nil
  }
  // Acquire both replacements while the previous bindings remain usable.
  // Temporary registrations are released on every early exit.
  @discardableResult func changePair(_ pair:CaptureAndPin,remember:Bool)->String? {
    if let error=applyPair(pair,previous:remember ? profile.pair:nil,excluding:reserved()){return error}
    changed();return nil
  }
  private func applyPair(_ pair:CaptureAndPin,previous:CaptureAndPin?,excluding system:Set<SnapBinding>)->String? {
    var proposed=profile
    proposed[.area]=pair.area;proposed[.pinClip]=pair.pin
    let targets:[SnapCommand]=[.area,.pinClip]
    for cmd in targets {
      guard let b=proposed[cmd] else{continue}
      guard b.valid else{return "无法使用这个组合，原快捷键已保留。"}
      if system.contains(b) {return b.display+" 已被系统占用。原快捷键已保留。"}
      if let owner=SnapCommand.allCases.first(where:{$0 != cmd && proposed[$0]==b}) {
        return b.display+" 已分配给「"+owner.label+"」。原快捷键已保留。"
      }
    }
    var staged=[SnapCommand:HotKey]()
    for cmd in targets {
      guard let b=proposed[cmd] else{continue}
      if let owner=targets.first(where:{profile[$0]==b}),let existing=active[owner] {
        staged[cmd]=existing;continue
      }
      guard let hot=install(b,for:cmd,excluding:system) else{return b.display+" 已被占用，请释放后重试。原快捷键已保留。"}
      staged[cmd]=hot
    }
    proposed.previousPair=previous
    for cmd in targets {
      if let h=staged[cmd] {route(h,to:cmd)}
      active[cmd]=staged[cmd];conflicts.remove(cmd);pressed.remove(cmd)
    }
    profile=proposed;return nil
  }
  var registrationSummary:String {
    let registered=SnapCommand.allCases.filter{self.registered($0)}
    let matches=registered.filter{profile[$0]==$0.standard}.count
    let functionKeys=registered.filter{profile[$0]?.functionNumber != nil}.count
    return "registered=\(registered.count) matchingDefaults=\(matches) functionKeys=\(functionKeys) conflicts=\(conflicts.count)"
  }
  func restoreDefaults() {
    stop();profile=ShortcutProfile();start();changed()
  }
  var summary:String {
    var data=[String:Any]()
    data["menu"]=profile.clickMenu
    data["entries"]=SnapCommand.allCases.map{ command -> [String:Any] in
      ["name":command.rawValue,"label":command.label,"value":profile[command]?.display ?? "未设置","conflict":conflicts.contains(command)]
    }
    return String(data: (try? JSONSerialization.data(withJSONObject:data)) ?? Data(),encoding:.utf8) ?? "{}"
  }
}
