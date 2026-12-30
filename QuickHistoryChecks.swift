import AppKit
extension Delegate {
  func runHistoryChecks(){
    guard testing else{return}
    Task { @MainActor in
      do {try await checkHistory();exit(0)}catch{fail("剪贴板验证失败 \(error)")}
    }
  }
  @MainActor private func checkHistory() async throws {
    setTheme();menus()
    let board=NSPasteboard.withUniqueName()
    testBoard=board
    defer{clips.configure(nil);board.releaseGlobally();testBoard=nil}
    func check(_ ok:Bool,_ msg:String){if !ok{fail(msg)}}
    func put(_ s:String){board.clearContents();board.setString(s,forType:.string)}
    func photo(_ w:NSWindow?,_ label:String) async throws {
      try await Task.sleep(nanoseconds:610_000_000)
      guard #available(macOS 14.4,*),CommandLine.arguments.contains("--photo"),let w else{return}
      let data=try await editorSnapshot(w)
      try data.write(to:URL(fileURLWithPath:label+".png"))
    }
    let route=statusMenu.items.first{$0.representedObject as? String=="history"}
    put("开启前")
    applyHistoryPreferences()
    check(!clips.enabled && route?.isHidden==false && historyPanel==nil && statusRoute(.rightMouseUp,[]) == .menu,"默认入口")
    openHistory();try await photo(historyPanel,"enable")
    historyAction("enable")
    clips.readChanges()
    check(clips.enabled && clips.items.isEmpty,"不读取已有内容")
    for i in 1...55 {put("第 \(i) 条");clips.readChanges()}
    check(clips.items.count==50 && clips.items.last?.title=="第 6 条","最多 50 条")
    put("第 20 条");clips.readChanges()
    check(clips.items.first?.title=="第 20 条" && clips.items.last?.title=="第 6 条","去重前移")
    for tag in ["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","com.agilebits.onepassword"] {
      put("忽略的测试内容");board.setString("1",forType:.init(tag));clips.readChanges()
      check(clips.items.first?.title=="第 20 条","未过滤保护标记")
    }
    put("文件");board.setString("file:///tmp/test",forType:.fileURL);clips.readChanges()
    check(clips.items.first?.title=="第 20 条","未过滤文件")
    let old=clips.items[4]
    check(clips.restore(old) && board.string(forType:.string)==old.title,"文字恢复")
    clips.readChanges();check(clips.items.first?.id==old.id,"重复写入")
    clips.remove(old.id);check(clips.items.count==49 && !clips.restore(old),"删除无效")
    clips.clear();clips.readChanges();check(clips.items.isEmpty && board.string(forType:.string)==old.title,"清空应保留系统剪贴板")
    let tiny=ClipStore(budget:10)
    tiny.configure(board,watch:false)
    put("123456");tiny.readChanges();put("abcdef");tiny.readChanges()
    check(tiny.items.count==1 && tiny.items.first?.title=="abcdef","内存上限")
    tiny.configure(nil)
    print("PASS 私有剪贴板、开启边界、50 条淘汰、重复前移、敏感标记过滤、清空与内存限制")
    for t in ["湖畔小屋 · 预订页","#0879F5","按钮位置和文案不变，改成蓝色。"]{put(t);clips.readChanges()}
    let file=try Data(contentsOf:root.appendingPathComponent("Notes/example.png"))
    check(copyPNG(file,to:board),"私有测试图片")
    clips.readChanges()
    guard let image=clips.items.first,image.image else{fail("图片缺失")}
    put("参考图只看颜色和圆角");clips.readChanges()
    check(clips.items.first?.subtitle=="10 字" && ClipItem(example:"参考图只看颜色和圆角").subtitle=="10 字","文字卡片底部只显示字数")
    check(image.subtitle=="1280 × 850 px","图片卡片底部保留尺寸")
    check(clips.restore(image) && board.data(forType:.png)==file,"图片恢复不一致")
    put("保持原来的尺寸，文字居中。");clips.readChanges()
    let external=NotchGeometry(frame:NSRect(x:-1920,y:12,width:1920,height:1080),inset:0,left:nil,right:nil)
    let camera=NotchGeometry(frame:NSRect(x:0,y:0,width:1512,height:982),inset:38,left:662,right:662)
    check(external.trigger.contains(.init(x:-960,y:1092)) && !external.trigger.contains(.init(x:-960,y:1082)),"无刘海顶边")
    check(camera.cutout==NSRect(x:662,y:944,width:188,height:38) && camera.trigger.contains(.init(x:756,y:941)),"刘海尺寸与下缘")
    preferences.historyEntry="menu";applyHistoryPreferences()
    check(historyPanel==nil && route?.isHidden==false,"仅菜单栏入口")
    preferences.historyEntry="both";applyHistoryPreferences()
    guard let panel=historyPanel,panel.docked else{fail("灵动岛缺失")}
    check(!panel.isVisible && panel.nav==nil && route?.isHidden==false && clips.items.count==6,"隐藏状态应完全退出屏幕")
    let top=NSPoint(x:panel.anchor.x,y:panel.anchor.y)
    let away=NSPoint(x:top.x,y:top.y-398)
    panel.track(top,now:0);panel.track(away,now:0.09);panel.track(top,now:0.3,blocked:true)
    panel.track(top,now:0.6)
    check(!panel.isVisible,"快速经过、菜单操作不能展开")
    panel.track(away,now:0.65);panel.track(top,now:1);panel.track(top,now:1.2)
    check(panel.isVisible && panel.automatic && !panel.isKeyWindow,"悬停自动打开且不抢键盘")
    try await Task.sleep(nanoseconds:380_000_000)
    check(panel.frame.maxY==panel.anchor.y && panel.frame.size==panel.maximum,"面板应贴住顶边")
    panel.track(away,now:1.6);panel.track(top,now:1.75);panel.track(away,now:2.0)
    check(panel.full,"离开容错")
    panel.track(away,now:2.4)
    try await Task.sleep(nanoseconds:320_000_000)
    check(!panel.isVisible && panel.nav==nil,"离开自动收起")
    panel.track(top,now:3);panel.track(top,now:3.25)
    check(panel.full && panel.isVisible,"悬停重新打开")
    print("PASS 刘海及无刘海几何、快速经过、禁用、悬停、无焦点、自动收起与顶边对齐")
    try await photo(historyPanel,"history")
    guard let navigation=panel.nav,let rail=navigation.rail else{fail("横向列表不存在")}

    check(panel.full && panel.frame.width>panel.frame.height && rail.documentView!.frame.width>rail.bounds.width,"横向排布")
    func wheel(_ x:Int32,_ y:Int32) {
      guard let event=CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:2,wheel1:y,wheel2:x,wheel3:0),let local=NSEvent(cgEvent:event) else{fail("模拟滚轮")}
      rail.scrollWheel(with:local)
    }
    wheel(-3,0)
    check(rail.contentView.bounds.minX>0,"横向滚轮")
    wheel(3,0)
    check(rail.contentView.bounds.minX==0,"反向滚轮")
    wheel(0,-3)
    check(rail.contentView.bounds.minX>0,"普通鼠标滚轮")
    rail.scrollTo(0)
    if let track=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,wheel1:0,wheel2:-110,wheel3:0),let event=NSEvent(cgEvent:track){
      rail.scrollWheel(with:event)
      try await Task.sleep(nanoseconds:120_000_000)
      check(rail.contentView.bounds.minX>0,"高精度横向滑动")
    }
    print("PASS 水平双向滚动、普通滚轮")
    for _ in 0..<6 {navigation.move(1)}
    try await photo(panel,"scrolled")
    check(rail.contentView.bounds.minX>0 && navigation.selected==clips.items.last?.id,"左右键滚动")
    navigation.choose(2)
    try await photo(panel,"images")
    check(rail.contentView.bounds.minX==0 && navigation.rows.count==1 && navigation.rows[0].image,"图片筛选")
    navigation.choose(1)
    check(navigation.rows.count==5,"文字筛选")
    navigation.move(1);navigation.accept()
    check(board.string(forType:.string)==clips.items.first?.title,"选择卡片后未复制")
    try await Task.sleep(nanoseconds:360_000_000)
    check(!panel.isVisible && panel.frame.size==panel.compact && panel.nav==nil && !panel.full,"收回原岛")
    print("PASS 同窗伸缩、横向布局、按键定位、分类与收回")
    let before=board.changeCount,ids=clips.items.map{$0.id}
    func pinFixture(_ id:UUID,byKeyboard:Bool=false) async throws ->PinSurface {
      openHistory()
      guard let host=historyPanel,let nav=host.nav,let entry=nav.rows.first(where:{$0.id==id}) else{fail("历史记录不存在")}
      let count=pins.count
      if byKeyboard {
        nav.selected=id
        guard let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:host.windowNumber,context:nil,characters:"f",charactersIgnoringModifiers:"f",isARepeat:false,keyCode:3) else{fail("无法创建 F")}
        host.sendEvent(key)
      }else{nav.pin(entry)}
      try await Task.sleep(nanoseconds:320_000_000)
      guard !host.full,!host.isVisible,pins.count==count+1,let w=pins.last,w.isVisible,let surface=w.contentView as? PinSurface else{fail("历史贴图或收起失败")}
      return surface
    }
    let pic=try await pinFixture(image.id)
    check(pic.source.width==1280 && pic.source.height==850 && pic.originalText==nil,"应贴出完整图片而非缩略图")
    guard let text=clips.items.first(where:{$0.title.contains("按钮位置")}),let color=clips.items.first(where:{$0.title=="#0879F5"}) else{fail("缺少测试贴图")}
    let note=try await pinFixture(text.id,byKeyboard:true)
    check(note.originalText==text.title,"文字贴图原文")
    let swatch=try await pinFixture(color.id)
    check(swatch.originalText=="#0879F5" && swatch.source.width==364,"色值贴图")
    check(board.changeCount==before && ids==clips.items.map{$0.id} && activeClipboardPin==nil,"历史贴图不应改写剪贴板、排序或切换目标")
    closePins()
    print("PASS 历史卡片图片原尺寸、文字、色值、F 贴图、自动收起和剪贴板不变")
    preferences.historyEntry="island";applyHistoryPreferences()
    check(route?.isHidden==false && historyPanel != nil && StudioPreferences.decode(preferences.data)?.historyEntry=="both","旧偏好菜单入口")
    if let route {action(route)}
    check(historyPanel?.full==true && historyPanel?.automatic==false,"菜单打开无需悬停")
    historyPanel?.track(away,now:4.0);historyPanel?.track(away,now:5)
    check(historyPanel?.full==true,"菜单唤出不会因指针在外部立即收回")
    print("PASS 右键菜单保留、旧偏好迁移、菜单单独打开")
    busy=true;check(historyPanel==nil,"截图时隐藏");busy=false
    preferences.keepHistory=false;applyHistoryPreferences()
    check(route?.isHidden==false && historyPanel==nil && clips.items.isEmpty && !clips.enabled,"停用未清理")
    print("PASS 图片恢复、入口切换、灵动岛悬停与退出、截图隐藏、禁用清理")
    showTour()
    tourWindow?.ignoresMouseEvents=true
    for index in 0..<5 {
      check(tourState.index==index && tourWindow?.isVisible==true,"图解页码 预期 "+String(index)+" 实际 "+String(tourState.index)+" 窗口 "+String(tourWindow?.isVisible==true))
      try await photo(tourWindow,"tour-\(index)")
      tourState.advance(1)
    }
    check(tourState.index==4,"图解越界")
    tourWindow?.close()
    print("PASS 五张首次使用图解与页码")
  }
}
