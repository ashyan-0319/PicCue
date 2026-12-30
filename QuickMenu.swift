import AppKit

extension Delegate {
  func makeStatusMenu(){
    let menu=NSMenu(title:"拾图 AI")
    menu.autoenablesItems=false
    statusMenu=menu
    @discardableResult func add(_ target:NSMenu,_ label:String,_ value:String,_ icon:String?=nil)->NSMenuItem {
      let row=target.addItem(withTitle:label,action:#selector(action(_:)),keyEquivalent:"")
      row.target=self;row.representedObject=value
      if let icon {row.image=SnapIcon.image(icon)}
      return row
    }
    let extra=NSMenu(title:"更多操作")
    extra.autoenablesItems=false
    for (_,group) in SnapCommand.sections {
      let compact=group.contains(.describe)
      if group.contains(.pinClip) {add(menu,"历史剪贴板","history","clipboard")}
      for cmd in group {
        commands[cmd]=add(compact || cmd == .picker ? extra:menu,cmd.label,cmd.rawValue,cmd.icon)
      }
      if !compact {menu.addItem(.separator())}
    }
    let resume=add(menu,"继续对比","resumeComparison","rectangle.split.3x1")
    menu.removeItem(resume);menu.insertItem(resume,at:1);resume.isHidden=true
    let drafts=add(menu,"其他批注窗口","noteWindows","note.window")
    menu.setSubmenu(NSMenu(title:"其他批注窗口"),for:drafts);drafts.isHidden=true
    add(menu,"恢复贴图鼠标操作","unlockPins","cursorarrow").isHidden=true
    extra.addItem(.separator())
    add(extra,"临时显示截图浮条","launcher","rectangle.bottomthird.inset.filled")
    add(extra,"关闭全部贴图","clearPins","xmark.square")
    extra.addItem(.separator())
    add(extra,"功能图解…","tour","book")
    add(extra,"原屏标注练习","quickPractice","book")
    add(extra,"批注入门","notesHelp","text.bubble")
    menu.setSubmenu(extra,for:add(menu,"更多操作","more","ellipsis.circle"))
    add(menu,"检查截图权限…","checkScreenAccess","lock.shield")
    add(menu,"全局快捷键…","shortcuts","keyboard")
    add(menu,"自定义工具栏…","toolbar","gearshape")
    let prefs=add(menu,"设置…","preferences","gearshape")
    prefs.keyEquivalent=",";prefs.keyEquivalentModifierMask = .command
    menu.addItem(.separator())
    let quit=menu.addItem(withTitle:"退出拾图",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
    quit.target=NSApp
    if !testing {
      item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
      if let b=item.button {
        b.target=self;b.action = #selector(statusClick(_:))
        b.sendAction(on:[.leftMouseUp,.rightMouseUp,.otherMouseUp])
        b.setAccessibilityLabel("拾图 AI")
      }
    }
    updateStatus()
  }
  func bindShortcuts(){
    shortcuts.dispatch={[weak self] c in
      guard let self else{return}
      if let panel=self.shortcutPanel,panel.window.isKeyWindow,panel.edited != nil {
        if let value=self.shortcuts.profile[c]{panel.accept(value)}
        return
      }
      self.dispatchShortcut(c)
    }
    shortcuts.refresh={[weak self] in
      self?.updateStatus();self?.shortcutPanel?.update();self?.syncShortcuts()
      guard let self else{return}
      for note in [self.noteReview].compactMap({$0})+self.otherNoteWindows {note.applyPreferences()}
    }
    shortcuts.start()
  }
  func syncShortcuts() {
    // A settings change must never instantiate the full editor.
    if ready {call("keyboard",shortcuts.summary)}
  }
  func openShortcuts(){
    guard !busy else{return}
    closeTray();dismissFeedback()
    if shortcutPanel==nil {shortcutPanel=ShortcutPanel(shortcuts)}
    shortcutPanel?.show()
  }
  var captureHint:String {
    shortcuts.label(.area).map{"按 "+$0+" 框选截图"} ?? "右击菜单栏的拾图图标，选择「框选截图」"
  }
  func statusImage(_ feedback:String?=nil) -> NSImage? {
    let symbol=feedback ?? (delaying ? "timer" : "ashsnap.status")
    return SnapIcon.image(symbol) ?? SnapIcon.image("viewfinder")
  }
  func updateStatus(icon:String?=nil) {
    syncNoteReturn()
    guard !commands.isEmpty else{return}
    if let resume=statusMenu.items.first(where:{$0.representedObject as? String=="resumeComparison"}) {
      resume.isHidden=comparison==nil
      resume.isEnabled = !busy && comparison?.capturing != true
      resume.title=comparison?.needsSecond==true ? "继续对比 · 添加第二张图":"继续对比"
    }
    let pending=resumeNotes ?? noteReview
    let canResume = !busy && (pending?.foldOrder ?? 0)>0
    if let history=statusMenu.items.first(where:{$0.representedObject as? String=="history"}) {
      history.isHidden=false
      history.isEnabled = !busy
    }
    for cmd in SnapCommand.allCases {
      guard let row=commands[cmd] else{continue}
      var label=cmd.label
      if cmd == .pinClip {row.toolTip="贴出一张图片、一段文字或一个十六进制颜色值"}
      if cmd == .togglePins {
        label=hiddenPins ? "显示全部贴图":"隐藏全部贴图"
        row.image=SnapIcon.image(hiddenPins ? "eye":"eye.slash")
      }
      if cmd == .delay && delaying {label="取消延时截图"}
      if cmd == .showBoard {
        if canResume {label="继续批注"}
        else if let active=noteReview {label=active.displayed ? "收起批注":"继续批注"}
        else {label=lastNotes != nil ? "回看最近批注":otherNoteWindows.isEmpty ? "打开批注":"继续批注"}
      }
      if let parent=referencePick,!parent.capturing {
        if cmd == .describe || cmd == .area {label="框选参考图 · 批注 "+String(parent.index+1)}
        if cmd == .showBoard {label="返回原批注"}
      }
      if shortcuts.conflicts.contains(cmd){label+="（按键已占用）"}
      if row.title != label {row.title=label}
      if let shortcut=shortcuts.profile[cmd],shortcuts.registered(cmd) {
        row.keyEquivalent=shortcut.menuKey;row.keyEquivalentModifierMask=shortcut.modifiers
      }else{row.keyEquivalent=""}
      row.isEnabled = (cmd != .togglePins || !pins.isEmpty)
    }
    if let item=statusMenu.items.first(where:{$0.representedObject as? String=="noteWindows"}),let list=item.submenu {
      list.removeAllItems()
      for note in otherNoteWindows.reversed() where note.viewer != nil && !note.closed {
        let suffix=(note.foldOrder>0 ? " · 已收起":"")+(note.dirty ? " · 未完成":"")
        let title="窗口 "+String(note.serial)+"　"+String(note.count)+" 处批注"+suffix
        let row=list.addItem(withTitle:title,action:#selector(restoreNoteWindow(_:)),keyEquivalent:"")
        row.tag=note.serial;row.target=self
      }
      item.isHidden=list.items.isEmpty
    }
    statusMenu.items.first(where:{$0.representedObject as? String=="unlockPins"})?.isHidden = !hasPassThrough
    for row in statusMenu.items.compactMap({$0.submenu}).flatMap({$0.items}) {
      switch row.representedObject as? String {
      case "clearPins":row.isEnabled = !pins.isEmpty
      case "launcher":row.title = tray == nil ? "临时显示截图浮条":"收起截图浮条"
      default:break
      }
    }
    guard let button=item?.button else{return}
    button.image=statusImage(icon)
    let a=shortcuts.label(.area).map{"（"+$0+"）"} ?? ""
    var tip=shortcuts.profile.clickMenu ? "单击打开菜单，按住 ⌥ 单击截图" : "单击截图"+a+"，右击打开菜单"
    if delaying {tip="正在延时，单击取消"}
    button.toolTip=tip;button.setAccessibilityHelp(tip)
  }
  @objc func restoreNoteWindow(_ item:NSMenuItem){
    guard !busy,let note=otherNoteWindows.first(where:{$0.serial==item.tag}) else{return}
    note.show()
  }
  enum StatusRoute {case capture,menu,pin,cancel}
  func statusRoute(_ type:NSEvent.EventType?,_ flags:NSEvent.ModifierFlags)->StatusRoute {
    if type == .rightMouseUp || flags.contains(.control) || type == .keyDown || type==nil {return .menu}
    if delaying {return .cancel}
    if type == .otherMouseUp {return .pin}
    return flags.contains(.option) != shortcuts.profile.clickMenu ? .menu:.capture
  }
  @objc func statusClick(_ b:NSStatusBarButton) {
    let event=NSApp.currentEvent
    switch statusRoute(event?.type,event?.modifierFlags ?? []) {
    case .menu:
      trackingStatusMenu=true
      defer {trackingStatusMenu=false}
      if historyPanel?.automatic==true {historyPanel?.fold()}
      updateStatus();b.highlight(true)
      let y=b.isFlipped ? b.bounds.maxY+1:b.bounds.minY-1
      statusMenu.popUp(positioning:nil,at:.init(x:0,y:y),in:b)
      b.highlight(false)
    case .cancel:cancelDelay()
    case .pin:dispatchShortcut(.pinClip)
    case .capture:dispatchShortcut(.area)
    }
  }
  func dispatchShortcut(_ command:SnapCommand) {
    if comparison?.capturing==true {return}
    if let parent=referencePick {
      if !parent.capturing {
        if command == .showBoard {restoreNoteParent()}
        else if [.area,.describe,.window].contains(command){startNoteReference()}
        else {parent.chooser?.orderFrontRegardless()}
      }
      return
    }
    if command == .showBoard,!busy,let target=resumeNotes,!target.closed,
       target.viewer?.isMiniaturized==true || target.viewer?.isVisible==false ||
       (target.viewer==nil && target===lastNotes) {
      showNotes()
      return
    }
    if let session=keyedNotes {
      switch command {
      case .showBoard:
        if session.inline {session.command("preview")}
        else {session.minimize()}
      case .describe where session.inline && session.active>=0:session.command("reference")
      default:
        if session.inline {session.notify("点位置或拖动框选，⌘回车复制给 AI。");return}
        if command == .describe || command == .area {capture(command.rawValue)}
      }
      if session.inline || command == .showBoard || command == .describe || command == .area {return}
    }
    if let editor=quickEditor,!editor.tutorial {
      guard editor.motion == .idle else{return}
      if let text=editor.window?.firstResponder as? NSTextView,text.hasMarkedText(){
        editor.say("请先确认输入的文字");return
      }
      if command == .showBoard,!foldedNotes.isEmpty,!editor.editingSticker,!editor.tutorial {
        // A user returning to a draft must not start a new annotation on this shot.
        editor.say(editor.selection.isEmpty ? "先结束当前截图，再点「继续批注」。":"回车复制或 Esc 取消，再点「继续批注」。")
        return
      }
      if command == .showBoard {
        if editor.selection.isEmpty {editor.annotateOnPick=true;editor.say("框选后，直接点位置写批注。")}
        else {editor.perform(.annotate)}
      } else if command == .pinClip {
        if editor.selection.isEmpty {editor.say("请先框选要贴出的区域。")}
        else {editor.perform(.pin)}
      } else if command == .describe {
        if editor.selection.isEmpty {editor.annotateOnPick=true;editor.say("框选后，直接点位置写批注。")}
        else {editor.perform(.annotate)}
      } else if command == .picker {
        editor.choose(.eyedropper)
      } else {editor.say("当前正在截图，双击复制或按 Esc 退出。")}
      return
    }
    if command == .delay && delaying {cancelDelay();return}
    if quickEditor?.tutorial==true {
      if !testing {FirstVisit.record("skipped",in:.standard)}
      releaseOverlay(restore:false)
    }
    guard !busy,window?.attachedSheet==nil,NSApp.modalWindow==nil else{return}
    if let testDispatch,testing {testDispatch(command);return}
    switch command {
    case .area,.window,.full,.delay,.describe,.picker:
      shortcutPanel?.window.orderOut(nil)
      capture(command.rawValue)
    case .pinClip: pinClipboard()
    case .togglePins: togglePins()
    case .showBoard: showNotes()
    }
  }
  func startupHint() {
    updateStatus()
    guard !testing else{return}
    let first="intro.quickMenu.v1"
    if shortcuts.restoredOnLaunch {
      pulse("单键模式不可用 · 已恢复原来的截图和贴图快捷键",error:true)
    }else if shortcuts.profile.map.isEmpty {
      if !UserDefaults.standard.bool(forKey:first) {pulse("快捷键已关闭 · 右击菜单栏的拾图图标可重新设置",duration:2.5);UserDefaults.standard.set(true,forKey:first)}
    }else if !shortcuts.conflicts.isEmpty {
      pulse("快捷键已占用 · 右击菜单栏的拾图图标查看",error:true)
    }else if preferences.hints && !UserDefaults.standard.bool(forKey:first) {
      UserDefaults.standard.set(true,forKey:first)
      pulse(shortcuts.profile.clickMenu ? "单击菜单栏图标打开菜单" : "单击菜单栏图标截图 · 右击打开菜单",duration:2.1)
    }
  }
  func dismissFeedback(){
    statusGeneration+=1;feedback?.orderOut(nil);feedback=nil;updateStatus()
  }
  // A transient, click-through confirmation. A normal single copy never
  // creates an on-screen panel. All progress UI disappears before capture.
  func pulse(_ text:String="",error:Bool=false,duration:TimeInterval=1.4,explicit:Bool=false) {
    dismissFeedback()
    let generation=statusGeneration
    updateStatus(icon:delaying ? "timer":(error ? "exclamationmark.circle":"checkmark.circle"))
    if !text.isEmpty && (preferences.hints || error || explicit),let screen=pointerScreen {
      let label=snapLabel(text,13,.medium)
      label.sizeToFit()
      let w=min(screen.visibleFrame.width-30,label.frame.width+34),v=screen.visibleFrame
      let rect=NSRect(x:round(v.midX-w/2),y:v.maxY-54,width:w,height:34)
      let bg=SnapSurface(frame:NSRect(origin:.zero,size:rect.size))
      label.alignment = .center;label.frame=NSRect(x:10,y:8,width:w-20,height:19)
      bg.addSubview(label);bg.corner=10
      let panel=snapPanel(rect,view:bg,floating:true)
      panel.ignoresMouseEvents=true;panel.orderFrontRegardless();feedback=panel
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+(error ? max(2.6,duration):duration)){ [weak self] in
      if self?.statusGeneration==generation {self?.dismissFeedback()}
    }
  }
}
