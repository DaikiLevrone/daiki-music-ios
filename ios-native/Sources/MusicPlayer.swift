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
    @Published private(set) var notice:String?
    private var noticeTask:Task<Void,Never>?
    private var sourceRequest=UUID()
    private let allowMediaLibraryPrompt:Bool
    private func showNotice(_ message:String){
        notice=message;noticeTask?.cancel()
        noticeTask=Task{[weak self] in
            try? await Task.sleep(for:.seconds(4))
            if !Task.isCancelled{self?.notice=nil}
        }
    }
    func linkSource(_ track:MediaTrack,in items:[MediaTrack]?=nil){
        requestedContext=items;requestedSource=track
    }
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
    private var core=AeriQueueCore()
    private var lastSavedPosition:Double = -10
    private var resumePosition:Double?
    private var queueFile:URL {library.folder.appendingPathComponent("aeri-queue-state.json")}
    private func syncCore(){
        queue=core.entries.map(\.track);index=core.index ?? 0
        shuffle=core.shuffled
    }
    private func saveCore(){
        core.position=elapsed;core.repeatMode=repeatMode;core.autoplay=autoplay
        if let data=try? JSONEncoder().encode(core){try? data.write(to:queueFile,options:.atomic)}
    }
    private func restoreCore(){
        guard let data=try? Data(contentsOf:queueFile),let saved=try? JSONDecoder().decode(AeriQueueCore.self,from:data)else{return}
        core=saved;syncCore();repeatMode=core.repeatMode;autoplay=core.autoplay
        if let track=core.current?.track,let linked=library.resolvedTrack(track){
            current=linked;elapsed=core.position;duration=linked.duration ?? 0;resumePosition=core.position
        }
    }
    let library: MusicLibrary
    private var tick: Any?
    private var rate: NSKeyValueObservation?
    private var itemStatus: NSKeyValueObservation?
    private var end: NSObjectProtocol?
    private var interrupt: NSObjectProtocol?
    private var interruptionPolicy=PlaybackInterruptionPolicy()
    private var route: NSObjectProtocol?
    private var artworkTask: Task<Void,Never>?
    private var commandTargets: [(MPRemoteCommand,Any)] = []
    private var generation=UUID()
    private var counted=false
    private var scrubbing=false
    init(library: MusicLibrary,allowMediaLibraryPrompt:Bool=true){
        self.library=library;self.allowMediaLibraryPrompt=allowMediaLibraryPrompt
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
            let options=AVAudioSession.InterruptionOptions(rawValue:note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            Task{@MainActor in
                guard let raw,let type=AVAudioSession.InterruptionType(rawValue:raw)else{return}
                self?.handleAudioInterruption(type,recommended:options.contains(.shouldResume))
            }
        }
        route=NotificationCenter.default.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main){[weak self] note in
            let raw=note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task{@MainActor in if raw==AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue{self?.pause()}}
        }
        registerCommands()
        restoreCore()
    }
    #if DEBUG && targetEnvironment(simulator)
    func preview() { queue=library.local; current=queue.first; index=0; duration=214; elapsed=43; playing=false }
    #endif
    private func activateAudio() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback,mode:.default,options:[])
        try AVAudioSession.sharedInstance().setActive(true)
    }
    func play(_ track: MediaTrack, in items: [MediaTrack]?=nil){
        sourceRequest=UUID();let request=sourceRequest
        if library.resolvedTrack(track)==nil,allowMediaLibraryPrompt,library.canRequestDeviceLibrary {
            Task{[weak self] in
                guard let self else{return}
                await self.library.connectDeviceLibrary()
                guard self.sourceRequest==request else{return}
                self.playResolved(track,in:items)
            }
            return
        }
        playResolved(track,in:items)
    }
    private func playResolved(_ track:MediaTrack,in items:[MediaTrack]?){
        guard let playable=library.resolvedTrack(track),let url=library.audioURL(playable)else{
            showNotice("No se encontró audio autorizado para esta canción en tu biblioteca.");return
        }
        requestedSource=nil;requestedContext=nil
        if let items {
            // Keep catalog identities and playlist sequence, not only the available files.
            var tracks=items.map{library.resolvedTrack($0) ?? $0}
            if !tracks.contains(where:{$0.id==playable.id}){tracks.insert(playable,at:0)}
            guard core.start(tracks,at:tracks.firstIndex(where:{$0.id==playable.id}) ?? 0,shuffle:shuffle) else{showNotice("El motor no pudo iniciar la cola.");return}
        }else if let i=core.entries.firstIndex(where:{$0.track.id==playable.id}){_ = core.jump(i)}
        else{guard core.start([playable],at:0,shuffle:shuffle) else{showNotice("El motor no pudo iniciar la cola.");return}}
        syncCore();saveCore()
        load(playable,url:url);saveCore()
    }
    private func load(_ t:MediaTrack,url:URL){
        let startImmediately=interruptionPolicy.requestPlay()
        if startImmediately{
            do{try activateAudio()}catch{interruptionPolicy.cancel();self.error=error.localizedDescription;return}
        }
        generation=UUID();let g=generation
        resumePosition=nil;current=t;elapsed=0;duration=t.duration ?? 0;currentArtwork=library.deviceArtwork(t);counted=false;buffering=true
        let item=AVPlayerItem(url:url);item.preferredForwardBufferDuration=5
        itemStatus=item.observe(\.status,options:[.new]){[weak self] value,_ in
            let failed=value.status == .failed;let message=value.error?.localizedDescription
            Task{@MainActor in if let self,self.generation==g,failed{self.error=message ?? "No se pudo reproducir";self.buffering=false;self.pause()}}
        }
        engine.replaceCurrentItem(with:item);if startImmediately{engine.play()};stateChanged()
        artworkTask?.cancel()
        if currentArtwork==nil,let a=library.imageURL(t){
            artworkTask=Task{[weak self] in
                let data:Data?
                if a.isFileURL{data=try? Data(contentsOf:a)}else if a.scheme=="https"{data=try? await URLSession.shared.data(from:a).0}else{data=nil}
                guard !Task.isCancelled,let self,self.generation==g,let data,let image=UIImage(data:data)else{return}
                self.currentArtwork=image;self.publish()
            }
        }
    }
    private func suspendPlayback(){engine.pause();playing=false;buffering=false;saveCore();publish()}
    func pause(){interruptionPolicy.cancel();suspendPlayback()}
    func handleAudioInterruption(_ type:AVAudioSession.InterruptionType,recommended:Bool){
        switch type{
        case .began:
            interruptionPolicy.begin()
            suspendPlayback()
        case .ended:
            if interruptionPolicy.end(recommended:recommended){resume()}
        @unknown default:break
        }
    }
    func resume(){
        guard let current,interruptionPolicy.requestPlay() else{return}
        if engine.currentItem==nil,let url=library.audioURL(current){let offset=resumePosition ?? elapsed;load(current,url:url);if offset>0{engine.seek(to:CMTime(seconds:offset,preferredTimescale:600));elapsed=offset};saveCore();return}
        do{try activateAudio();engine.play();stateChanged()}catch{interruptionPolicy.cancel();self.error=error.localizedDescription}
    }
    func toggle(){playing ? pause():resume()}
    func beginScrub(){scrubbing=true}
    func scrubPreview(_ seconds:Double){elapsed=MusicMath.position(seconds,duration:duration)}
    func seek(_ seconds:Double) {
        let target=MusicMath.position(seconds,duration:duration);elapsed=target;scrubbing=false
        engine.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero){[weak self] _ in Task{@MainActor in self?.publish()}}
        saveCore();publish()
    }
    func rewindOrPrevious(){
        if elapsed>3{seek(0);return}
        if core.back(){syncCore();playCurrent()}else{seek(0)}
    }
    func next(){
        core.repeatMode=repeatMode
        let old=core
        for _ in 0..<core.entries.count{
            guard core.advance() else{break}
            if let t=core.current?.track, library.resolvedTrack(t) != nil{syncCore();playCurrent();return}
        }
        core=old;syncCore();pause()
    }
    private func playCurrent(){
        guard let entry=core.current else{return}
        guard let linked=library.resolvedTrack(entry.track),let url=library.audioURL(linked)else{
            error="Esta canciÃ³n no tiene audio autorizado.";return
        }
        load(linked,url:url);saveCore()
    }
    func jump(_ i:Int){
        guard core.entries.indices.contains(i)else{return}
        if library.resolvedTrack(core.entries[i].track)==nil{play(core.entries[i].track,in:queue);return}
        if core.jump(i){syncCore();playCurrent()}
    }
    func enqueue(_ t:MediaTrack,next:Bool=false){
        let linked=library.resolvedTrack(t) ?? t
        let start=core.add(linked,next:next);syncCore();saveCore()
        if start{playCurrent()}
    }
    func moveQueue(from:IndexSet,to:Int){core.move(from,to:to);syncCore();saveCore()}
    func removeQueue(_ offsets:IndexSet){core.remove(offsets);syncCore();saveCore()}
    func toggleShuffle(){core.toggleShuffle();syncCore();saveCore()}
    private func finished(){
        if repeatMode==1{seek(0);resume();return}
        if index+1<queue.count||repeatMode==2{next();return}
        if autoplay,let current,let candidate=library.autoplayCandidates().first(where:{$0.canPlay&&$0.id != current.id && !queue.contains($0)}){core.appendAutoplay(candidate);syncCore();next();return}
        pause()
    }
    private func update(_ t:CMTime){
        let d=engine.currentItem?.duration.seconds ?? 0
        if d.isFinite,d>0{duration=d}
        if !scrubbing,engine.currentItem != nil,t.seconds.isFinite{elapsed=AeriNative.clock(t.seconds,duration)}
        if !counted,playing,elapsed>=20,let current{counted=true;library.noteHeard(current)}
        if abs(elapsed-lastSavedPosition)>=10{lastSavedPosition=elapsed;saveCore()}
    }
    private func stateChanged(){playing=engine.timeControlStatus == .playing;buffering=engine.timeControlStatus == .waitingToPlayAtSpecifiedRate;if playing{core.confirmStarted();saveCore()};publish()}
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