import AppKit
// Fixtures use two different crop ratios. The same crops and notes appear
// in the walkthrough and the private clipboard export used to verify it.
enum SamplePair {
  static let first="预订按钮颜色偏黑，位置和文案保持不变。"
  static let second="只参考按钮的蓝色 #0879F5 和圆角。"
  static func detail(_ size:NSSize)->NSRect {
    let card=trainingRect(size)
    return NSRect(x:card.maxX-168,y:card.maxY-80,width:154,height:68)
  }
  static func arrow(_ view:QuickView) {
    let target=trainingRect(view.shot.size)
    view.choose(.arrow)
    view.begin(at:.init(x:target.midX-50,y:target.maxY-95))
    view.end(at:.init(x:target.maxX-162,y:target.maxY-46))
  }
}
extension Delegate {
  func sampleDesign(_ size:NSSize)->ScreenStill {
    guard testing,let d=try? Data(contentsOf:root.appendingPathComponent("Lake.png")),
          let lake=validatedImage(d),let picture=trainingPicture(size,lake:lake,design:true) else{fail("设计稿示例未加载")}
    return picture
  }

  func runQuickTest(){
    startPractice()
    guard let sample=quickEditor else{fail("练习启动失败")}
    verifyQuick(sample)
    exit(0)
  }
}
