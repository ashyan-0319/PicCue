import AppKit

// The window itself is the recorder. Only the selected row receives keys and
// recording always ends on focus loss. No accessibility permission is needed.
final class ShortcutWindow:NSWindow {
  var recording=false
  var receive:((NSEvent)->Void)?
  var endRecording:(()->Void)?
  var dismiss:(()->Void)?
  override func performKeyEquivalent(with e:NSEvent)->Bool {
    if recording {receive?(e);return true}
    return super.performKeyEquivalent(with:e)
  }
  override func sendEvent(_ event:NSEvent) {
    if recording && event.type == .keyDown {receive?(event);return}
    if event.type == .keyDown && event.keyCode==53 {dismiss?();return}
    super.sendEvent(event)
  }
  override func resignKey(){endRecording?();super.resignKey()}
  override func close(){endRecording?();super.close()}
}

final class KeySurface:NSView {
  override var isFlipped:Bool{true}
}
final class ShortcutPanel {
  let registry:ShortcutRegistry
  let window:ShortcutWindow
  let content=KeySurface(frame:.zero)
  let explanation=snapLabel("",13,.regular,muted:true)
  let tip=snapLabel("",12,.regular,muted:true)
  let leftClick=NSSegmentedControl(labels:["直接截图","打开菜单"],trackingMode:.selectOne,target:nil,action:nil)
  let reset=SnapButton("arrow.counterclockwise","恢复默认",width:91)

  let single=SnapButton("","F1 截图 · F3 贴图",width:155)
  var edited:SnapCommand?
  var bindings=[SnapCommand:SnapButton]()
  var clears=[SnapCommand:SnapButton]()
  var badges=[SnapCommand:NSTextField]()
  var resetting=false
  let width:CGFloat=466, height:CGFloat=620
  init(_ registry:ShortcutRegistry) {
    self.registry=registry
    window=ShortcutWindow(contentRect:.init(x:0,y:0,width:width,height:height),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false
    window.titlebarAppearsTransparent=true;window.titleVisibility = .hidden
    window.title="拾图 · 全局快捷键";window.isMovableByWindowBackground=true
    window.isRestorable=false;window.contentView=content
    window.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
    window.tabbingMode = .disallowed
    window.receive={[weak self] event in self?.handle(event)}
    window.endRecording={[weak self] in self?.cancel()}
    window.dismiss={[weak self] in self?.window.close()}
    content.frame=NSRect(x:0,y:0,width:width,height:height)
    let title=snapLabel("全局快捷键",16,.semibold)
    title.alignment = .center
    place(title,73,9,width-146,24)
    place(explanation,24,47,250,22)
    single.keycap=true
    single.run={[weak self] in self?.switchPair()}
    place(single,292,43,154,29)
    var y:CGFloat=80
    for (section,group) in SnapCommand.sections {
      let heading=snapLabel(section,12,.medium,muted:true)
      place(heading,25,y,width-50,19)
      y+=23
      let block=NSBox()
      block.boxType = .custom;block.borderWidth=1
      block.borderColor=NSColor.separatorColor.withAlphaComponent(0.22)
      block.fillColor=NSColor.controlBackgroundColor;block.cornerRadius=10
      place(block,20,y,width-40,CGFloat(group.count)*36)
      for (index,command) in group.enumerated() {
        if index>0 {
          let rule=NSBox();rule.boxType = .separator;place(rule,59,y,width-89,1)
        }
        let glyph=NSImageView()
        glyph.image=SnapIcon.image(command.icon)
        glyph.contentTintColor = .secondaryLabelColor
        place(glyph,33,y+10,16,16)
        let row=snapLabel(command.label,13,.regular)
        place(row,60,y+8,154,21)
        let badge=snapLabel("已占用",12,.medium)
        badge.textColor = .systemRed;badge.alignment = .right;badge.isHidden=true;badges[command]=badge
        place(badge,213,y+8,62,20)
        let key=SnapButton("","",width:115,help:"更改「"+command.label+"」的快捷键"){[weak self] in self?.edit(command)}
        key.keycap=true;key.setAccessibilityRole(.button)
        place(key,283,y+5,115,26);bindings[command]=key
        let clear=SnapButton("xmark.circle",width:28,help:"关闭「"+command.label+"」的快捷键"){[weak self] in self?.clearOrRestore(command)}
        clear.secondaryControl = true
        place(clear,405,y+4,28,28);clears[command]=clear
        y+=36
      }
      y+=11
    }
    let click=snapLabel("单击菜单栏图标",13,.medium)
    place(click,24,546,156,22)
    leftClick.selectedSegment=registry.profile.clickMenu ? 1:0
    leftClick.target=self;leftClick.action = #selector(toggleClick(_:));leftClick.segmentStyle = .rounded
    leftClick.setAccessibilityLabel("单击菜单栏图标")
    place(leftClick,251,543,195,29)
    tip.maximumNumberOfLines=2;tip.lineBreakMode = .byWordWrapping
    place(tip,24,582,330,33)
    reset.tint = .secondaryLabelColor;reset.run = {[weak self] in self?.restore()}
    place(reset,355,581,93,28)
    window.center();update()
  }
  func place(_ v:NSView,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat){
    v.frame = .init(x:x,y:y,width:w,height:h);content.addSubview(v)
  }
  func show(){
    cancel()
    NSApp.activate(ignoringOtherApps:true)
    window.makeKeyAndOrderFront(nil)
  }
  @objc func toggleClick(_ control:NSSegmentedControl) {
    cancel()
    registry.setClickMenu(control.selectedSegment==1)
    update("已设置。右击菜单栏图标始终可以打开菜单。")
  }
  func cancel(){edited=nil;resetting=false;update()}
  func edit(_ command:SnapCommand){
    if edited==command {cancel();return}
    resetting=false;edited=command;update()
  }
  func switchPair(){
    edited=nil;resetting=false
    let profile=registry.profile,restore=profile.pair == .single
    let target=restore ? (profile.previousPair ?? .standard):.single
    if let error=registry.changePair(target,remember:!restore) {
      let old=[registry.label(.area),registry.label(.pinClip)].compactMap{$0}.joined(separator:"、")
      update(error+(old.isEmpty ? "":"\n仍可用 "+old+"。"),error:true)
      let reason=error.hasPrefix("F1 ") ? "F1 不可用":error.hasPrefix("F3 ") ? "F3 不可用":"无法切换"
      explanation.stringValue=reason+"，已保留原设置。"
      explanation.textColor = .systemRed
      explanation.toolTip=tip.stringValue
      single.setAccessibilityLabel(single.caption+"。"+explanation.stringValue)
      return
    }
    update(restore ? "已恢复之前的截图与贴图快捷键。":"F1 截图，F3 贴图。部分键盘还需要按住 fn。")
  }
  func clearOrRestore(_ command:SnapCommand){
    if edited==command {cancel();return}
    // A row action is immediate. Even if it fails, the next key should never
    // be treated as a recording unless the user tapped the keycap itself.
    edited=nil;resetting=false
    let retry=registry.conflicts.contains(command)
    let value=retry ? registry.profile[command]:(registry.profile[command] == nil ? command.standard:nil)
    if let error=registry.set(command,value) {
      update(error,error:true)
      badges[command]?.stringValue=retry ? "未启用":"未恢复"
      badges[command]?.isHidden=false
      return
    }
    update(value == nil ? "已关闭「"+command.label+"」快捷键，菜单仍可用。" : "已启用「"+command.label+"」快捷键。")
  }
  func restore(){
    if !resetting {edited=nil;resetting=true;update("再次点按将恢复全部快捷键和图标点击方式。");return}
    resetting=false;registry.restoreDefaults()
    update(registry.conflicts.isEmpty ? "已恢复默认快捷键。" : nil)
  }
  func handle(_ event:NSEvent) {
    guard edited != nil,!event.isARepeat else{return}
    if event.keyCode==53 {cancel();return}
    if event.keyCode==51 || event.keyCode==117 {accept(nil);return}
    guard let key=Key(carbonKeyCode: UInt32(event.keyCode)) else{
      update("请使用字母、数字或功能键。",error:true);return
    }
    accept(SnapBinding(key,event.modifierFlags))
  }
  func accept(_ value:SnapBinding?){
    guard let command=edited else{return}
    if let error=registry.set(command,value){
      update(error,error:true);return
    }
    edited=nil;resetting=false
    update(value == nil ? "已关闭「"+command.label+"」快捷键，菜单仍可用。" : "已保存「"+command.label+"」的快捷键。")
  }
  func update(_ message:String?=nil,error:Bool=false) {
    window.recording = edited != nil
    leftClick.selectedSegment=registry.profile.clickMenu ? 1:0
    for command in SnapCommand.allCases {
      let v=registry.profile[command],conflict=registry.conflicts.contains(command)
      let label=edited==command ? "请按快捷键" : v?.display ?? "点按设置"
      let b=bindings[command]
      b?.caption=label;b?.prominent = edited==command
      b?.tint = v==nil ? .secondaryLabelColor:nil
      b?.setAccessibilityLabel(command.label+"　"+label+(conflict ? "，已占用":""))
      let c=clears[command]
      let retry=(conflict || v==nil) && edited != command
      c?.glyph=retry ? "arrow.counterclockwise":"xmark.circle"
      let help=edited==command ? "取消录入":conflict ? "重试注册":v==nil ? "恢复默认按键":"关闭快捷键"
      c?.toolTip=help+" · "+command.label;c?.setAccessibilityLabel(help+command.label)
      let badInput=error && edited==command
      let warning=badInput ? (message?.contains("已分配")==true ? "已重复" : (message?.contains("占用")==true ? "已占用":"换一组")) : "已占用"
      badges[command]?.stringValue=warning
      badges[command]?.isHidden = !(badInput || (conflict && edited != command))
      if badInput {b?.setAccessibilityLabel(command.label+"，"+warning+"，"+(message ?? ""))}
    }
    reset.caption=resetting ? "确认恢复":"恢复默认";reset.tint=resetting ? .systemRed:.secondaryLabelColor
    reset.setAccessibilityLabel(reset.caption)
    let paired=registry.profile.pair == .single
    explanation.textColor = .secondaryLabelColor
    explanation.toolTip=nil
    explanation.stringValue=paired ? (registry.registered(.area) && registry.registered(.pinClip) ? "单键模式已开启。":"单键模式不可用，可重试或恢复。"):"点右侧按键修改，或一键切换。"
    single.caption=paired ? "恢复原来的两项":"F1 截图 · F3 贴图"
    single.toolTip=paired ? "恢复之前的截图与贴图快捷键":"切换后拾图优先响应 F1 和 F3。若系统保留其中一项或注册失败，保留原设置。"
    single.setAccessibilityLabel(single.caption)
    var text=paired ? "F1 截图，F3 贴图。部分键盘还需要按住 fn。":"切换后拾图优先响应 F1 和 F3。\n若有一个键无法使用，保留原设置。"
    if registry.profile.map.isEmpty {text="全局快捷键已关闭。点按设置，或恢复默认。"}
    if !registry.conflicts.isEmpty {text="已占用的按键未启用，点按修改或重试。"}
    if edited != nil {text="按两个修饰键加字母或数字，或按功能键。\nEsc 取消，删除键关闭此项。"}
    tip.stringValue=message ?? text
    tip.textColor = error ? .systemRed:.secondaryLabelColor
    tip.toolTip=tip.stringValue
  }
}
