
import Foundation
import SwiftUI

struct TVFeedLabel:Equatable {let title:String;let artist:String;let album:String}
struct TVFeedShelf:Equatable {let title:String;let kind:String;let rows:Int;let items:[TVFeedLabel]}
struct TVFeedSession {
    private(set) var enabled=false
    private(set) var shelves:[TVFeedShelf]=[]
    private(set) var status="unavailable"
    private var revision:String?
    private var received:Date?
    mutating func setEnabled(_ value:Bool){enabled=value;if !value{invalidate()}}
    mutating func invalidate(){shelves=[];revision=nil;received=nil;status="unavailable"}
    mutating func expire(now:Date){if let received,now.timeIntervalSince(received)>=60{invalidate()}}
    mutating func receive(_ event:[String:Any],now:Date){
        guard enabled else{return}
        invalidate()
        guard let state=event["status"] as? String,["ok","unavailable","logged_out"].contains(state)else{return}
        status=state
        guard state=="ok",let rev=event["revision"] as? String,!rev.isEmpty,rev.utf8.count<=128,
              let input=event["shelves"] as? [[String:Any]],input.count<=30 else{return}
        func label(_ raw:Any?)->String?{guard let s=raw as? String,s.utf8.count<=256 else{return nil};return s}
        var out:[TVFeedShelf]=[]
        for shelf in input{
            guard Set(shelf.keys)==Set(["title","kind","rows","items"]),
              let title=label(shelf["title"]),let kind=shelf["kind"] as? String,["songs","cards"].contains(kind),
              let rows=shelf["rows"] as? Int,(1...5).contains(rows),
              let list=shelf["items"] as? [[String:Any]],list.count<=30 else{status="unavailable";return}
            var items:[TVFeedLabel]=[]
            for item in list{
                guard Set(item.keys)==Set(["title","artist","album"]),let title=label(item["title"]),let artist=label(item["artist"]),let album=label(item["album"]) else{status="unavailable";return}
                items.append(TVFeedLabel(title:title,artist:artist,album:album))
            }
            out.append(TVFeedShelf(title:title,kind:kind,rows:rows,items:items))
        }
        revision=rev;received=now;shelves=out
    }
}
struct TVFeedReadOnlyView:View{
    let feed:TVFeedSession
    let width:CGFloat
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            Text("Para ti desde Apple TV").font(.headline).padding(.horizontal,20)
            Text("Recomendaciones de la cuenta activa del Apple TV. Solo lectura.").font(.caption).foregroundStyle(.secondary).padding(.horizontal,20)
            if feed.shelves.isEmpty {
                Text(feed.status=="logged_out" ? "La cuenta de Apple TV no est? conectada." : "El feed no est? disponible. Habilita su lectura para este iPhone en Apple TV.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal,20)
            }
            ForEach(feed.shelves.indices,id:\.self){i in
                let shelf=feed.shelves[i]
                VStack(alignment:.leading,spacing:10){
                    Text(shelf.title).font(.title3.bold()).padding(.horizontal,20)
                    ScrollView(.horizontal,showsIndicators:false){
                        LazyHGrid(rows:Array(repeating:GridItem(.fixed(62),spacing:8),count:shelf.kind=="songs" ? shelf.rows:1),spacing:12){
                            ForEach(shelf.items.indices,id:\.self){j in
                                let item=shelf.items[j]
                                VStack(alignment:.leading,spacing:4){
                                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Text([item.artist,item.album].filter{!$0.isEmpty}.joined(separator:" ? ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(width:min(300,max(150,width*0.48)),alignment:.leading).padding(8)
                                 .background(.thinMaterial,in:RoundedRectangle(cornerRadius:9))
                            }
                        }.padding(.horizontal,20)
                    }
                }
            }
        }
    }
}
