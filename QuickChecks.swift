import AppKit

// All events are delivered only to this app's test panel, never to the system.
extension Delegate {
  func verifyQuick(_ sample:QuickView) {
    guard testing,let panel=overlay else {fail("未启动隔离测试")}
    func check(_ result:Bool,_ description:String) {
      if !result {fail("Quick test: "+description)}
    }
    let r=sample.sampleTarget,s=sample.shot
    let start=NSPoint(x:r.minX,y:r.minY),end=NSPoint(x:r.maxX,y:r.maxY)
    func drag(_ view:QuickView,_ a:NSPoint,_ b:NSPoint) {
      view.begin(at:a);view.move(to:a.plus((b.x-a.x)*0.4,(b.y-a.y)*0.4));view.end(at:b)
    }
    drag(sample,.init(x:40,y:80),.init(x:110,y:200))
    check(sample.selection.isEmpty,"wrong practice crop")
    drag(sample,end,start)
    check(sample.selection==r && sample.tool == .rect,"reverse selection starts with rectangle")
    drag(sample,start.plus(115,137),end.plus(-170,-50))
    check(sample.marks.count==1 && sample.marks[0].kind == .rect,"tutorial rectangle")
    check(sample.assist.caption=="开始截图","tutorial outcome")
    let e=QuickView(s,tutorial:false,hints:true)
    panel.contentView=e;panel.makeFirstResponder(e)
    drag(e,start,end)
    check(e.selection==r && e.tool == .rect && e.marks.isEmpty,"fresh crop selects rectangle without drawing")
    check(e.tools[.rect]?.selected==true && e.tools[.select]?.selected==false &&
      e.tools.values.filter{$0.selected}.count==1,"only the rectangle button is selected")
    drag(e,start.plus(25,24),start.plus(125,70))
    drag(e,start.plus(154,32),start.plus(248,85))
    check(e.selection==r && e.marks.map{$0.kind}==[.rect,.rect] && e.tool == .rect,"drag twice draws two boxes without moving crop")
    e.history(false);e.history(false)
    check(e.selection==r && e.marks.isEmpty && e.tool == .rect,"undo both boxes keeps crop")
    e.choose(.arrow)
    drag(e,end,end.plus(-19,-11))
    check(e.selection.width==r.width-19 && e.tool == .arrow && e.marks.isEmpty,"resize keeps a manually chosen tool")
    e.history(false)
    e.begin(at:.init(x:8,y:8));e.end(at:.init(x:9,y:9))
    check(e.selection==r && e.tool == .arrow,"invalid outside drag preserves choice")
    e.choose(.select)
    drag(e,start.plus(40,50),start.plus(55,59))
    check(e.selection==r.offsetBy(dx:15,dy:9) && e.marks.isEmpty,"move tool still moves crop")
    e.history(false)
    print("PASS rectangle selected on crop, consecutive drags draw in place, undo, resize, move and invalid repick")
    for b in e.strip.subviews.compactMap({$0 as? SnapButton}) where !b.isHidden {
      let c=NSPoint(x:b.bounds.midX,y:b.bounds.midY)
      let pos=e.convert(c,from:b)
      check(e.bounds.contains(pos) && e.hitTest(e.convert(pos,to:e.superview))===b,"button hit area "+(b.toolTip ?? b.title))
    }
    for p in [NSRect(x:0,y:0,width:45,height:22),NSRect(x:s.size.width-46,y:s.size.height-48,width:46,height:48),s.bounds] {
      e.selection=p;e.refresh();check(e.bounds.contains(e.strip.frame),"edge toolbar")
    }
    e.selection=NSRect(x:40,y:250,width:400,height:220);e.refresh()
    e.toggleColor();check(!e.swatches.isHidden && panel.firstResponder===e,"palette focus")
    e.toggleColor();check(panel.firstResponder===e,"palette close focus")
    e.selection=r;e.refresh()
    e.tools[.cover]?.performClick(nil)
    let blackPoint=start.plus(68,83)
    drag(e,start.plus(40,68),start.plus(108,106))
    check(e.marks.first?.kind == .cover,"solid cover")
    let dark=s.color(at:blackPoint,marks:e.marks)?.hexRGB
    check(dark=="#14171C","cover output "+(dark ?? "-"))
    e.choose(.select)
    drag(e,start.plus(200,205),start.plus(224,213))
    check(e.selection==r.offsetBy(dx:24,dy:8),"moving boundary")
    check(s.color(at:blackPoint,marks:e.marks)?.hexRGB==dark,"cover moved off source")
    guard let masked=s.output(e.selection,e.marks) else{fail("遮挡测试导出失败")}
    let saved=ScreenStill(pixels:masked,size:e.selection.size)
    check(saved.color(at:blackPoint.plus(-e.selection.minX,-e.selection.minY),marks:[])?.hexRGB==dark,"crop contains concealed pixels")
    e.history(false);check(e.selection==r,"move undo")
    e.history(false);check(e.marks.isEmpty,"cover undo")
    e.history(true);check(e.marks.count==1,"cover redo")
    e.choose(.rect);drag(e,start.plus(244,81),start.plus(327,196))
    e.choose(.arrow);drag(e,start.plus(176,113),start.plus(225,189))
    e.choose(.pen);drag(e,start.plus(187,150),start.plus(215,177))
    e.choose(.number);e.begin(at:start.plus(155,155))
    check(e.marks.count==5 && e.marks.last?.value=="1","native shapes and numbering")
    e.choose(.text);e.begin(at:start.plus(45,166))
    e.caption.stringValue="修改颜色";e.finishText()
    check(e.marks.count==6 && e.marks.last?.value=="修改颜色","text commit")
    e.begin(at:start.plus(50,170),clicks:2)
    e.caption.stringValue="取消这次修改";e.finishText(true)
    check(e.marks.count==6 && e.marks.last?.value=="修改颜色","text cancel")
    e.choose(.select);drag(e,end,end.plus(-22,-14))
    check(e.selection.width==r.width-22 && e.selection.height==r.height-14,"resize")
    check(e.shot.color(at:blackPoint,marks:e.marks)?.hexRGB==dark,"resize broke cover")
    e.history(false)
    e.choose(.eyedropper)
    var attempts=[QuickAction]()
    e.done={action in attempts.append(action)}
    e.begin(at:blackPoint)
    check(attempts.last == .copyColor && e.tool == .select,"pixel read")
    e.choose(.select);e.cancelOne();check(attempts.last == .cancel,"cancel")
    let plain=QuickView(s,tutorial:false,hints:true)
    panel.contentView=plain;panel.makeFirstResponder(plain)
    drag(plain,start,end)
    guard let right=NSEvent.mouseEvent(with:.rightMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1) else{fail("没有重选事件")}
    plain.rightMouseDown(with:right)
    check(plain.selection.isEmpty,"right click reselect")
    plain.history(false);check(plain.selection==r && plain.tool == .rect,"undo reselect")
    plain.rightMouseDown(with:right)
    drag(plain,end,start)
    check(plain.selection==r && plain.tool == .rect,"fresh reverse repick")
    drag(plain,start.plus(36,37),start.plus(100,91))
    plain.rightMouseDown(with:right)
    check(plain.selection==r && plain.marks.count==1 && plain.tool == .select,"right click preserves a drawn rectangle")
    plain.history(false)
    plain.choose(.rect);plain.tools[.rect]?.performClick(nil)
    check(plain.tool == .ellipse,"cycle to ellipse")
    plain.begin(at:start.plus(20,37));plain.end(at:start.plus(122,120),locked:true)
    check(plain.marks.last?.extent.width==83 && plain.marks.last?.extent.height==83,"shift circle")
    plain.choose(.line);plain.changeStroke(1)
    drag(plain,start.plus(50,60),start.plus(150,180))
    check(plain.marks.last?.kind == .line && plain.marks.last?.line==4 && plain.marks.last!.hits(start.plus(100,120)),"line and stroke")
    plain.choose(.select);plain.rightMouseDown(with:right)
    check(plain.marks.count==2 && plain.selection==r,"right click preserves marks")
    panel.contentView=e;panel.makeFirstResponder(e)
    let pb=NSPasteboard.withUniqueName();defer{pb.releaseGlobally()}
    guard let out=s.output(e.selection,e.marks),let bytes=png(out) else{fail("无法生成本机标注图")}
    check(out.width==Int(r.width*2) && out.height==Int(r.height*2),"crop pixels")
    check(copyPNG(bytes,to:pb) && pb.data(forType:.png)==bytes,"private clipboard")
    let pinView=PinSurface(image:out,size:r.size)
    let pin=snapPanel(r,view:pinView,floating:true)
    pinView.opacity(0.52);check(abs(pin.alphaValue-0.52)<0.01,"pin opacity")
    pinView.opacity(9);check(pin.alphaValue==1,"opacity upper bound")
    pinView.opacity(0);check(pin.alphaValue>=0.14,"opacity lower bound")
    pinView.zoom(0.72)
    check(abs(pin.frame.width-round(r.width*0.72))<=1,"zoom")
    pin.orderOut(nil)
    panel.contentView=sample
    print("PASS original-screen crop, reselect, resize, toolbar hit areas, annotation tools, cover pixel integrity, text, undo, alerts, zoom and private PNG")
  }
  private func checkCoverPixels(_ image:CGImage) {
    guard image.bitsPerPixel==32,image.bitsPerComponent==8,image.bytesPerRow>=image.width*4,
      let d=image.dataProvider?.data,CFDataGetLength(d)>=image.bytesPerRow*image.height,
      let start=CFDataGetBytePtr(d) else{fail("无法读取遮挡图像的像素")}
    for y in 0..<image.height {
      for x in 0..<image.width {
        let p=start+(y*image.bytesPerRow+x*4)
        if p[0] != 20 || p[1] != 23 || p[2] != 28 || p[3] != 255 {
          fail("实心遮挡像素异常 (\(x), \(y))")
        }
      }
    }
  }
}