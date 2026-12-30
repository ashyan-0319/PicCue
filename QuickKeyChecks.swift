import AppKit

// All keyboard events below are dispatched to test views directly. No global
// keystrokes are generated. GUI snapshots target only this process.
extension Delegate {
  // Parent holds a temporary key in another process. Check the labelled pair
  // transaction with real Carbon handles, without pressing or reserving F1/F3.
  private func checkCompanion() -> Never {
    let mods:NSEvent.ModifierFlags=[.command,.control,.option,.shift]
    let pair=CaptureAndPin(area:.init(.f20,mods),pin:.init(.f19,mods))
    var original=ShortcutProfile(legacy:"off")
    original[.area]=SnapBinding(.f7,mods);original[.pinClip]=SnapBinding(.f8,mods)
    let r=ShortcutRegistry(original,store:nil)
    r.start()
    guard r.registered(.area),r.registered(.pinClip),
          r.changePair(pair,remember:true) != nil,r.profile==original,
          r.registered(.area),r.registered(.pinClip) else {fail("跨进程注册冲突未保留原组合")}
    // If the staged first hot key leaked, registering it again would fail.
    guard r.set(.picker,pair.area)==nil,r.registered(.picker) else {fail("失败后未释放首个候选键")}
    r.stop()
    var enabled=original
    enabled.previousPair=original.pair
    enabled[.area]=pair.area;enabled[.pinClip]=pair.pin
    let cold=ShortcutRegistry(enabled,store:nil)
    cold.start()
    guard cold.restoredOnLaunch,cold.profile==original,cold.registered(.area),
          cold.registered(.pinClip),cold.conflicts.isEmpty else{fail("重新启动后未能恢复之前的按键")}
    cold.stop()
    print("PASS independent process, exclusive-key collision, staged-key cleanup and relaunch fallback")
    exit(0)
  }
  func runShortcutTest() {
    guard testing else{return}
    let args=CommandLine.arguments
    if args.contains("--companion") {checkCompanion()}
    menus()
    if args.contains("--photo") {
      openShortcuts()
      guard let panel=shortcutPanel else{fail("没有快捷键窗口")}
      panel.window.appearance=NSAppearance(named:args.contains("--dark") ? .darkAqua:.aqua)
      if args.contains("--record"){panel.edit(.describe)}
      if args.contains("--duplicate"){panel.edit(.describe);panel.accept(.init(.s,[.control,.shift]))}
      if args.contains("--pair-blocked") {
        shortcuts.reserved={Set([SnapBinding(.f3,[])])}
        panel.switchPair()
      }
      if args.contains("--blink"){pulse("已复制",duration:4)}
      DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
        guard #available(macOS 14.4,*) else {self.fail("自测窗口采集需 macOS 14.4")}
        Task { @MainActor in
          do {
            let d=try await self.editorSnapshot(self.feedback ?? panel.window)
            try d.write(to:URL(fileURLWithPath:fileSystem.currentDirectoryPath).appendingPathComponent("editor-preview.png"))
            exit(0)
          } catch {self.fail("无法采集本机快捷键窗口")}
        }
      }
      return
    }
    DispatchQueue.main.asyncAfter(deadline:.now()+34){self.fail("快捷键自测超时")}
    func verify(_ good:Bool,_ label:String) {if !good {fail("快捷键验证失败 "+label)}}
    guard let mark=statusImage() else {fail("菜单栏图标缺失")}
    verify(SnapIcon.paths["ashsnap.status"] != nil && mark === SnapIcon.image("ashsnap.status") &&
           mark.isTemplate && mark.size==NSSize(width:16,height:16),"菜单栏单色模板")
    delaying=true
    verify(statusImage() === SnapIcon.image("timer"),"延时图标")
    delaying=false
    for icon in ["checkmark.circle","exclamationmark.circle"] {
      verify(statusImage(icon) === SnapIcon.image(icon) && statusImage() === mark,"提示后恢复菜单栏图标")
    }
    let domain="local.ashyan.TestKeys."+UUID().uuidString
    guard let temporary=UserDefaults(suiteName:domain) else {fail("无法创建独立偏好")}
    let base=ShortcutProfile()
    for old in ["S","D","F","off"] {
      let next=ShortcutProfile.load(temporary,legacy:old)
      verify(next[.area]?.display==(old=="off" ? nil : "⌃⇧"+old),"迁移 "+old)
      verify(Set(next.map.values).count==next.map.count,"迁移重复 "+old)
      if old=="off" {verify(next.map.isEmpty,"旧版关闭快捷键后升级不能自动注册")}
    }
    verify(base.map.count==9 && base.map.values.allSatisfy{$0.valid},"默认按键")
    verify(!SnapBinding(.s,[]).valid && !SnapBinding(.c,[.command]).valid && !SnapBinding(.a,[.shift]).valid,"打字与标准编辑键保护")
    verify(SnapBinding(.f1,[]).valid && SnapBinding(.f3,[.shift]).valid,"功能键")
    verify(!SnapBinding(.three,[.shift,.command]).valid,"系统截图键保护")
    var profile=base
    let flags:NSEvent.ModifierFlags=[.control,.command,.shift,.option]
    for (index,command) in SnapCommand.allCases.enumerated(){
      profile[command]=SnapBinding(SnapBinding.functions[index+8],flags)
    }
    shortcuts=ShortcutRegistry(profile,store:temporary)
    var seen=[SnapCommand]()
    testDispatch={seen.append($0)}
    bindShortcuts()
    for cmd in SnapCommand.allCases {
      verify(shortcuts.registered(cmd),"独立系统注册 "+cmd.label)
      guard let row=commands[cmd],let combo=shortcuts.profile[cmd] else{fail("丢失菜单")}
      verify(row.keyEquivalent==combo.menuKey && row.keyEquivalentModifierMask==combo.modifiers,"菜单对齐 "+cmd.label)
      shortcuts.press(cmd);shortcuts.press(cmd);shortcuts.release(cmd)
    }
    verify(seen==SnapCommand.allCases,"按住不连击与动作路由")
    verify(statusRoute(.leftMouseUp,[]) == .menu && statusRoute(.rightMouseUp,[]) == .menu &&
      statusRoute(.leftMouseUp,[.control]) == .menu && statusRoute(.otherMouseUp,[]) == .pin,"菜单栏鼠标动作")
    verify(commands[.picker]?.menu?.title=="更多操作" && commands[.describe]?.menu?.title=="更多操作" && commands[.showBoard]?.menu?.title=="更多操作","精简菜单")
    var legacy=base
    legacy.clickMenu=false;legacy.menuDefaultApplied=nil;legacy.save(temporary)
    verify(ShortcutProfile.load(temporary,legacy:"S").clickMenu,"升级默认进入菜单")
    shortcuts.setClickMenu(false)
    verify(statusRoute(.leftMouseUp,[]) == .capture && !ShortcutProfile.load(temporary,legacy:"S").clickMenu,"允许主动恢复单击截图")
    shortcuts.setClickMenu(true)
    verify(statusRoute(.leftMouseUp,[]) == .menu && statusRoute(.leftMouseUp,[.option]) == .capture,"单击偏好")
    verify(commands[.togglePins]?.isEnabled==false && commands.count==9 && !shortcuts.profile.map.keys.contains("copyGroup"),"已移除批量收集快捷键")
    busy=true;delaying=true;dispatchShortcut(.delay)
    verify(!busy && !delaying && feedback?.ignoresMouseEvents==true,"取消延时与提示穿透")
    dismissFeedback()
    let old=shortcuts.profile[.area]
    verify(shortcuts.set(.area,shortcuts.profile[.window]) != nil && shortcuts.profile[.area]==old,"拒绝应用内冲突")
    let reserved=SnapBinding(.f19,flags)
    var holder:HotKey?=HotKey(carbonKeyCode:reserved.code,carbonModifiers:reserved.flags,exclusive:true)
    verify(holder != nil && shortcuts.set(.area,reserved) != nil && shortcuts.profile[.area]==old && shortcuts.registered(.area),"注册冲突保留原键")
    let swapKey=SnapBinding(.f20,flags)
    let pair=CaptureAndPin(area:swapKey,pin:reserved)
    let snapshot=shortcuts.profile
    verify(shortcuts.changePair(pair,remember:true) != nil && shortcuts.profile==snapshot &&
           shortcuts.registered(.pinClip) && shortcuts.registered(.area),"任一键被占用则整体回退")
    let peer=Process()
    peer.executableURL=Bundle.main.executableURL
    peer.arguments=["--self-test","--keys","--companion"]
    do {try peer.run()}catch{fail("不能启动隔离的按键占用验证进程")}
    peer.waitUntilExit()
    verify(peer.terminationStatus==0,"另一个进程占用第二个快捷键")
    holder=nil
    shortcuts.reserved={Set([reserved])}
    verify(shortcuts.changePair(pair,remember:true) != nil && shortcuts.profile==snapshot &&
      shortcuts.set(.picker,reserved) != nil,"保留系统按键，不覆盖单项或预设")
    shortcuts.reserved=SnapBinding.systemBindings
    let swapped=CaptureAndPin(area:snapshot.pair.pin,pin:snapshot.pair.area)
    verify(shortcuts.changePair(swapped,remember:true)==nil && shortcuts.profile.pair==swapped &&
      shortcuts.changePair(snapshot.pair,remember:false)==nil && shortcuts.profile==snapshot,"已在使用的两个键支持互换再恢复")
    verify(shortcuts.changePair(pair,remember:true)==nil && shortcuts.profile.previousPair==snapshot.pair &&
           ShortcutProfile.load(temporary,legacy:"S")==shortcuts.profile,"两项同时切换，之前的组合持久保存")
    shortcuts.stop();shortcuts.start()
    verify(!shortcuts.restoredOnLaunch && shortcuts.registered(.area) && shortcuts.registered(.pinClip) &&
      shortcuts.profile.pair==pair && shortcuts.profile.previousPair==snapshot.pair,"重启后保留已启用的两键")
    verify(shortcuts.changePair(snapshot.pair,remember:false)==nil && shortcuts.profile==snapshot,"恢复原先两项")
    verify(CaptureAndPin.single.area?.display=="F1" && CaptureAndPin.single.pin?.display=="F3","单键预设")
    verify(shortcuts.set(.area,reserved)==nil && shortcuts.registered(.area),"释放后可以重新注册")
    verify(shortcuts.set(.area,nil)==nil && !shortcuts.registered(.area) && commands[.area]?.keyEquivalent=="","关闭单项")
    verify(captureHint.contains("右击") && !captureHint.contains("⌘N"),"关闭后的直接菜单指引")
    verify(ShortcutProfile.load(temporary,legacy:"S")==shortcuts.profile,"独立偏好回读")
    openShortcuts()
    guard let panel=shortcutPanel else{fail("面板没有创建")}
    verify(window==nil && view==nil && tray==nil,"快捷键无需创建参考板或浮条")
    let content=panel.window.contentView!
    verify(content.hitTest(content.convert(.init(x:panel.single.frame.midX,y:panel.single.frame.midY),to:content.superview))===panel.single &&
           panel.single.caption.contains("F1") && panel.single.caption.contains("F3"),"一键切换入口")
    let unmodified=shortcuts.profile
    shortcuts.reserved={Set([SnapBinding(.f3,[]),SnapCommand.area.standard])}
    panel.single.performClick(nil)
    verify(panel.explanation.stringValue.contains("F3 不可用") && !panel.window.recording &&
           shortcuts.profile==unmodified && panel.tip.stringValue.contains("已保留"),"一键切换失败就地提示")
    panel.clears[.area]?.performClick(nil)
    verify(panel.edited==nil && !panel.window.recording && shortcuts.profile==unmodified &&
           panel.badges[.area]?.stringValue=="未恢复","行末恢复失败不会开始录入")
    shortcuts.reserved=SnapBinding.systemBindings
    var blocked=ShortcutProfile(legacy:"off")
    blocked[.area]=swapKey;blocked[.pinClip]=reserved
    blocked.previousPair=CaptureAndPin(area:SnapBinding(.f5,flags),pin:SnapBinding(.f6,flags))
    let retry=ShortcutRegistry(blocked,store:nil)
    retry.reserved={Set([reserved,SnapBinding(.f6,flags)])}
    retry.start()
    let retryPanel=ShortcutPanel(retry)
    retryPanel.clears[.pinClip]?.performClick(nil)
    verify(retry.conflicts==[.area,.pinClip] && retryPanel.edited==nil && !retryPanel.window.recording &&
           retry.profile==blocked && retryPanel.tip.stringValue.contains("已保留"),"预设和原组合都被占用，重试失败后退出录入")
    retry.reserved=SnapBinding.systemBindings
    retryPanel.clears[.pinClip]?.performClick(nil)
    verify(retry.conflicts.isEmpty && retry.registered(.area) && retry.registered(.pinClip) &&
           retry.profile==blocked && !retryPanel.window.recording,"解除占用后可以一键重新启用两项")
    retry.stop()
    print("PASS paired failure next to the switch, safe retry and restore without entering key recording")
    for command in SnapCommand.allCases {
      guard let button=panel.bindings[command],let clear=panel.clears[command] else {fail("缺少按键")}
      for b in [button,clear] {
        let point=NSPoint(x:b.frame.midX,y:b.frame.midY)
        verify(content.bounds.contains(b.frame) && content.hitTest(content.convert(point,to:content.superview))===b,"录入按键命中 "+command.label)
      }
    }
    func event(_ key:Key,_ mods:NSEvent.ModifierFlags=[],_ content:String="")->NSEvent {
      NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,timestamp:0,windowNumber:panel.window.windowNumber,context:nil,characters:content,charactersIgnoringModifiers:content,isARepeat:false,keyCode:UInt16(key.carbonKeyCode))!
    }
    panel.bindings[.area]?.performClick(nil)
    panel.window.sendEvent(event(.a,[],"a"))
    verify(panel.edited == .area && shortcuts.profile[.area]==nil,"误输入保护")
    panel.window.sendEvent(event(.escape))
    verify(panel.edited==nil && shortcuts.profile[.area]==nil,"取消改键")
    panel.edit(.area);panel.window.sendEvent(event(.f19,flags))
    verify(panel.edited==nil && shortcuts.profile[.area]==reserved,"录入组合键")
    panel.edit(.area);panel.window.sendEvent(event(.delete))
    verify(panel.edited==nil && shortcuts.profile[.area]==nil,"删除关闭")
    panel.edit(.window);panel.window.close()
    verify(panel.edited==nil && !panel.window.recording,"关闭停止录入")
    testDispatch=nil;shortcuts.stop()
    temporary.removePersistentDomain(forName:domain)
    print("PASS migration, 9 individual hot-key registrations, route, menu, duplicate and busy-key protection, persistence, record, disable, Esc, panel geometry and delayed cancellation")
    startPractice()
    guard let original=quickEditor,let sampleWindow=overlay else {fail("练习不可用")}
    let r=original.sampleTarget,shot=original.shot
    let q=QuickView(shot,tutorial:false,hints:true)
    sampleWindow.contentView=q;sampleWindow.makeFirstResponder(q)
    q.candidates=[r];q.autoTarget=true
    let origin=NSPoint(x:r.midX,y:r.midY)
    q.begin(at:origin);q.end(at:origin)
    verify(q.selection==r && q.briefToggle.caption=="批注","单击选取与批注名称")
    var responses=[QuickAction]()
    q.done={responses.append($0)}
    dispatchShortcut(.showBoard)
    verify(responses.last == .annotate,"截图时打开批注")
    dispatchShortcut(.pinClip)
    verify(responses.last == .pin,"贴图热键直接作用于已选区域")
    q.recognition=UUID();q.cancelOne()
    verify(q.recognition==nil,"Esc 先取消文字识别")
    q.toggleTools()
    verify(q.strip.isHidden && q.sizeButton.isHidden,"空格收起")
    q.toggleTools();verify(!q.strip.isHidden && !q.sizeButton.isHidden,"空格恢复")
    let before=shot.pixelRect(q.selection)
    q.nudge(124,flags:[])
    verify(shot.pixelRect(q.selection).minX==before.minX+1,"移动恰好一像素")
    q.nudge(125,flags:[.command])
    verify(shot.pixelRect(q.selection).height==before.height+1,"扩大一像素")
    q.nudge(125,flags:[.shift])
    verify(shot.pixelRect(q.selection).height==before.height,"收缩一像素")
    q.selection = .zero;q.previousRegion=r;q.pickPrevious()
    verify(q.selection==r && q.marks.isEmpty && q.tool == .rect,"上次范围默认矩形")
    var result=[QuickAction]()
    q.done={result.append($0)}
    q.begin(at:origin,clicks:2);verify(result.last == .copy,"双击复制")
    _=q.equivalent(event(.t,[.command],"t"));verify(result.last == .pin,"快捷贴图")
    q.selection = .zero
    q.begin(at:r.origin);q.end(at:origin)
    verify(q.selection==r.origin.rect(to:origin),"手工拖动高于窗口检测")
    q.selection = .zero;q.tool = .select;q.autoTarget=true
    q.begin(at:origin);q.end(at:origin)
    verify(q.selection==r && q.tool == .rect && q.tools[.rect]?.selected==true,"单击窗口后默认矩形")
    q.selection = .zero;q.tool = .select
    _=q.equivalent(event(.a,[.command],"a"))
    verify(q.selection==q.bounds && q.tool == .rect,"全选后默认矩形")
    q.selection = .zero;q.tool = .eyedropper;q.begin(at:origin)
    verify(result.last == .copyColor && q.sampleColor != nil,"单独屏幕取色")
    let pb=NSPasteboard.withUniqueName()
    testBoard=pb
    guard let im=shot.output(r,[]),let png=png(im) else{fail("私有剪贴板样图失败")}
    releaseOverlay(restore:false)
    pb.clearContents();pb.setString("私密测试",forType:.string)
    pb.setString("",forType:.init("org.nspasteboard.ConcealedType"))
    pinClipboard()
    verify(pins.isEmpty && pb.string(forType:.string)=="私密测试","敏感标记不贴出")
    dismissFeedback()
    pb.clearContents();pb.setString("按钮只改底色，保留原文案。",forType:.string)
    let plainVersion=pb.changeCount
    pinClipboard()
    guard let textPin=pins.first?.contentView as? PinSurface else{fail("文字未贴出")}
    verify(textPin.originalText=="按钮只改底色，保留原文案。" && pb.changeCount==plainVersion,"纯文字贴图")
    pb.clearContents();pb.setString("#0879F5",forType:.string)
    pinClipboard()
    guard pins.count==2,let swatch=pins.last?.contentView as? PinSurface else{fail("色值未贴出")}
    verify(ScreenStill(pixels:swatch.source,size:swatch.image.size).color(at:.init(x:30,y:30),marks:[])?.hexRGB=="#0879F5","色卡像素")
    verify(PinCard.color("#f0a")?.hexRGB=="#FF00AA" && PinCard.draw(String(repeating:"字",count:2001),dark:false)==nil,"短色值与超长文字")
    textPin.apply(.copyText)
    verify(pb.string(forType:.string)==textPin.originalText,"从贴图取回文字")
    closePins();dismissFeedback()
    print("PASS explicit text and color pinning, embedded hex swatch accuracy, protected clipboard marker")
    verify(copyPNG(png,to:pb),"测试图片")
    let initial=pb.changeCount
    pinClipboard();verify(pins.count==1 && pins[0].isVisible && window==nil,"贴图不启动编辑器")
    pinClipboard();verify(pins.count==1 && !pins[0].isVisible,"同一剪贴板不堆叠")
    togglePins();verify(pins[0].isVisible && !hiddenPins,"显示贴图")
    togglePins();verify(!pins[0].isVisible && hiddenPins,"隐藏贴图")
    togglePins()
    let pin=pins[0]
    guard let surface=pin.contentView as? PinSurface else{fail("贴图内容丢失")}
    surface.apply(.mini);verify(pin.frame.width<=126,"缩略图")
    surface.apply(.mini)
    surface.apply(.cw)
    verify(surface.source.width==im.height && surface.source.height==im.width,"顺时针保持原始像素")
    surface.apply(.ccw)
    surface.apply(.horizontal);surface.apply(.horizontal)
    surface.apply(.vertical);surface.apply(.vertical)
    let restored=ScreenStill(pixels:surface.source,size:r.size)
    for point in [NSPoint(x:120,y:29),NSPoint(x:256,y:117),NSPoint(x:62,y:231)] {
      verify(restored.color(at:point,marks:[])?.hexRGB==shot.color(at:point.plus(r.minX,r.minY),marks:[])?.hexRGB,"旋转、翻转后像素一致")
    }
    surface.apply(.passThrough)
    verify(pin.ignoresMouseEvents && hasPassThrough && statusMenu.items.contains(where:{$0.representedObject as? String=="unlockPins" && !$0.isHidden}),"穿透可恢复")
    togglePins();togglePins();verify(!pin.ignoresMouseEvents && pin.isVisible,"重新显示贴图时恢复交互")
    surface.zoom(0.623)
    surface.keyDown(with:event(.g,[],"g"))
    guard let pinnedNotes=quickEditor?.comments else{fail("贴图 G 没有打开批注")}
    verify(pinnedNotes.editor?.editingSticker==true && !pin.isVisible,"贴图直接 G 在原批注")
    releaseOverlay(restore:false)
    verify(pin.isVisible && surface.source===restored.pixels,"取消批注保留贴图")
    surface.apply(.edit)
    guard let noteEditor=quickEditor,noteEditor.editingSticker else{fail("未进入贴图编辑")}
    let card=noteEditor.selection
    verify(noteEditor.dimensions=="\(im.width) × \(im.height) px","贴图仍按原始像素导出")
    // Compare the exact same source pixel even on a scaled display.
    let focus=card.origin.plus((42*restored.sx+0.5)/noteEditor.shot.sx,(39*restored.sy+0.5)/noteEditor.shot.sy)
    verify(noteEditor.shot.color(at:focus,marks:[])?.hexRGB==restored.color(at:.init(x:42,y:39),marks:[])?.hexRGB,"贴图偏移取色")
    noteEditor.choose(.cover)
    noteEditor.begin(at:focus.plus(-14,-14));noteEditor.end(at:focus.plus(14,14))
    releaseOverlay(restore:false)
    verify(pin.isVisible && surface.source===restored.pixels,"取消再标注保留原贴图")
    surface.apply(.edit)
    guard let revised=quickEditor else{fail("贴图再标注失败")}
    revised.choose(.cover)
    let spot=revised.selection.origin.plus((42*restored.sx+0.5)/revised.shot.sx,(39*restored.sy+0.5)/revised.shot.sy)
    revised.begin(at:spot.plus(-14,-14));revised.end(at:spot.plus(14,14))
    verify(revised.confirmAction == .commitPin && revised.primary.caption=="完成","贴图提交动作")
    revised.choose(.select)
    var abandoned=false
    revised.done={_ in abandoned=true}
    if let right=NSEvent.mouseEvent(with:.rightMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:overlay!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1) {
      revised.rightMouseDown(with:right)
      verify(!abandoned && revised.marks.count==1,"右击不丢失贴图修改")
    }
    rememberRegion(revised);releaseOverlay(restore:false)
    let after=ScreenStill(pixels:surface.source,size:r.size)
    verify(pin.isVisible && pins.count==1 && after.color(at:.init(x:42,y:39),marks:[])?.hexRGB=="#14171C","原位更新贴图并压平遮挡")
    verify(pb.changeCount==initial && pb.data(forType:.png)==png,"编辑贴图不改写剪贴板")
    surface.apply(.copy)
    guard let copied=pb.data(forType:.png),let received=validatedImage(copied) else{fail("贴图复制失败")}
    verify(received.width==im.width && ScreenStill(pixels:received,size:r.size).color(at:.init(x:42,y:39),marks:[])?.hexRGB=="#14171C","复制已遮挡的贴图")
    closePins();verify(pins.isEmpty,"关闭贴图")
    print("PASS pin transform fidelity, miniature, click-through, native re-annotation, cancellation and flattened redaction")
    pb.releaseGlobally();testBoard=nil
    pulse("已收集 2 张",duration:0.15)
    verify(feedback?.ignoresMouseEvents==true && tray==nil,"提示不拦截输入")
    DispatchQueue.main.asyncAfter(deadline:.now()+0.45){
      guard self.feedback==nil,self.tray==nil,self.overlay==nil,self.window==nil,self.view==nil else{self.fail("提示未收起")}
      print("PASS window recognition, drag priority, direct notes, Space, physical-pixel nudges, last area, double-click, color, temporary paste pins, clipboard isolation, quiet idle")
      exit(0)
    }
  }
}
