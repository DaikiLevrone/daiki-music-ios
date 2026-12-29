// SPDX-License-Identifier: GPL-3.0-only
// Resolves catalog identities against a user-authorized local media library.
// No external catalog audio extraction; ambiguous versions are not substituted.
import Foundation
enum LocalAudioResolver {
    static func normalized(_ value:String,artist:Bool=false)->String {
        var s=value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current).lowercased()
        if artist{s=s.replacingOccurrences(of:#"\s*[-–]\s*topic\s*$"#,with:"",options:.regularExpression)}
        else{s=s.replacingOccurrences(of:#"\s*[\(\[]\s*(official\s+(music\s+)?video|official\s+audio|lyric\s+video|official\s+visualizer)\s*[\)\]]\s*$"#,with:"",options:.regularExpression)}
        return s.replacingOccurrences(of:#"[^\p{L}\p{N}]+"#,with:" ",options:.regularExpression).trimmingCharacters(in:.whitespaces)
    }
    static func key(_ item:MediaTrack)->String {normalized(item.title)+"|"+normalized(item.artist,artist:true)}
    static func match(_ catalog:MediaTrack,in candidates:[MediaTrack],available:(MediaTrack)->Bool)->MediaTrack? {
        let title=normalized(catalog.title),artist=normalized(catalog.artist,artist:true)
        guard !title.isEmpty,!artist.isEmpty else{return nil}
        var distinct:[String:MediaTrack]=[:]
        for item in candidates where item.canPlay && available(item) {
            guard normalized(item.title)==title,normalized(item.artist,artist:true)==artist else{continue}
            if let a=catalog.duration,let b=item.duration,a>0,b>0,abs(a-b)>5 {continue}
            let identity:String
            if let id=item.appleLibraryID{identity="apple-library:"+id}
            else if let id=item.devicePersistentID{identity="device:"+String(id)}
            else if let file=item.fileName{identity="file:"+file}
            else{identity=item.streamURL?.absoluteString ?? item.id}
            distinct[identity]=item
        }
        return distinct.count==1 ? distinct.values.first : nil
    }
}
