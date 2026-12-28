import Foundation

struct OriginalShelf: Identifiable, Codable { let id:Int; let title:String; let tracks:[MediaTrack]; var songGrid=false; var rowCount=4 }
enum OriginalHome {
    enum Failure: Error { case invalid }
    static func decode(_ data:Data) throws -> [OriginalShelf] {
        guard data.count < 20_000_000,
              let root = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              root["logged_in"] as? Bool == true,
              let shelves=root["shelves"] as? [[String:Any]] else { throw Failure.invalid }
        func url(_ kind:String,_ id:String)->URL? {
            var u=URLComponents();u.scheme="https";u.host="music.youtube.com"
            u.path=kind=="Song" ? "/watch" : (kind=="Playlist" || kind=="Album" ? "/playlist" : "/channel/"+id)
            if kind=="Song" {u.queryItems=[URLQueryItem(name:"v",value:id)]}
            else if kind=="Playlist" || kind=="Album" {u.queryItems=[URLQueryItem(name:"list",value:id)]}
            return u.url
        }
        func image(_ d:[String:Any])->URL? {
            let thumbnails=(d["thumbs"] as? [[String:Any]]) ?? []
            guard let raw=thumbnails.last?["url"] as? String,let u=URL(string:raw),u.scheme=="https" else{return nil}
            return u
        }
        func track(_ d:[String:Any])->MediaTrack? {
            guard let id=d["id"] as? String,let title=d["title"] as? String else{return nil}
            let artists=(d["artists"] as? [[String:Any]] ?? []).compactMap{$0["name"] as? String}.joined(separator:", ")
            let album=(d["album"] as? [String:Any])?["name"] as? String ?? ""
            return MediaTrack(id:id,title:title,artist:artists,album:album,artwork:image(d),source:.youtubeMetadata,externalURL:url("Song",id))
        }
        return shelves.enumerated().compactMap { i,s in
            guard let kind=s["kind"] as? [String:Any] else{return nil}
            var items:[MediaTrack]=[];var songGrid=false;var rowCount=4
            if let songs=kind["Songs"] as? [String:Any],let tracks=songs["tracks"] as? [[String:Any]] {items=tracks.compactMap(track);songGrid=true;rowCount=min(5,max(2,songs["rows"] as? Int ?? 4))}
            else if let cards=kind["Cards"] as? [[String:Any]] {
                items=cards.compactMap { c in
                    guard let target=c["target"] as? [String:Any] else{return nil}
                    if let song=target["Song"] as? [String:Any],let t=track(song){return t}
                    for k in ["Album","Playlist","Artist"] {
                        if let id=target[k] as? String,let title=c["title"] as? String {
                            return MediaTrack(id:k+":"+id,title:title,artist:c["subtitle"] as? String ?? "",artwork:image(c),source:.youtubeMetadata,externalURL:url(k,id))
                        }
                    }
                    return nil
                }
            }
            return items.isEmpty ? nil : OriginalShelf(id:i,title:s["title"] as? String ?? "",tracks:items,songGrid:songGrid,rowCount:rowCount)
        }
    }
}
