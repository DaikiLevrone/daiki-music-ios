
import XCTest
import AVFoundation
@testable import DaikiMusic

final class PlaybackInterruptionTests:XCTestCase {
    func testOnlyRequestedPlaybackResumesAfterRecommendation() {
        var p=PlaybackInterruptionPolicy()
        XCTAssertTrue(p.requestPlay())
        p.begin()
        XCTAssertTrue(p.interrupted)
        XCTAssertTrue(p.end(recommended:true))
        XCTAssertFalse(p.interrupted)
        XCTAssertFalse(p.end(recommended:true))
    }
    func testNoRecommendationOrUserPauseClearsAutomaticResume() {
        var p=PlaybackInterruptionPolicy()
        _=p.requestPlay();p.begin();p.cancel()
        XCTAssertFalse(p.end(recommended:true))
        _=p.requestPlay();p.begin()
        XCTAssertFalse(p.end(recommended:false))
        p.begin();XCTAssertFalse(p.end(recommended:true))
    }
    func testDuplicateBeginAndDeferredPlay() {
        var p=PlaybackInterruptionPolicy()
        _=p.requestPlay();p.begin();p.begin()
        XCTAssertTrue(p.end(recommended:true))
        p.cancel();p.begin()
        XCTAssertFalse(p.requestPlay())
        XCTAssertTrue(p.end(recommended:true))
    }
    @MainActor func testLocalPlaybackResumesOnlyWhenRecommended() async throws {
        let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:base)}
        let file=base.appendingPathComponent("test-tone.caf")
        let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:24000,channels:1))
        let buf=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:480000));buf.frameLength=480000
        for i in 0..<Int(buf.frameLength){buf.floatChannelData?[0][i]=Float(sin(2*Double.pi*440*Double(i)/24000)*0.03)}
        do{let writer=try AVAudioFile(forWriting:file,settings:format.settings);try writer.write(from:buf)}
        let library=MusicLibrary(folder:base.appendingPathComponent("library",isDirectory:true))
        await library.importAudio(file)
        let track=try XCTUnwrap(library.local.first)
        let player=MusicPlayer(library:library,allowMediaLibraryPrompt:false)
        player.play(track)
        for _ in 0..<40 where player.elapsed<0.2{try await Task.sleep(nanoseconds:100_000_000)}
        XCTAssertGreaterThan(player.elapsed,0.1)
        player.handleAudioInterruption(.began,recommended:false)
        try await Task.sleep(nanoseconds:200_000_000)
        let paused=player.elapsed
        try await Task.sleep(nanoseconds:300_000_000)
        XCTAssertEqual(player.elapsed,paused,accuracy:0.15)
        player.handleAudioInterruption(.ended,recommended:true)
        for _ in 0..<30 where player.elapsed<paused+0.2{try await Task.sleep(nanoseconds:100_000_000)}
        XCTAssertGreaterThan(player.elapsed,paused+0.1)
        player.handleAudioInterruption(.began,recommended:false);player.pause()
        player.handleAudioInterruption(.ended,recommended:true)
        try await Task.sleep(nanoseconds:200_000_000)
        let canceled=player.elapsed
        try await Task.sleep(nanoseconds:300_000_000)
        XCTAssertEqual(player.elapsed,canceled,accuracy:0.15)
        XCTAssertFalse(player.playing)
    }

    @MainActor func testLocalQueueAdvancesToDistinctSyntheticAudio() async throws {
        let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:base)}
        let library=MusicLibrary(folder:base.appendingPathComponent("library",isDirectory:true))
        let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:24000,channels:1))
        for (name,frequency) in [("test-A",440.0),("test-B",660.0)]{
            let file=base.appendingPathComponent(name+".caf")
            let buf=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:144000));buf.frameLength=144000
            for i in 0..<Int(buf.frameLength){buf.floatChannelData?[0][i]=Float(sin(2*Double.pi*frequency*Double(i)/24000)*0.03)}
            do{let writer=try AVAudioFile(forWriting:file,settings:format.settings);try writer.write(from:buf)}
            await library.importAudio(file)
        }
        XCTAssertEqual(library.local.count,2)
        let first=try XCTUnwrap(library.local.first),second=try XCTUnwrap(library.local.last)
        XCTAssertNotEqual(first.id,second.id)
        let player=MusicPlayer(library:library,allowMediaLibraryPrompt:false)
        player.play(first,in:[first,second])
        for _ in 0..<30 where player.elapsed<0.2{try await Task.sleep(nanoseconds:100_000_000)}
        XCTAssertEqual(player.current?.id,first.id);XCTAssertGreaterThan(player.elapsed,0.1)
        player.next()
        for _ in 0..<30 where player.elapsed<0.2{try await Task.sleep(nanoseconds:100_000_000)}
        XCTAssertEqual(player.current?.id,second.id);XCTAssertEqual(player.index,1)
        XCTAssertGreaterThan(player.elapsed,0.1)
        XCTAssertLessThan(player.elapsed,4.0)
        player.pause()
    }
}
