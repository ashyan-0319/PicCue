import AppKit

// Geometry adapted from DynamicNotchKit NSScreen+Extensions.swift (MIT).
// The camera cutout belongs to the physical screen, not its visibleFrame.
struct NotchGeometry {
  let cutout:NSRect
  let trigger:NSRect
  let hasCamera:Bool
  init(_ screen:NSScreen){
    self.init(frame:screen.frame,inset:screen.safeAreaInsets.top,
              left:screen.auxiliaryTopLeftArea?.width,right:screen.auxiliaryTopRightArea?.width)
  }
  init(frame:NSRect,inset:CGFloat,left:CGFloat?,right:CGFloat?){
    let measured=frame.width-(left ?? 0)-(right ?? 0)
    let valid=left != nil && right != nil && measured>48 && measured<frame.width/2
    hasCamera=inset>0
    let width:CGFloat=hasCamera ? (valid ? measured:184):112
    let height:CGFloat=hasCamera ? inset:4
    let x=hasCamera && valid ? frame.minX+(left ?? 0):frame.midX-width/2
    cutout=NSRect(x:x,y:frame.maxY-height,width:width,height:height)
    // The pointer may jump over the physical camera. Include its lower lip.
    let lip:CGFloat=hasCamera ? 5:2
    trigger=NSRect(x:x,y:cutout.minY-lip,width:width,height:height+lip+0.5)
  }
}

// Never open on a fast pass, or immediately re-open beneath the pointer after
// a click. A short departure grace period bridges the expanding lower edge.
struct NotchHover {
  enum Event {case none,open,close}
  private var arrival:TimeInterval?
  private var departure:TimeInterval?
  private var suppressed=false
  mutating func reset(block:Bool=false){arrival=nil;departure=nil;suppressed=block}
  mutating func update(_ now:TimeInterval,atEdge:Bool,inPanel:Bool,open:Bool,blocked:Bool)->Event {
    if blocked {reset(block:atEdge);return .none}
    if !atEdge {arrival=nil;suppressed=false}
    if open {
      arrival=nil
      if inPanel || atEdge {departure=nil;return .none}
      if let t=departure {
        if now-t>=0.30 {reset();return .close}
      } else {departure=now}
    }else if atEdge && !suppressed {
      if let t=arrival {
        if now-t>=0.16 {reset();return .open}
      }else{arrival=now}
    }
    return .none
  }
}
