// SPDX-License-Identifier: GPL-3.0-only
// Behavioral port from grapedjuice/aeri v0.5.1 src/ui/queue.rs:
// play_next, enqueue_up_next, add_many_up_next, advance, back,
// toggle_shuffle_with_history and unshuffle. The AVPlayer backend remains native.
import Foundation

struct AeriQueueCore: Codable {
    struct Entry: Codable, Equatable {
        var token: UUID = UUID()
        var track: MediaTrack
        var queued = false
    }
    var entries: [Entry] = []
    var index: Int? = nil
    var unshuffled: [UUID]? = nil
    var played: Set<UUID> = []
    var repeatMode: Int = 0
    var autoplay = true
    var position: Double = 0
    var current: Entry? { index.flatMap { entries.indices.contains($0) ? entries[$0] : nil } }
    var shuffled: Bool { unshuffled != nil }

    mutating func start(_ tracks: [MediaTrack], at selected: Int, shuffle: Bool) {
        entries=tracks.map{Entry(track:$0)}
        index=entries.indices.contains(selected) ? selected : nil
        played=[];unshuffled=nil;position=0
        if let current{played.insert(current.token)}
        if shuffle{toggleShuffle()}
    }
    mutating func jump(_ i: Int) -> Bool {
        guard entries.indices.contains(i) else{return false}
        index=i;position=0;played.insert(entries[i].token);return true
    }
    mutating func advance() -> Bool {
        guard let i=index else{return false}
        if i+1<entries.count{return jump(i+1)}
        if repeatMode==2,!entries.isEmpty{return jump(0)}
        return false
    }
    mutating func back() -> Bool {
        guard let i=index,i>0 else{return false};return jump(i-1)
    }
    mutating func add(_ track: MediaTrack, next: Bool) -> Bool {
        var at=(index.map{$0+1} ?? 0)
        at=min(at,entries.count)
        if !next{while at<entries.count && entries[at].queued{at+=1}}
        let entry=Entry(track:track,queued:true)
        entries.insert(entry,at:at)
        if var order=unshuffled{
            let originalCurrent=current.flatMap{c in order.firstIndex(of:c.token)}
            let target=min((originalCurrent.map{$0+1} ?? order.count),order.count)
            order.insert(entry.token,at:target);unshuffled=order
        }
        if index==nil{return jump(0)}
        return false
    }
    mutating func appendAutoplay(_ track:MediaTrack){entries.append(Entry(track:track))}
    mutating func toggleShuffle() {
        let currentID=current?.token
        if let order=unshuffled {
            let dictionary=Dictionary(uniqueKeysWithValues:entries.map{($0.token,$0)})
            let restore=order.compactMap{dictionary[$0]}
            let restored=Set(restore.map(\.token));entries=restore+entries.filter{!restored.contains($0.token)}
            index=currentID.flatMap{id in entries.firstIndex(where:{$0.token==id})}
            unshuffled=nil
            return
        }
        guard !entries.isEmpty else{return}
        unshuffled=entries.map(\.token)
        if let i=index {
            let history=Array(entries[..<i])
            let currentEntry=entries[i]
            let rest=Array(entries[(i+1)...])
            let queued=rest.prefix(while:{$0.queued})
            entries=history+[currentEntry]+Array(queued)+rest.dropFirst(queued.count).shuffled()
            index=history.count
        }
    }
    mutating func move(_ offsets:IndexSet,to:Int){
        let valid=offsets.filter{entries.indices.contains($0)}
        let token=current?.token
        let moving=valid.map{entries[$0]}
        for i in valid.reversed(){entries.remove(at:i)}
        let at=max(0,min(entries.count,to-valid.filter{$0<to}.count))
        entries.insert(contentsOf:moving,at:at)
        index=token.flatMap{id in entries.firstIndex(where:{$0.token==id})}
    }
    mutating func remove(_ offsets:IndexSet){
        let token=current?.token
        let removed=Set(offsets.filter{entries.indices.contains($0)&&entries[$0].token != token}.map{entries[$0].token})
        entries.removeAll{removed.contains($0.token)}
        unshuffled?.removeAll{removed.contains($0)}
        index=token.flatMap{id in entries.firstIndex(where:{$0.token==id})}
    }
}
