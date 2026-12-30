import AppKit
import SwiftUI

final class PictureSteps:ObservableObject {
  static let seenKey="AshSnap.pictureTour.v1"
  static let tabs=["截图标注","识别文字","批注","对比","历史剪贴板"]
  static let headings=["框选后，在底部工具栏标注","框选文字，一键识别并复制","圈出修改位置，贴上参考图","先截修改前，改好再补第二张","点卡片复制，点图钉贴到屏幕"]
  @Published var index=0
  func advance(_ by:Int){index=min(4,max(0,index+by))}
}

private struct TourBackdrop:View {
  @Environment(\.colorScheme) private var scheme
  var body:some View {
    Canvas { context,size in
      let pitch:CGFloat = 14
      var dots=Path()
      for y in stride(from:size.height.truncatingRemainder(dividingBy:pitch)/2, to:size.height, by:pitch) {
        for x in stride(from:size.width.truncatingRemainder(dividingBy:pitch)/2, to:size.width, by:pitch) {
          dots.addEllipse(in:CGRect(x:x-0.9,y:y-0.9,width:1.8,height:1.8))
        }
      }
      context.fill(dots,with:.color(scheme == .dark ? .white.opacity(0.16) : .black.opacity(0.14)))
    }
    .background(Color.secondary.opacity(0.08))
    .clipShape(RoundedRectangle(cornerRadius:14))
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}

private struct TourCard:View {
  @ObservedObject var steps:PictureSteps
  let hotkey:String
  let finish:(Bool)->Void
  private func picture(_ file:String)->Image {
    let url=Bundle.main.resourceURL!.appendingPathComponent("Web/"+file)
    return Image(nsImage:NSImage(contentsOf:url) ?? NSImage())
  }
  private var toolStrip:some View {
    let rep=CaptureBar.preview(CaptureBar.standard,highlight:["arrow","ocr","annotate","compare",""][steps.index])
    let image=NSImage(size:rep?.size ?? .zero)
    if let rep {image.addRepresentation(rep)}
    return Image(nsImage:image).resizable().scaledToFit().frame(width:598,height:37).shadow(color:.black.opacity(0.18),radius:7,y:3)
  }
  private var annotation:some View {
    ZStack {
      picture("Notes/example.png").resizable().frame(width:360,height:239)
        .overlay(Rectangle().stroke(Color.blue,lineWidth:1.5))
      ForEach([CGFloat(-180),180],id:\.self){x in
        ForEach([CGFloat(-119),119],id:\.self){y in
          Circle().fill(.white).stroke(.blue,lineWidth:1.5).frame(width:7,height:7).offset(x:x,y:y)
        }
      }
      RoundedRectangle(cornerRadius:6).stroke(Color.red,lineWidth:2.5).frame(width:95,height:37).offset(x:119,y:90)
      Path{ p in
        p.move(to:.init(x:176,y:181));p.addLine(to:.init(x:242,y:207))
        p.addLine(to:.init(x:230,y:194));p.move(to:.init(x:242,y:207));p.addLine(to:.init(x:224,y:208))
      }.stroke(Color.red,style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
    }.frame(width:360,height:239)
  }
  private var recognize:some View {
    HStack(spacing:19) {
      picture("Notes/example.png").resizable().frame(width:280,height:186)
        .overlay(Rectangle().stroke(.blue,lineWidth:2).frame(width:94,height:58).offset(x:-87,y:57))
      Image(systemName:"arrow.right").font(.title2).foregroundStyle(.secondary)
      VStack(alignment:.leading,spacing:10) {
        Label("已复制",systemImage:"checkmark.circle.fill").foregroundStyle(.blue).font(.system(size:13,weight:.medium))
        Divider()
        Text("湖畔小屋").font(.headline)
        Text("意大利 · 特伦蒂诺")
        Text("¥ 1,280 / 晚")
      }.padding(18).frame(width:186).background(.background,in:RoundedRectangle(cornerRadius:12))
    }
  }
  private var history:some View {
    let preview=Bundle.main.resourceURL.flatMap{NSImage(contentsOf:$0.appendingPathComponent("Web/Notes/example.png"))}
    let entries=[ClipItem(example:"参考图只看颜色和圆角"),ClipItem(example:"图片",detail:"1280 × 850 px",preview:preview),ClipItem(example:"#0879F5",detail:"颜色")]
    return VStack(spacing:15){
      HStack(spacing:12){
        Label("右击菜单栏图标",systemImage:"menubar.rectangle")
        Text("或").foregroundStyle(.secondary)
        Label("悬停在刘海处",systemImage:"cursorarrow")
      }.font(.system(size:12,weight:.medium))
      Image(systemName:"arrow.down").foregroundStyle(.secondary)
      VStack(spacing:7){
        HStack {Label("历史剪贴板",systemImage:"doc.on.clipboard").font(.headline);Text("3 / 50").font(.caption).foregroundStyle(.secondary);Spacer();Label("左右滑动",systemImage:"arrow.left.and.right").font(.caption)}
        HStack(spacing:10){
          ForEach(entries){entry in ClipCard(item:entry,active:entry.image,copy:{},pin:{},remove:{})}
        }
      }.padding(16).padding(.horizontal,10).background(.black,in:NotchShape(topCornerRadius:10,bottomCornerRadius:24)).environment(\.colorScheme,.dark).foregroundStyle(.white).allowsHitTesting(false)
    }
  }
  @ViewBuilder private var stage:some View {
    VStack(spacing:15){
      switch steps.index {
      case 0:annotation
      case 1:recognize.frame(height:239)
      case 2,3:
        picture(steps.index==2 ? "Tour/two.webp":"Tour/slide.webp")
          .resizable().scaledToFit().frame(height:256).clipShape(RoundedRectangle(cornerRadius:9))
      default:history
      }
      if steps.index<4 {toolStrip}
    }.frame(maxWidth:.infinity,maxHeight:.infinity).background(TourBackdrop())
  }
  var body:some View {
    VStack(spacing:15) {
      Picker("功能",selection:$steps.index) {
        ForEach(0..<5,id:\.self){i in Text(PictureSteps.tabs[i]).tag(i)}
      }.labelsHidden().pickerStyle(.segmented).frame(width:494)
      HStack(spacing:12){
        Text(PictureSteps.headings[steps.index]).font(.system(size:20,weight:.semibold))
        Text([hotkey,"X","G","C","最多 50 条"][steps.index]).font(.system(size:12,weight:.medium))
          .padding(.horizontal,8).padding(.vertical,3).background(.quaternary,in:RoundedRectangle(cornerRadius:5))
      }.padding(.top,4)
      stage
      HStack(spacing:12){
        Button("跳过"){finish(false)}.buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
        Spacer()
        if steps.index==4 {Button("剪贴板设置…"){finish(true)}}
        if steps.index>0 {Button("上一张"){steps.advance(-1)}}
        Button(steps.index==4 ? "完成":"下一张"){
          if steps.index==4 {finish(false)}else{steps.advance(1)}
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      }.controlSize(.large)
    }.padding(.horizontal,22).padding(.vertical,18).frame(width:670,height:536)
      .background(Color(nsColor:.windowBackgroundColor))
  }
}

final class PictureWindow:NSWindow {
  var change:((Int)->Void)?
  override func sendEvent(_ event:NSEvent){
    if testing && event.type == .keyDown {return}
    if event.type == .keyDown && [123,124].contains(event.keyCode){
      change?(event.keyCode==123 ? -1:1);return
    }
    super.sendEvent(event)
  }
}
extension Delegate {
  func showTour() {
    guard !busy else{return}
    tourState.index=0
    let w=PictureWindow(contentRect:NSRect(x:0,y:0,width:670,height:536),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    w.title="拾图 · 功能图解";w.isReleasedWhenClosed=false
    w.change={[weak self] dir in self?.tourState.advance(dir)}
    let rootView=TourCard(steps:tourState,hotkey:testing ? "⌃⇧S" : (shortcuts.label(.area) ?? "框选截图")){[weak self] settings in
      self?.tourWindow?.close()
      if settings {self?.show();self?.call("history")}
    }
    w.contentView=NSHostingView(rootView:rootView)
    tourWindow?.close();tourWindow=w
    w.center();NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
    if !testing {UserDefaults.standard.set(true,forKey:PictureSteps.seenKey)}
  }
}
