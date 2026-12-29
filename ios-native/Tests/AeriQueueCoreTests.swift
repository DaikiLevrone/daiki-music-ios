
import XCTest
import AVFoundation
@testable import DaikiMusic
final class AeriQueueCoreTests:XCTestCase {
    func track(_ id:String)->MediaTrack {MediaTrack(id:id,title:id,artist:"Test fixture",source:.youtubeMetadata)}
    func testOriginalQueueUpNextFIFOAndPlayNext() throws {
        var q=AeriQueueCore()
        q.start([track("a"),track("b"),track("c")],at:0,shuffle:false)
        XCTAssertFalse(q.add(track("x"),next:false))
        XCTAssertFalse(q.add(track("y"),next:false))
        XCTAssertFalse(q.add(track("z"),next:true))
        XCTAssertEqual(q.entries.map(\.track.id),["a","z","x","y","b","c"])
        XCTAssertTrue(q.advance())
        XCTAssertEqual(q.current?.track.id,"z")
    }
    func testDuplicateTrackKeepsItsOwnQueueIdentity() throws {
        var q=AeriQueueCore();q.start([track("a"),track("b"),track("a")],at:2,shuffle:false)
        let token=q.current?.token
        q.remove(IndexSet(integer:0))
        XCTAssertEqual(q.current?.token,token)
        XCTAssertEqual(q.index,1)
    }
    func testShuffleRestoresOriginalOrderAndCurrent() throws {
        var q=AeriQueueCore();q.start(["a","b","c","d"].map(track),at:1,shuffle:false)
        let ids=q.entries.map(\.token);let current=q.current?.token
        q.toggleShuffle();XCTAssertEqual(q.current?.token,current)
        q.toggleShuffle();XCTAssertEqual(q.entries.map(\.token),ids)
        XCTAssertEqual(q.current?.token,current)
    }
    func testRepeatAndResumePersistence() throws {
        var q=AeriQueueCore();q.start([track("a"),track("b")],at:1,shuffle:false)
        XCTAssertFalse(q.advance());q.repeatMode=2;XCTAssertTrue(q.advance())
        q.position=42
        let decoded=try JSONDecoder().decode(AeriQueueCore.self,from:JSONEncoder().encode(q))
        XCTAssertEqual(decoded.position,42);XCTAssertEqual(decoded.current?.track.id,"a")
    }

    @MainActor func testNativeAuthorizedLocalAudioClock() async throws {
        let input=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".caf")
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:input);try? FileManager.default.removeItem(at:dir)}
        let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:24000,channels:1))
        let buffer=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:192000))
        buffer.frameLength=192000
        buffer.floatChannelData?[0].initialize(repeating:0,count:Int(buffer.frameLength))
        do {let f=try AVAudioFile(forWriting:input,settings:format.settings);try f.write(from:buffer)}
        let library=MusicLibrary(folder:dir)
        await library.importAudio(input)
        let track=try XCTUnwrap(library.local.first)
        XCTAssertEqual(track.source,.file)
        let player=MusicPlayer(library:library)
        player.play(track)
        for _ in 0..<30 where player.elapsed<0.2 {try await Task.sleep(nanoseconds:100_000_000)}
        XCTAssertEqual(player.current?.id,track.id)
        XCTAssertGreaterThan(player.elapsed,0.1,"AVPlayer clock must progress for authorized local PCM")
        player.pause()
    }
}
