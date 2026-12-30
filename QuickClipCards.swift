import AppKit
import SwiftUI

extension ClipItem {
  var swatch:Color? {
    guard !image,title.count==7,title.first=="#",let hex=Int(title.dropFirst(),radix:16) else{return nil}
    return Color(red:Double(hex>>16)/255,green:Double(hex>>8&255)/255,blue:Double(hex&255)/255)
  }
}
private struct CardAction:View {
  let glyph:String
  let label:String
  let action:()->Void
  @State private var over=false
  var body:some View {
    Button(action:action){
      Image(nsImage:SnapIcon.image(glyph) ?? NSImage()).renderingMode(.template)
        .resizable().frame(width:16,height:16).frame(width:26,height:26)
        .foregroundStyle(.white.opacity(over ? 1:0.75))
        .background(.white.opacity(over ? 0.14:0),in:RoundedRectangle(cornerRadius:6))
        .contentShape(Rectangle())
    }.help(label).accessibilityLabel(label).onHover{over=$0}
  }
}

struct ClipCard:View {
  let item:ClipItem
  let active:Bool
  let copy:()->Void
  let pin:()->Void
  let remove:()->Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var hover=false
  var body:some View {
    VStack(alignment:.leading,spacing:0) {
      HStack(spacing:6) {
        Image(systemName:item.image ? "photo":item.swatch==nil ? "text.alignleft":"paintpalette")
        Text(item.image ? "图片":item.swatch==nil ? "文字":"颜色")
        Spacer()
        Button(action:remove){Image(systemName:"xmark").font(.system(size:10,weight:.medium)).frame(width:21,height:21).contentShape(Rectangle())}
          .help("移除这条记录").accessibilityLabel("移除这条记录").opacity(hover ? 1:0.45)
      }.background(Color.clear.contentShape(Rectangle()).onTapGesture(perform:copy)).foregroundStyle(.white.opacity(0.73)).font(.system(size:11,weight:.medium)).padding(.leading,12).padding(.trailing,5).frame(height:31)
      Button(action:copy){
        VStack(alignment:.leading,spacing:6){
          if let thumb=item.thumbnail {
            Image(nsImage:thumb).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
              .background(.black.opacity(0.35)).clipShape(RoundedRectangle(cornerRadius:7))
          } else if let color=item.swatch {
            RoundedRectangle(cornerRadius:8).fill(color).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.white.opacity(0.12)))
          } else {
            Text(verbatim:item.title).lineLimit(4).multilineTextAlignment(.leading).font(.system(size:14,weight:.medium)).lineSpacing(3).foregroundStyle(.white)
              .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(.top,5)
          }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(.horizontal,11).contentShape(Rectangle())
      }.help("复制这一条")
      HStack(spacing:2){
        Text(verbatim:item.swatch==nil ? item.subtitle:item.title)
          .font(.system(size:11)).lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.white.opacity(0.58))
          .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).onTapGesture(perform:copy)
        CardAction(glyph:"doc.on.doc",label:"复制 · 回到目标窗口按 ⌘V 粘贴",action:copy)
        CardAction(glyph:"pin",label:"贴到屏幕 (F)",action:pin)
      }.padding(.leading,11).padding(.trailing,6).frame(height:34)
    }.buttonStyle(.plain).frame(width:169,height:144)
      .background(Color(white:hover ? 0.19:0.125),in:RoundedRectangle(cornerRadius:15,style:.continuous))
      .overlay(RoundedRectangle(cornerRadius:15,style:.continuous).strokeBorder(active ? Color.blue:Color.white.opacity(hover ? 0.34:0.08),lineWidth:active ? 2:1))
      .offset(y:hover && !reduced ? -2:0).animation(reduced ? nil:.easeOut(duration:0.13),value:hover)
      .onHover{hover=$0}
  }
}

final class ClipNavigation:ObservableObject {
  @Published var filter=0
  @Published var selected:UUID?
  weak var rail:ClipScroll?
  let store:ClipStore
  let action:(String)->Void
  private let pinEntry:(ClipItem)->Void
  init(_ store:ClipStore,pin:@escaping(ClipItem)->Void,action:@escaping(String)->Void){
    self.store=store;self.action=action;pinEntry=pin
  }
  func pin(_ item:ClipItem){
    guard store.items.contains(where:{$0.id==item.id}) else{return}
    pinEntry(item)
  }
  func pinSelected(){if let item=rows.first(where:{$0.id==selected}) {pin(item)}}
  var rows:[ClipItem]{store.items.filter{filter==0 || ($0.image ? 2:1)==filter}}
  func move(_ step:Int){
    let items=rows
    guard !items.isEmpty else{return}
    let old=items.firstIndex(where:{$0.id==selected}) ?? (step>0 ? -1:1)
    let i=max(0,min(items.count-1,old+step))
    selected=items[i].id
    rail?.reveal(i)
  }
  func copy(_ item:ClipItem){
    if store.restore(item){action("copied")}
    else {action("failed")}
  }
  func accept(){if let item=rows.first(where:{$0.id==selected}) {copy(item)}}
  func choose(_ index:Int){filter=index;selected=nil;rail?.scrollTo(0)}
}
struct ClipCards:View {
  let entries:[ClipItem]
  let selected:UUID?
  let nav:ClipNavigation
  var body:some View {
    HStack(spacing:10){
      ForEach(entries){entry in
        ClipCard(item:entry,active:entry.id==selected,copy:{nav.copy(entry)},pin:{nav.pin(entry)},remove:{nav.store.remove(entry.id)})
      }
    }.padding(.horizontal,18).frame(height:158).frame(maxWidth:.infinity,alignment:.leading)
  }
}

// A native horizontal scroller preserves trackpad inertia. Translate only wheel input.
final class ClipScroll:NSScrollView {
  var cards:NSHostingView<ClipCards>?
  weak var navigation:ClipNavigation?
  func scrollTo(_ proposed:CGFloat){
    guard let doc=documentView else{return}
    let x=max(0,min(doc.frame.width-contentView.bounds.width,proposed))
    contentView.scroll(to:NSPoint(x:x,y:0));reflectScrolledClipView(contentView)
  }
  func reveal(_ i:Int){
    let start=CGFloat(i)*179+18,end=start+169,visible=contentView.bounds
    if start<visible.minX+12 {scrollTo(start-18)}
    else if end>visible.maxX-12 {scrollTo(end-visible.width+18)}
  }
  override func scrollWheel(with event:NSEvent){
    if navigation?.selected != nil {navigation?.selected=nil}
    if event.hasPreciseScrollingDeltas && (event.phase != [] || event.momentumPhase != []) && (abs(event.scrollingDeltaX)>0.01 || event.scrollingDeltaY==0) {
      super.scrollWheel(with:event)
    } else {
      let delta=(event.scrollingDeltaX != 0 ? event.scrollingDeltaX:event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1:42)
      scrollTo(contentView.bounds.minX-delta)
    }
  }
}

struct ClipRail:NSViewRepresentable {
  let entries:[ClipItem]
  let selected:UUID?
  let nav:ClipNavigation
  func sizeThatFits(_ proposal:ProposedViewSize,nsView:ClipScroll,context:Context)->CGSize? {
    CGSize(width:proposal.width ?? 640,height:158)
  }
  func makeNSView(context:Context)->ClipScroll {
    let rail=ClipScroll(frame:NSRect(x:0,y:0,width:640,height:158))
    rail.drawsBackground=false;rail.hasVerticalScroller=false;rail.hasHorizontalScroller=true
    rail.scrollerStyle = .overlay;rail.autohidesScrollers=true;rail.horizontalScrollElasticity = .allowed
    rail.verticalScrollElasticity = .none
    let host=NSHostingView(rootView:ClipCards(entries:entries,selected:selected,nav:nav))
    host.sizingOptions=[];host.autoresizingMask=[];host.setFrameSize(.init(width:CGFloat(entries.count)*179+26,height:158))
    rail.cards=host;rail.documentView=host;rail.navigation=nav;nav.rail=rail
    return rail
  }
  func updateNSView(_ rail:ClipScroll,context:Context){
    rail.cards?.rootView=ClipCards(entries:entries,selected:selected,nav:nav)
    rail.cards?.frame=NSRect(x:0,y:0,width:max(rail.contentView.bounds.width,CGFloat(entries.count)*179+26),height:158)
    rail.scrollTo(entries.count<5 ? 0:rail.contentView.bounds.minX)
  }
}

struct ClipBrowser:View {
  @ObservedObject var store:ClipStore
  @ObservedObject var nav:ClipNavigation
  @State private var confirming=false
  @Namespace private var activeFilter
  @Environment(\.accessibilityReduceMotion) private var reduced
  private var header:some View {
    HStack(spacing:9) {
      Image(systemName:"doc.on.clipboard").font(.system(size:15,weight:.medium))
      Text("历史剪贴板").font(.system(size:15,weight:.semibold))
      if store.enabled {Text("\(store.items.count) / 50").foregroundStyle(.white.opacity(0.56)).font(.system(size:12)).monospacedDigit()}
      Spacer()
      if store.enabled {
        HStack(spacing:1) {
          ForEach(0..<3,id:\.self){index in
            Button{withAnimation(reduced ? nil:.easeOut(duration:0.17)){nav.choose(index)}}label:{
              Text(["全部","文字","图片"][index]).font(.system(size:12,weight:.medium))
                .foregroundStyle(.white.opacity(nav.filter==index ? 1:0.6))
                .frame(width:49,height:25).background{
                  if nav.filter==index {Capsule().fill(Color(white:0.235)).matchedGeometryEffect(id:"selected",in:activeFilter)}
                }.contentShape(Capsule())
            }
          }
        }.padding(3).background(Color(white:0.10),in:Capsule()).padding(.trailing,6)
      }
      Button{nav.action("settings")}label:{Image(systemName:"gearshape").frame(width:28,height:28).background(.white.opacity(0.095),in:Circle())}.help("历史剪贴板设置")
      Button{nav.action("close")}label:{Image(systemName:"chevron.up").font(.system(size:12,weight:.semibold)).frame(width:28,height:28).background(.white.opacity(0.095),in:Circle())}.help("收起 (Esc)")
    }.buttonStyle(.plain).padding(.horizontal,21).frame(height:54)
  }
  var body:some View {
    VStack(spacing:0){
      header
      if store.enabled {
        if nav.rows.isEmpty {
          VStack(spacing:12) {
            Image(systemName:nav.filter==2 ? "photo":"doc.on.clipboard").font(.system(size:28))
            Text(nav.filter==0 ? "复制后，内容就会出现在这里":nav.filter==1 ? "还没有复制文字":"还没有复制图片")
          }.foregroundStyle(.secondary).frame(height:158)
        } else {
          ClipRail(entries:nav.rows,selected:nav.selected,nav:nav).frame(height:158)
        }
        HStack(spacing:9){
          if confirming {
            Text("清空所有记录？")
            Spacer()
            Button("取消"){confirming=false}
            Button("确认清空",role:.destructive){store.clear();confirming=false}
          }else{
            Image(systemName:"arrow.left.and.right")
            Text("左右滑动 · 点选复制 · 点图钉贴到屏幕")
            Spacer()
            Button("清空"){confirming=true}.buttonStyle(.plain).disabled(store.items.isEmpty)
          }
        }.font(.system(size:12)).foregroundStyle(.white.opacity(0.64)).padding(.horizontal,24).frame(height:37)
      } else {
        Spacer()
        Image(systemName:"doc.on.clipboard").font(.system(size:31))
        Text("找回刚才复制的内容").font(.headline).padding(.top,12)
        Text("开启后保留最近 50 条文字和图片。\n仅存本机内存，关闭记录或退出拾图即清空。\n未标记的敏感文字也可能被记录。")
          .font(.system(size:12)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4).padding(.vertical,11)
        Button("开启历史剪贴板"){nav.action("enable")}.buttonStyle(.borderedProminent).controlSize(.large)
        Spacer()
      }
    }.foregroundStyle(.white).frame(maxWidth:.infinity,maxHeight:.infinity).environment(\.colorScheme,.dark)
  }
}
