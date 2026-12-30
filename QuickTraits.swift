import Foundation
import WebKit

// The library stores names and hints only. Reference selections belong to a draft.
final class ReferenceTraits {
  typealias Entry=[String:String]
  private let store:UserDefaults?
  private let key="AshSnap.referenceTraits.v1"
  private(set) var entries:[Entry]
  init(store:UserDefaults?){
    self.store=store
    entries=(store?.array(forKey:key) as? [Entry] ?? []).filter{
      UUID(uuidString:$0["id"] ?? "") != nil && !($0["name"] ?? "").isEmpty
    }
  }
  func update(_ request:[String:Any])->[String:Any]{
    let id=request["id"] as? String ?? ""
    let index=entries.firstIndex{$0["id"]==id}
    if !id.isEmpty && index==nil {return ["error":"这个标签已删除。"]}
    if request["remove"] as? Bool == true {
      guard let index else{return ["error":"请选择自定义标签。"]}
      entries.remove(at:index)
    }else{
      let name=(request["name"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
      let hint=(request["hint"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
      guard !name.isEmpty,name.utf16.count<=16,hint.utf16.count<=80,
        name.rangeOfCharacter(from:.controlCharacters)==nil else{return ["error":"名称限 1 至 16 字，说明限 80 字。"]}
      let names=["尺寸","颜色","风格","构图"]+entries.filter{$0["id"] != id}.compactMap{$0["name"]}
      if names.contains(where:{$0.compare(name,options:[.caseInsensitive,.widthInsensitive]) == .orderedSame}){
        return ["error":"已有同名标签，请换一个名称。"]
      }
      let entry=["id":id.isEmpty ? UUID().uuidString:id,"name":name,"hint":hint]
      if let index {entries[index]=entry}else{entries.append(entry)}
    }
    store?.set(entries,forKey:key)
    return ["traits":entries,"id":id.isEmpty ? entries.last?["id"] ?? "":id]
  }
}
extension Delegate {
  func syncTraits(except source:QuickNotes){
    var seen=Set<ObjectIdentifier>()
    let all=[noteReview,lastNotes,resumeNotes,quickEditor?.comments].compactMap{$0}+otherNoteWindows
    for n in all where n !== source && n.ready && !n.closed && seen.insert(ObjectIdentifier(n)).inserted {
      n.web.callAsyncJavaScript("noteApp.syncTraits(entries)",arguments:["entries":traits.entries],in:nil,in:.page,completionHandler:nil)
    }
  }
}
