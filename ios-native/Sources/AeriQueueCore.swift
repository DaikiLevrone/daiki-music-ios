
// Original Aeri Rust queue/shuffle implementation is linked as a static iOS library.
// This Swift adapter preserves V9 persistence and delegates operations through the C ABI.
import Foundation
enum AeriNative {
    static var abi: UInt32 { aeri_core_abi_version() }
    static func seek(_ sample:Double,_ duration:Double)->Double { aeri_seek_position(sample,duration) }
    static func clock(_ sample:Double,_ duration:Double,_ age:Double=0,_ speed:Double=1,_ playing:Bool=false)->Double {
        aeri_clock_position(sample,duration,age,speed,playing)
    }
}
struct AeriQueueCore: Codable {
    struct Entry: Codable, Equatable {var token:UUID=UUID();var track:MediaTrack;var queued=false}
    var entries:[Entry]=[]
    var index:Int?
    var unshuffled:[UUID]?
    var played:Set<UUID>=[]
    var repeatMode=0
    var autoplay=true
    var position:Double=0
    var current:Entry?{index.flatMap{entries.indices.contains($0) ? entries[$0] : nil}}
    var shuffled:Bool{unshuffled != nil}
    private struct Request:Codable {
        var state:AeriQueueCore;var op:String;var newEntries:[Entry]?;var index:Int?;var shuffle:Bool?;var next:Bool?;var offsets:[Int]?;var destination:Int?
    }
    private struct Response:Codable{var state:AeriQueueCore;var changed:Bool}
    @discardableResult private mutating func apply(_ op:String,newEntries:[Entry]?=nil,index:Int?=nil,shuffle:Bool?=nil,next:Bool?=nil,offsets:[Int]?=nil,destination:Int?=nil)->Bool {
        let request=Request(state:self,op:op,newEntries:newEntries,index:index,shuffle:shuffle,next:next,offsets:offsets,destination:destination)
        guard let data=try? JSONEncoder().encode(request),let input=String(data:data,encoding:.utf8)else{return false}
        guard let pointer=input.withCString({aeri_queue_apply($0)})else{return false}
        defer{aeri_string_free(pointer)}
        guard let response=try? JSONDecoder().decode(Response.self,from:Data(String(cString:pointer).utf8))else{return false}
        self=response.state;return response.changed
    }
    @discardableResult mutating func start(_ tracks:[MediaTrack],at selected:Int,shuffle:Bool)->Bool{
        apply("start",newEntries:tracks.map{Entry(track:$0)},index:selected,shuffle:shuffle)
    }
    mutating func jump(_ i:Int)->Bool{apply("jump",index:i)}
    mutating func advance()->Bool{apply("advance")}
    mutating func back()->Bool{apply("back")}
    mutating func add(_ track:MediaTrack,next:Bool)->Bool{apply("add",newEntries:[Entry(track:track)],next:next)}
    mutating func appendAutoplay(_ track:MediaTrack){apply("autoplay",newEntries:[Entry(track:track)])}
    mutating func confirmStarted(){if let current,!played.contains(current.token){apply("confirm")}}
    mutating func toggleShuffle(){apply("shuffle")}
    mutating func move(_ offsets:IndexSet,to:Int){apply("move",offsets:Array(offsets),destination:to)}
    mutating func remove(_ offsets:IndexSet){apply("remove",offsets:Array(offsets))}
}
