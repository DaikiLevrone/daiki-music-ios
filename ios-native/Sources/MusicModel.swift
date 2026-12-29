import Foundation
import AVFoundation
import Combine
import MediaPlayer
import UIKit
import MusicKit

enum TrackSource: String, Codable, Hashable { case file, authorizedURL, deviceLibrary, appleLibrary, youtubeMetadata }
struct MediaTrack: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var artist: String
    var album: String = ""
    var duration: Double? = nil
    var artwork: URL? = nil
    var artworkFile: String? = nil
    var source: TrackSource
    var fileName: String? = nil
    var streamURL: URL? = nil
    var externalURL: URL? = nil
    var devicePersistentID: UInt64? = nil
    var appleLibraryID: String? = nil
    var searchableText: String { "\(title) \(artist) \(album)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) }
    var canPlay: Bool { source == .appleLibrary ? appleLibraryID != nil : (source == .deviceLibrary ? devicePersistentID != nil : source != .youtubeMetadata && (fileName != nil || streamURL?.scheme == "https")) }
}
struct MusicPlaylist: Identifiable, Codable, Hashable {
    var id: String; var name: String; var tracks: [MediaTrack]
}
struct WordCue: Identifiable, Codable, Hashable { var start: Double; var text: String; var id: Double { start } }
struct LyricCue: Identifiable, Codable, Hashable {
    var start: Double; var text: String; var words: [WordCue] = []
    var id: Double { start }
}
enum TimedLyrics {
    static func stamp(_ text: String) -> Double? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]), m >= 0, s >= 0, s < 60 else { return nil }
        return m * 60 + s
    }
    static func parse(_ lrc: String) -> [LyricCue] {
        var cues: [LyricCue] = []
        for raw in lrc.components(separatedBy: .newlines) {
            var line = raw[...]; var stamps: [Double] = []
            while line.first == "[", let end = line.firstIndex(of: "]") {
                if let at = stamp(String(line[line.index(after: line.startIndex)..<end])) { stamps.append(at) }
                line = line[line.index(after: end)...]
            }
            var words: [WordCue] = []; var plain = ""; var tail = line
            while let open = tail.firstIndex(of: "<"), let end = tail[open...].firstIndex(of: ">") {
                plain += tail[..<open]
                guard let t = stamp(String(tail[tail.index(after: open)..<end])) else { tail = tail[tail.index(after: end)...]; continue }
                let after = tail[tail.index(after: end)...]
                let next = after.firstIndex(of: "<") ?? after.endIndex
                let text = String(after[..<next]); plain += text
                if !text.isEmpty { words.append(WordCue(start: t, text: text)) }
                tail = after[next...]
            }
            plain += tail
            for start in stamps { cues.append(LyricCue(start: start, text: plain.trimmingCharacters(in: .whitespaces), words: words)) }
        }
        var seen = Set<Double>()
        return cues.sorted { $0.start < $1.start }.filter { seen.insert($0.start).inserted && !$0.text.isEmpty }
    }
    static func active(_ cues: [LyricCue], _ time: Double) -> Int? {
        var lo = 0, hi = cues.count
        while lo < hi { let mid = (lo + hi) / 2; if cues[mid].start <= time { lo = mid + 1 } else { hi = mid } }
        return lo == 0 ? nil : lo - 1
    }
}
enum MusicMath {
    static func position(_ value: Double, duration: Double) -> Double { min(max(value.isFinite ? value : 0, 0), duration.isFinite ? max(0, duration) : 0) }
    static func rotate<T>(_ values: [T], day: Int, heard: Int) -> [T] {
        guard !values.isEmpty else { return [] }
        let n = ((day % values.count) + (heard % values.count) + values.count) % values.count
        return Array(values[n...]) + Array(values[..<n])
    }
}
@MainActor final class MusicLibrary: ObservableObject {
    @Published private(set) var local: [MediaTrack] = [] {didSet{sourceIndex=nil;sourceByID=nil}}
    @Published private(set) var deviceTracks: [MediaTrack] = [] {didSet{sourceIndex=nil;sourceByID=nil}}
    @Published private(set) var deviceAudioStatus = "Biblioteca del iPhone no conectada"
    @Published private(set) var appleLibraryTracks:[MediaTrack]=[] {didSet{sourceIndex=nil;sourceByID=nil}}
    @Published private(set) var appleLibraryStatus="Biblioteca Apple Music sin conectar"
    @Published private(set) var appleLibraryConnecting=false
    @Published private(set) var appleLibraryConnected=false
    private var appleLibrarySongs:[String:Song]=[:]
    private var appleLibraryGeneration=UUID()
    private let appleOptInKey="DaikiMusic.officialAppleLocalLibrary"
    // Explicit opt-in is independent of the Google metadata account.
    // Never query the external Apple Music catalog or retrieve audio URLs.
    func connectAppleLibrary() async {
        guard !appleLibraryConnecting else{return}
        let status=await MusicAuthorization.request()
        guard status == .authorized else{
            appleLibraryStatus="Permiso de biblioteca Apple Music no concedido."
            return
        }
        UserDefaults.standard.set(true,forKey:appleOptInKey)
        await refreshAppleLibrary()
    }
    func restoreAppleLibrary() async {
        guard UserDefaults.standard.bool(forKey:appleOptInKey) else{return}
        guard MusicAuthorization.currentStatus == .authorized else {
            appleLibraryStatus="La autorización de Apple Music ya no está disponible."
            return
        }
        await refreshAppleLibrary()
    }
    func disconnectAppleLibrary(){
        appleLibraryGeneration=UUID();appleLibraryConnecting=false;appleLibraryConnected=false
        appleLibrarySongs=[:];appleLibraryTracks=[]
        UserDefaults.standard.removeObject(forKey:appleOptInKey)
        appleLibraryStatus="Biblioteca Apple Music sin conectar"
    }
    private func refreshAppleLibrary() async {
        guard !appleLibraryConnecting,MusicAuthorization.currentStatus == .authorized else{return}
        appleLibraryGeneration=UUID();let g=appleLibraryGeneration
        appleLibraryConnecting=true
        defer{if g==appleLibraryGeneration{appleLibraryConnecting=false}}
        appleLibraryStatus="Comprobando el servicio oficial de Apple Music…"
        do {
            let subscription=try await MusicSubscription.current
            guard g==appleLibraryGeneration else{return}
            guard subscription.canPlayCatalogContent else{
                appleLibrarySongs=[:];appleLibraryTracks=[];appleLibraryConnected=false
                appleLibraryStatus="No hay una suscripción Apple Music activa que habilite el reproductor oficial."
                return
            }
            var request=MusicLibraryRequest<Song>()
            request.includeOnlyDownloadedContent=true
            request.limit=100
            var page=try await request.response().items
            var songs:[String:Song]=[:];var tracks:[MediaTrack]=[]
            while true {
                guard g==appleLibraryGeneration,MusicAuthorization.currentStatus == .authorized else{return}
                for song in page {
                    // The downloaded-only library request is the sole source of Song values.
                    guard song.playParameters != nil else{continue}
                    let id=song.id.rawValue
                    guard songs[id]==nil else{continue}
                    songs[id]=song
                    tracks.append(MediaTrack(id:"apple-library:"+id,title:song.title,artist:song.artistName,
                      album:song.albumTitle ?? "",duration:song.duration,source:.appleLibrary,appleLibraryID:id))
                }
                if !page.hasNextBatch{break}
                guard let next=try await page.nextBatch(limit:100)else{break}
                page=next
            }
            guard g==appleLibraryGeneration else{return}
            appleLibrarySongs=songs;appleLibraryTracks=tracks;appleLibraryConnected=true
            appleLibraryStatus=tracks.isEmpty ? "Biblioteca conectada; no hay canciones descargadas reproducibles." : "\(tracks.count) canciones descargadas de Apple Music disponibles."
        } catch {
            guard g==appleLibraryGeneration else{return}
            appleLibrarySongs=[:];appleLibraryTracks=[];appleLibraryConnected=false
            appleLibraryStatus="MusicKit no disponible. Se requiere activar su App Service para el identificador real firmado en el portal de Apple Developer; no se ha verificado con la cuenta de firma gratuita."
        }
    }
    func appleSong(_ t:MediaTrack)->Song? {
        guard t.source == .appleLibrary,appleLibraryConnected,MusicAuthorization.currentStatus == .authorized,
            let id=t.appleLibraryID else{return nil}
        return appleLibrarySongs[id]
    }
    // Revalidate the selected native queue against downloaded library items at playback
    // time, since the user can remove downloads after the initial connection.
    func verifiedDownloadedAppleSongs(_ songs:[Song]) async throws -> [Song] {
        guard appleLibraryConnected,MusicAuthorization.currentStatus == .authorized,!songs.isEmpty else{return []}
        var request=MusicLibraryRequest<Song>()
        request.includeOnlyDownloadedContent=true
        request.filter(matching:\.id,memberOf:songs.map(\.id))
        request.limit=songs.count
        let response=try await request.response()
        guard appleLibraryConnected,MusicAuthorization.currentStatus == .authorized else{return []}
        let available=Dictionary(uniqueKeysWithValues:response.items.filter{$0.playParameters != nil}.map{($0.id,$0)})
        // Queue order is preserved; stop at first missing item rather than sourcing
        // a cloud item or substituting unrelated catalog content.
        return Array(songs.prefix(while:{available[$0.id] != nil})).compactMap{available[$0.id]}
    }
    func hasPlayableSource(_ t:MediaTrack)->Bool {
        t.source == .appleLibrary ? appleSong(t) != nil : audioURL(t) != nil
    }
    private var sourceIndex:[String:[MediaTrack]]?
    private var sourceByID:[String:MediaTrack]?
    private func ensureSourceIndex(){
        if sourceIndex==nil{
            let tracks=localAudio+appleLibraryTracks
            sourceIndex=Dictionary(grouping:tracks,by:LocalAudioResolver.key)
            var ids:[String:MediaTrack]=[:]
            for t in tracks where ids[t.id]==nil {ids[t.id]=t}
            sourceByID=ids
        }
    }
    private var deviceItems: [UInt64: MPMediaItem] = [:]
    private var deviceURLs: [UInt64: URL] = [:]
    var localAudio: [MediaTrack] { local + deviceTracks }
    var canRequestDeviceLibrary:Bool { MPMediaLibrary.authorizationStatus() == .notDetermined }
    func connectDeviceLibrary() async {
        let status=MPMediaLibrary.authorizationStatus()
        if status == .notDetermined {
            _ = await withCheckedContinuation { (c:CheckedContinuation<MPMediaLibraryAuthorizationStatus,Never>) in
                MPMediaLibrary.requestAuthorization { c.resume(returning:$0) }
            }
        }
        refreshDeviceLibrary()
    }
    func refreshDeviceLibrary() {
        guard MPMediaLibrary.authorizationStatus() == .authorized else {
            deviceTracks=[];deviceItems=[:];deviceURLs=[:]
            deviceAudioStatus="Sin permiso para acceder a la biblioteca local del iPhone"
            return
        }
        var items:[UInt64:MPMediaItem]=[:];var urls:[UInt64:URL]=[:];var tracks:[MediaTrack]=[]
        for item in MPMediaQuery.songs().items ?? [] {
            guard !item.isCloudItem,!item.hasProtectedAsset,let url=item.assetURL,
                  url.isFileURL || url.scheme == "ipod-library",
                  let title=item.title,!title.isEmpty else {continue}
            let id=item.persistentID
            guard items[id]==nil else{continue}
            items[id]=item;urls[id]=url
            tracks.append(MediaTrack(id:"device:"+String(id),title:title,artist:item.artist ?? "",album:item.albumTitle ?? "",
                                     duration:item.playbackDuration,source:.deviceLibrary,devicePersistentID:id))
        }
        deviceItems=items;deviceURLs=urls;deviceTracks=tracks
        deviceAudioStatus=tracks.isEmpty ? "No se encontraron archivos de audio locales compatibles" : "\(tracks.count) canciones locales disponibles"
    }
    func deviceArtwork(_ t:MediaTrack,side:CGFloat=500)->UIImage? {
        guard MPMediaLibrary.authorizationStatus() == .authorized,let id=t.devicePersistentID else{return nil}
        return deviceItems[id]?.artwork?.image(at:CGSize(width:side,height:side))
    }
    @Published private(set) var playlists: [MusicPlaylist] = []
    @Published private(set) var favorites: Set<String> = []
    @Published private(set) var history: [String] = []
    @Published private(set) var lyrics: [String: [LyricCue]] = [:]
    @Published var accountName: String = ""
    @Published var error: String?
    private struct Persisted: Codable { var tracks: [MediaTrack]; var favorites: Set<String>; var history: [String]; var lyrics: [String: [LyricCue]] }
    let folder: URL
    init(folder overrideFolder:URL?=nil) {
        folder = overrideFolder ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("DaikiLibrary", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: folder.appendingPathComponent("library.json")), let m = try? JSONDecoder().decode(Persisted.self, from: data) {
            local=m.tracks; favorites=m.favorites; history=m.history; lyrics=m.lyrics
        }
        if let data=try? Data(contentsOf:folder.appendingPathComponent("authorized-home-metadata.json")),
           let shelves=try? JSONDecoder().decode([OriginalShelf].self,from:data){originalHome=shelves}
        if MPMediaLibrary.authorizationStatus() == .authorized {refreshDeviceLibrary()}
    }
    func save() {
        let p = Persisted(tracks: local, favorites: favorites, history: history, lyrics: lyrics)
        do { try JSONEncoder().encode(p).write(to: folder.appendingPathComponent("library.json"), options: .atomic) } catch { self.error = error.localizedDescription }
    }
    func replaceAccount(name: String, lists: [MusicPlaylist]) { accountName=name; playlists=lists }
    func clearAccount() { accountName=""; playlists=[]; originalHome=[]; try? FileManager.default.removeItem(at:folder.appendingPathComponent("authorized-home-metadata.json")) }
    var all: [MediaTrack] {
        var seen = Set<String>(); return (localAudio + appleLibraryTracks + playlists.flatMap(\.tracks)).filter { seen.insert($0.id).inserted }
    }
    func recentTracks() -> [MediaTrack] { let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id,$0) }); return history.compactMap { byID[$0] } }
    @Published private(set) var originalHome: [OriginalShelf] = []
    func importOriginalHome(_ url: URL) {
        let scoped=url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data=try Data(contentsOf:url)
            let shelves=try OriginalHome.decode(data)
            originalHome=shelves
            // Persist only decoded metadata; the raw file and any unneeded fields are never copied.
            try JSONEncoder().encode(shelves).write(to:folder.appendingPathComponent("authorized-home-metadata.json"),options:.atomic)
        } catch { self.error="No se pudo leer un feed autenticado original de Aeri." }
    }
    func autoplayCandidates() -> [MediaTrack] {
        let ordered=originalHome.flatMap(\.tracks)
        return ordered.compactMap { item in all.first { $0.id == item.id && $0.canPlay } }
    }
    #if DEBUG && targetEnvironment(simulator)
    func preview() {
        let names=["Luz de invierno","Horizonte de cristal","Brisa del sur","Cielo de cobre","Mar en silencio","Luna de papel"]
        local=names.enumerated().map { i,name in MediaTrack(id:"preview-\(i)",title:name,artist:["Studio Norte","Línea Azul","Marea Solar"][i%3],album:"Colección de prueba",duration:214,source:.file,fileName:"preview.wav") }
        originalHome=[OriginalShelf(id:0,title:"Para ti · datos de prueba",tracks:Array(local.prefix(4))),OriginalShelf(id:1,title:"Novedades · datos de prueba",tracks:Array(local.suffix(4))),OriginalShelf(id:2,title:"Radio · datos de prueba",tracks:Array(local.prefix(3)))]
        playlists=[MusicPlaylist(id:"preview-list",name:"Mi colección de prueba",tracks:local)]
        favorites=[local[0].id];history=local.map(\.id)
        lyrics[local[0].id]=[LyricCue(start:0,text:"En el borde de la tarde"),LyricCue(start:12,text:"Se dibuja un camino de luz"),LyricCue(start:35,text:"Un cielo nuevo nos espera",words:[WordCue(start:35,text:"Un cielo "),WordCue(start:42,text:"nuevo "),WordCue(start:48,text:"nos espera")]),LyricCue(start:65,text:"Y el viento guarda la calma")]
    }
    #endif
    var catalog:[MediaTrack]{
        var seen=Set<String>()
        return (all+originalHome.flatMap(\.tracks)).filter{seen.insert($0.id).inserted}
    }
    func search(_ q: String) -> [MediaTrack] {
        let words = q.folding(options:[.caseInsensitive,.diacriticInsensitive], locale: .current).split(whereSeparator: \.isWhitespace)
        return catalog.filter { t in words.allSatisfy { t.searchableText.contains($0) } }
    }
    func noteHeard(_ t: MediaTrack) { if history.first == t.id { return }; history.removeAll { $0 == t.id }; history.insert(t.id, at:0); history=Array(history.prefix(200)); save() }
    func toggleFavorite(_ t: MediaTrack) { if favorites.remove(t.id) == nil { favorites.insert(t.id) }; save() }
    func addAuthorizedURL(title:String,artist:String,url:URL) {
        guard Self.isDirectAudioURL(url),!title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{error="Introduce un nombre y una URL HTTPS de audio autorizada.";return}
        local.insert(MediaTrack(id:UUID().uuidString,title:title,artist:artist.isEmpty ? "Audio de tu biblioteca":artist,source:.authorizedURL,streamURL:url),at:0);save()
    }
    func importAudio(_ input: URL) async {
        let scoped = input.startAccessingSecurityScopedResource(); defer { if scoped { input.stopAccessingSecurityScopedResource() } }
        let id=UUID().uuidString
        let name=id+"."+(input.pathExtension.isEmpty ? "m4a" : input.pathExtension)
        let target=folder.appendingPathComponent(name)
        do {
            try FileManager.default.copyItem(at:input,to:target)
            let asset=AVURLAsset(url:target)
            let duration = try await asset.load(.duration).seconds
            let metadata = try await asset.load(.commonMetadata)
            var title=input.deletingPathExtension().lastPathComponent, artist="Artista desconocido", album="", art: String?=nil
            for m in metadata {
                if m.commonKey == .commonKeyTitle, let val=try? await m.load(.stringValue), !val.isEmpty { title=val }
                if m.commonKey == .commonKeyArtist, let val=try? await m.load(.stringValue), !val.isEmpty { artist=val }
                if m.commonKey == .commonKeyAlbumName, let val=try? await m.load(.stringValue) { album=val }
                if m.commonKey == .commonKeyArtwork, let data=try? await m.load(.dataValue) { let f=id+".art"; try? data.write(to:folder.appendingPathComponent(f)); art=f }
            }
            local.insert(MediaTrack(id:id,title:title,artist:artist,album:album,duration:duration.isFinite ? duration : nil,artworkFile:art,source:.file,fileName:name),at:0);save()
        } catch { try? FileManager.default.removeItem(at:target); self.error=error.localizedDescription }
    }
    func importLyrics(_ url: URL, for track: MediaTrack) {
        let scoped=url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { let lrc=try String(contentsOf:url,encoding:.utf8); let cues=TimedLyrics.parse(lrc); if cues.isEmpty { error="El archivo no contiene marcas de tiempo LRC.";return }; lyrics[track.id]=cues;save() } catch { self.error=error.localizedDescription }
    }
    func resolvedTrack(_ track: MediaTrack) -> MediaTrack? {
        ensureSourceIndex()
        if let saved=sourceByID?[track.id],saved.canPlay,hasPlayableSource(saved){return saved}
        if track.canPlay && hasPlayableSource(track) { return track }
        let candidates=sourceIndex?[LocalAudioResolver.key(track)] ?? []
        let localMatches=candidates.filter{$0.source != .appleLibrary}
        let appleMatches=candidates.filter{$0.source == .appleLibrary}
        guard let match=LocalAudioResolver.match(track,in:localMatches,available:{self.hasPlayableSource($0)})
            ?? (localMatches.isEmpty ? LocalAudioResolver.match(track,in:appleMatches,available:{self.hasPlayableSource($0)}) : nil) else{return nil}
        var linked=track;linked.source=match.source;linked.fileName=match.fileName;linked.streamURL=match.streamURL
        linked.devicePersistentID=match.devicePersistentID;linked.artworkFile=match.artworkFile;linked.appleLibraryID=match.appleLibraryID
        linked.duration=match.duration ?? track.duration
        return linked
    }
    func importAuthorizedSelection(_ urls:[URL]) async {
        let allowed:Set<String>=["mp3","m4a","aac","wav","aiff","aif","flac","caf","alac","mp4"]
        for url in urls {
            let isDir=(try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true
            if !isDir {await importAudio(url);continue}
            let scoped=url.startAccessingSecurityScopedResource()
            defer{if scoped{url.stopAccessingSecurityScopedResource()}}
            if let enumerator=FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]){
                for case let f as URL in enumerator where allowed.contains(f.pathExtension.lowercased()) {
                    guard (try? f.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{continue}
                    await importAudio(f)
                }
            }
        }
    }
    static func isDirectAudioURL(_ url:URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host=url.host?.lowercased(), !host.isEmpty,
              url.user == nil,url.password == nil else{return false}
        return !["youtube.com","youtu.be","googlevideo.com"].contains(where:{host == $0 || host.hasSuffix("."+$0)})
    }
    @discardableResult
    func attachAuthorizedURL(_ url: URL, to track: MediaTrack) -> MediaTrack? {
        guard Self.isDirectAudioURL(url) else {
            error = "Introduce una URL HTTPS de audio que tengas autorización para reproducir."; return nil
        }
        var linked=track
        linked.source = .authorizedURL; linked.streamURL = url; linked.fileName = nil; linked.devicePersistentID=nil
        local.removeAll { $0.id == linked.id }; local.insert(linked, at:0); save()
        return linked
    }
    func attachAudio(_ input: URL, to track: MediaTrack) async -> MediaTrack? {
        let scoped=input.startAccessingSecurityScopedResource(); defer { if scoped { input.stopAccessingSecurityScopedResource() } }
        let file=UUID().uuidString+"."+(input.pathExtension.isEmpty ? "m4a" : input.pathExtension)
        let target=folder.appendingPathComponent(file)
        do {
            try FileManager.default.copyItem(at:input,to:target)
            let asset=AVURLAsset(url:target)
            guard try await asset.load(.isPlayable), !(try await asset.loadTracks(withMediaType:.audio)).isEmpty else {
                try? FileManager.default.removeItem(at:target);error="El archivo no es un audio compatible.";return nil
            }
            let duration=try await asset.load(.duration).seconds
            var linked=track;linked.source = .file;linked.fileName = file;linked.streamURL=nil;linked.devicePersistentID=nil
            linked.duration=duration.isFinite ? duration : nil
            local.removeAll { $0.id == linked.id };local.insert(linked,at:0);save()
            return linked
        } catch { try? FileManager.default.removeItem(at:target);self.error=error.localizedDescription;return nil }
    }
    func audioURL(_ t: MediaTrack) -> URL? {
        guard t.canPlay,t.source != .appleLibrary else { return nil }
        if t.source == .deviceLibrary {
            guard MPMediaLibrary.authorizationStatus() == .authorized,let id=t.devicePersistentID else{return nil}
            return deviceURLs[id]
        }
        if let f=t.fileName, !f.contains("/"), !f.contains("..") { let url=folder.appendingPathComponent(f); return FileManager.default.fileExists(atPath:url.path) ? url : nil }
        return t.streamURL.flatMap{Self.isDirectAudioURL($0) ? $0 : nil}
    }
    func imageURL(_ t: MediaTrack) -> URL? { if let f=t.artworkFile,!f.contains("/"),!f.contains(".."){return folder.appendingPathComponent(f)}; return t.artwork }
}
