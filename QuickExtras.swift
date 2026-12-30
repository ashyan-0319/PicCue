import AppKit
import Vision
import CoreML

extension QuickTool {
  var family:QuickTool { self == .ellipse ? .rect:self == .line ? .arrow:self }
  var alternate:QuickTool? {
    switch self {
    case .ellipse:return .rect
    case .rect:return .ellipse
    case .line:return .arrow
    case .arrow:return .line
    default:return nil
    }
  }
}

extension QuickView {
  var coveredSelection:Bool {
    guard !selection.isEmpty,let last=marks.last,last.kind == .cover else{return false}
    return last.extent.integral.contains(selection)
  }
  @discardableResult func cancelRecognition()->Bool {
    guard recognition != nil else{return false}
    recognition=nil;say("已取消文字识别。",for:0.9);return true
  }
  func changeStroke(_ amount:CGFloat) {
    guard motion == .idle,caption.isHidden else{return}
    let shape=selectedMark.flatMap{marks.indices.contains($0) ? marks[$0].kind:nil} ?? tool
    guard [.arrow,.line,.pen,.rect,.ellipse,.text].contains(shape) else{return}
    if shape == .text {
      scaleCaption(amount)
      say("字号  "+String(Int(captionStyle.size))+" pt",for:0.8);return
    }
    let next=max(1,min(12,thickness+amount))
    guard next != thickness else{return}
    thickness=next;updateStyle()
    say("线宽  "+String(Int(thickness))+" pt",for:0.8)
  }
  override func scrollWheel(with event:NSEvent) {
    guard !selection.isEmpty,event.momentumPhase.isEmpty,event.scrollingDeltaY != 0 else{return}
    if event.hasPreciseScrollingDeltas {
      if event.phase == .began {strokeAccumulator=0}
      strokeAccumulator+=event.scrollingDeltaY
      if abs(strokeAccumulator)<14 {return}
      changeStroke(strokeAccumulator>0 ? 1:-1);strokeAccumulator=0
    }else{changeStroke(event.scrollingDeltaY>0 ? 1:-1)}
  }
}

// Recognition receives only the rendered selection. The original screen and
// covered pixels are never supplied to Vision, the clipboard or a remote API.
enum LocalReading {
  struct Reading {
    let text:String
    let englishOnly:Bool
    let mode:String
  }
  static func read(_ image:CGImage) throws ->Reading {
    do {return try recognize(image,level:.accurate,cpu:false)}
    catch {
      // A GPU or model failure must not discard the selection. Retry the same
      // flattened crop locally. Empty results do not trigger another pass.
      if let result=try? recognize(image,level:.accurate,cpu:true) {return result}
      return try recognize(image,level:.fast,cpu:true)
    }
  }
  private static func recognize(_ image:CGImage,level:VNRequestTextRecognitionLevel,cpu:Bool) throws ->Reading {
    let request=VNRecognizeTextRequest()
    request.recognitionLevel=level
    request.usesLanguageCorrection=false
    let supported=try request.supportedRecognitionLanguages()
    let active=["zh-Hans","en-US"].filter{supported.contains($0)}
    guard !active.isEmpty else{throw CocoaError(.featureUnsupported)}
    request.recognitionLanguages=active
    if cpu,let devices=try? request.supportedComputeStageDevices {
      for (stage,options) in devices {
        for device in options {
          if case .cpu = device {request.setComputeDevice(device,for:stage);break}
        }
      }
    }
    try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
    let text=(request.results ?? []).compactMap{$0.topCandidates(1).first?.string}
      .joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
    return Reading(text:text,englishOnly:!active.contains("zh-Hans"),
      mode:level == .fast ? "fast":cpu ? "accurate-cpu":"accurate")
  }
}

extension Delegate {
  func recognizeCrop(_ image:CGImage,_ editor:QuickView) {
    guard editor.recognition==nil,!editor.tutorial else{return}
    guard !editor.coveredSelection else {
      editor.say("选区已全部遮挡，没有可识别的文字。")
      return
    }
    let board:NSPasteboard
    if testing {
      guard let testBoard else{return}
      board=testBoard
    } else {board = .general}
    let version=board.changeCount
    let revision=editor.revision
    let job=UUID()
    editor.recognition=job
    editor.say("正在识别选区文字…  Esc 取消",for:15)
    DispatchQueue.main.asyncAfter(deadline:.now()+15) { [weak self,weak editor] in
      guard let self,let editor,self.quickEditor===editor,editor.recognition==job else{return}
      editor.recognition=nil
      editor.say("本机识别超时，请按 X 重试。")
    }
    DispatchQueue.global(qos:.userInitiated).async { [weak self,weak editor] in
      let reading=try? LocalReading.read(image)
      DispatchQueue.main.async {
        guard let self,let editor,self.quickEditor===editor,editor.recognition==job else{return}
        editor.recognition=nil
        guard editor.revision==revision,editor.motion == .idle,editor.caption.isHidden,
              board.changeCount==version else{
          editor.say("选区或剪贴板已更改，按 X 重新识别。");return
        }
        guard let reading else{editor.say("本机识别暂时不可用，请按 X 重试。");return}
        let text=reading.text
        guard !text.isEmpty else{
          editor.say(reading.englishOnly ? "中文识别暂不可用，未识别到英文或数字。":"未识别到文字，请扩大范围后重试。");return
        }
        board.clearContents()
        guard board.setString(text,forType:.string) else{editor.say("复制文字失败。");return}
        if reading.englishOnly {
          editor.say("已复制快速识别结果，仅支持英文和数字。请核对后使用。",for:4)
        }else if !editor.marks.isEmpty || editor.editingSticker {
          editor.say("已复制选区文字，标注仍保留。")
        }else{
          self.rememberRegion(editor);self.releaseOverlay()
          self.pulse("已复制选区文字 · ⌘V 粘贴")
        }
      }
    }
  }
}
