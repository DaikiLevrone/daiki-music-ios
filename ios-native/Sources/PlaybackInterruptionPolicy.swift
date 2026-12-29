// Independent playback-intent policy, using Apple's AVAudioSession interruption guidance.
// Preserves explicit user pauses and headphone-unplug privacy across interruption events.
struct PlaybackInterruptionPolicy {
    private(set) var interrupted=false
    private var wantsPlayback=false
    private var resumePending=false

    mutating func requestPlay()->Bool {
        wantsPlayback=true
        if interrupted{resumePending=true;return false}
        return true
    }
    mutating func cancel(){
        wantsPlayback=false
        resumePending=false
    }
    mutating func begin(){
        guard !interrupted else{return}
        interrupted=true
        resumePending=wantsPlayback
    }
    mutating func end(recommended:Bool)->Bool{
        guard interrupted else{return false}
        interrupted=false
        let resume=recommended && resumePending && wantsPlayback
        resumePending=false
        if !resume{wantsPlayback=false}
        return resume
    }
}
