import AVFoundation
import Combine
import MediaPlayer
import UIKit
import Foundation

@MainActor final class MusicPlayer: ObservableObject {
    @Published private(set) var current: MediaTrack?
    @Published private(set) var queue: [MediaTrack] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var playing = false
    @Published private(set) var buffering = false
    @Published var autoplay = true
    @Published var repeatMode = 0
    @Published var shuffle = false
    @Published var error: String?
    @Published var requestedSource: MediaTrack?
    private var requestedContext: [MediaTrack]?
    func completeSource(_ linked: MediaTrack) {
        let context=requestedContext
        requestedSource=nil;requestedContext=nil
        play(linked,in:context)
    }
    func cancelSource() { requestedSource=nil;requestedContext=nil }
    @Published private(set) var currentArtwork: UIImage?
    private let engine=AVPlayer()
    let library: MusicLibrary
    private var tick: Any?
    private var rate: NSKeyValueObservation?
    private var itemStatus: NSKeyValueObservation?
    private var end: NSObjectProtocol?
    private var interrupt: NSObjectProtocol?
    private var route: NSObjectProtocol?
    private var artworkTask: Task<Void,Never>?
    private var commandTargets: [(MPRemoteCommand,Any)] = []
    private var generation=UUID()
    private var counted=false
    private var scrubbing=false
    init(library: MusicLibrary){
        self.library=library
        engine.allowsExternalPlayback=true
        engine.automaticallyWaitsToMinimizeStalling=true
        tick=engine.addPeriodicTimeObserver(forInterval:CMTime(seconds:0.10,preferredTimescale:600),queue:.main){[weak self] t in
            Task{@MainActor in self?.update(t)}
        }
        rate=engine.observe(\.timeControlStatus,options:[.new]){[weak self] _,_ in Task{@MainActor in self?.stateChanged()}}
        end=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:nil,queue:.main){[weak self] note in
            Task{@MainActor in guard let self,let item=note.object as? AVPlayerItem,item===self.engine.currentItem else{return};self.finished()}
        }
        interrupt=NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main){[weak self] note in
            let raw=note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task{@MainActor in if raw==AVAudioSession.InterruptionType.began.rawValue {self?.pause()} }
        }
        route=NotificationCenter.default.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main){[weak self] note in
            let raw=note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task{@MainActor in if raw==AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue{self?.pause()}}
        }
        registerCommands()
    }
    #if DEBUG && targetEnvironment(simulator)
    func preview() { queue=library.local; current=queue.first; index=0; duration=214; elapsed=43; playing=false }
    #endif
    private func activateAudio() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback,mode:.default,options:[])
        try AVAudioSession.sharedInstance().setActive(true)
    }
    func play(_ track: MediaTrack, in items: [MediaTrack]?=nil){
        guard let playable=library.resolvedTrack(track),let url=library.audioURL(playable) else {
            requestedContext=items;requestedSource=track;return
        }
        requestedSource=nil;requestedContext=nil
        if let items {queue=items.compactMap{library.resolvedTrack($0)};if !queue.contains(where:{$0.id==playable.id}){queue.insert(playable,at:0)}}
        else if !queue.contains(where:{$0.id==playable.id}){queue=[playable]}
        index=queue.firstIndex(where:{$0.id==playable.id}) ?? 0
        load(playable,url:url)
    }
    private func load(_ t:MediaTrack,url:URL){
        do{try activateAudio()}catch{self.error=error.localizedDescription;return}
        generation=UUID();let g=generation
        current=t;elapsed=0;duration=t.duration ?? 0;currentArtwork=nil;counted=false;buffering=true
        let item=AVPlayerItem(url:url);item.preferredForwardBufferDuration=5
        itemStatus=item.observe(\.status,options:[.new]){[weak self] value,_ in
            let failed=value.status == .failed;let message=value.error?.localizedDescription
            Task{@MainActor in if let self,self.generation==g,failed{self.error=message ?? "No se pudo reproducir";self.buffering=false;self.pause()}}
        }
        engine.replaceCurrentItem(with:item);engine.play();stateChanged()
        artworkTask?.cancel()
        if let a=library.imageURL(t){
            artworkTask=Task{[weak self] in
                let data:Data?
                if a.isFileURL{data=try? Data(contentsOf:a)}else if a.scheme=="https"{data=try? await URLSession.shared.data(from:a).0}else{data=nil}
                guard !Task.isCancelled,let self,self.generation==g,let data,let image=UIImage(data:data)else{return}
                self.currentArtwork=image;self.publish()
            }
        }
    }
    func pause(){engine.pause();playing=false;publish()}
    func resume(){guard current != nil else{return};do{try activateAudio();engine.play();stateChanged()}catch{self.error=error.localizedDescription}}
    func toggle(){playing ? pause():resume()}
    func beginScrub(){scrubbing=true}
    func scrubPreview(_ seconds:Double){elapsed=MusicMath.position(seconds,duration:duration)}
    func seek(_ seconds:Double) {
        let target=MusicMath.position(seconds,duration:duration);elapsed=target;scrubbing=false
        engine.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero){[weak self] _ in Task{@MainActor in self?.publish()}}
        publish()
    }
    func rewindOrPrevious(){if elapsed>3{seek(0)}else if index>0{jump(index-1)}else{seek(0)}}
    func next(){if index+1<queue.count{jump(index+1)}else if repeatMode==2,!queue.isEmpty{jump(0)}else{pause()}}
    func jump(_ i:Int){guard queue.indices.contains(i),let url=library.audioURL(queue[i])else{return};index=i;load(queue[i],url:url)}
    func enqueue(_ t:MediaTrack, next: Bool=false){guard let linked=library.resolvedTrack(t) else{return};if next{queue.insert(linked,at:min(index+1,queue.count))}else{queue.append(linked)}}
    func moveQueue(from:IndexSet,to:Int){
        let playingID=current?.id;let moving=from.sorted().map{queue[$0]};for i in from.sorted(by:>){queue.remove(at:i)}
        let target=max(0,min(queue.count,to-from.filter{$0<to}.count));queue.insert(contentsOf:moving,at:target)
        index=queue.firstIndex(where:{$0.id==playingID}) ?? 0
    }
    func removeQueue(_ offsets:IndexSet){let id=current?.id;for i in offsets.sorted(by:>) where queue.indices.contains(i)&&queue[i].id != id{queue.remove(at:i)};index=queue.firstIndex(where:{$0.id==id}) ?? 0}
    func toggleShuffle(){shuffle.toggle();if shuffle, index+1<queue.count{let items=queue[(index+1)...].shuffled();queue.replaceSubrange((index+1)...,with:items)}}
    private func finished(){
        if repeatMode==1{seek(0);resume();return}
        if index+1<queue.count||repeatMode==2{next();return}
        if autoplay,let current,let candidate=library.autoplayCandidates().first(where:{$0.canPlay&&$0.id != current.id && !queue.contains($0)}){queue.append(candidate);next();return}
        pause()
    }
    private func update(_ t:CMTime){
        let d=engine.currentItem?.duration.seconds ?? 0
        if d.isFinite,d>0{duration=d}
        if !scrubbing,t.seconds.isFinite{elapsed=max(0,t.seconds)}
        if !counted,playing,elapsed>=20,let current{counted=true;library.noteHeard(current)}
    }
    private func stateChanged(){playing=engine.timeControlStatus == .playing;buffering=engine.timeControlStatus == .waitingToPlayAtSpecifiedRate;publish()}
    private func publish(){
        guard let t=current else{MPNowPlayingInfoCenter.default().nowPlayingInfo=nil;return}
        var info:[String:Any]=[
            MPMediaItemPropertyTitle:t.title,MPMediaItemPropertyArtist:t.artist,
            MPMediaItemPropertyAlbumTitle:t.album,MPNowPlayingInfoPropertyElapsedPlaybackTime:elapsed,
            MPNowPlayingInfoPropertyPlaybackRate:playing ? 1.0:0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate:1.0,
            MPNowPlayingInfoPropertyMediaType:MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyExternalContentIdentifier:t.id
        ]
        if duration>0{info[MPMediaItemPropertyPlaybackDuration]=duration}
        if let image=currentArtwork{info[MPMediaItemPropertyArtwork]=MPMediaItemArtwork(boundsSize:image.size){_ in image}}
        MPNowPlayingInfoCenter.default().nowPlayingInfo=info
        MPNowPlayingInfoCenter.default().playbackState=playing ? .playing:.paused
        let c=MPRemoteCommandCenter.shared();c.nextTrackCommand.isEnabled=index+1<queue.count||repeatMode==2;c.previousTrackCommand.isEnabled=true
    }
    private func registerCommands(){
        let c=MPRemoteCommandCenter.shared()
        func add(_ command:MPRemoteCommand,_ action:@escaping @MainActor (MusicPlayer)->Void){
            command.isEnabled=true;let target=command.addTarget{[weak self] _ in
                guard let self else{return .commandFailed}
                Task{@MainActor in action(self)};return .success
            };commandTargets.append((command,target))
        }
        add(c.playCommand){$0.resume()};add(c.pauseCommand){$0.pause()};add(c.togglePlayPauseCommand){$0.toggle()}
        add(c.nextTrackCommand){$0.next()};add(c.previousTrackCommand){$0.rewindOrPrevious()}
        c.changePlaybackPositionCommand.isEnabled=true
        let target=c.changePlaybackPositionCommand.addTarget{[weak self] event in
            guard let self,let e=event as? MPChangePlaybackPositionCommandEvent else{return .commandFailed}
            let pos=e.positionTime;Task{@MainActor in self.seek(pos)};return .success
        };commandTargets.append((c.changePlaybackPositionCommand,target))
    }
}