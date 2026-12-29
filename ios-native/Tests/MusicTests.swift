import XCTest
@testable import DaikiMusic
final class MusicTests: XCTestCase {
    func testTimeClamp(){
        XCTAssertEqual(MusicMath.position(130,duration:100),100)
        XCTAssertEqual(MusicMath.position(-1,duration:100),0)
        XCTAssertEqual(MusicMath.position(.nan,duration:100),0)
    }
    func testTimedLyrics() {
        // Original synthetic test cue, no copyrighted lyrics.
        let cues=TimedLyrics.parse("[00:03.50]<00:03.50>Hello <00:04.00>world\n[00:10.00]Test phrase")
        XCTAssertEqual(cues.count,2)
        XCTAssertEqual(cues.first?.start,3.5)
        XCTAssertEqual(cues.first?.words.count,2)
        XCTAssertNil(TimedLyrics.active(cues,3.1))
        XCTAssertEqual(TimedLyrics.active(cues,4.0),0)
        XCTAssertEqual(TimedLyrics.active(cues,12.0),1)
    }
    func testNoFabricatedTimes(){
        XCTAssertEqual(TimedLyrics.parse("Text without time").count,0)
    }
    func testDynamicMix(){
        let pool=[1,2,3,4,5]
        XCTAssertNotEqual(MusicMath.rotate(pool,day:10,heard:0),MusicMath.rotate(pool,day:11,heard:0))
        XCTAssertEqual(Set(MusicMath.rotate(pool,day:10,heard:5)),Set(pool))
    }
    func testOriginalFeedPreservesShelfTypeAndOrder() throws {
        let data=Data("""
        {"logged_in":true,"shelves":[{"title":"Original first","kind":{"Songs":{"rows":3,"tracks":[{"id":"example-1","title":"Synthetic One","artists":[{"name":"Example"}]}]}}},{"title":"Original second","kind":{"Cards":[{"title":"Synthetic Album","target":{"Album":"example-album"}}]}}]}
        """.utf8)
        let shelves=try OriginalHome.decode(data)
        XCTAssertEqual(shelves.map(\.title),["Original first","Original second"])
        XCTAssertTrue(shelves[0].songGrid)
        XCTAssertEqual(shelves[0].rowCount,3)
        XCTAssertFalse(shelves[1].songGrid)
        XCTAssertFalse(shelves[0].tracks[0].canPlay)
        let persisted=try JSONEncoder().encode(shelves)
        let restored=try JSONDecoder().decode([OriginalShelf].self,from:persisted)
        XCTAssertEqual(restored.map(\.title),shelves.map(\.title))
    }
    func testUnauthorizedMetadataCannotPlay(){
        let track=MediaTrack(id:"yt:test",title:"Example",artist:"Example Artist",source:.youtubeMetadata,externalURL:URL(string:"https://music.youtube.com/"))
        XCTAssertFalse(track.canPlay)
    }

    @MainActor func testAuthorizedSourcePreservesCatalogIdentity() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let library=MusicLibrary(folder:dir)
        let track=MediaTrack(id:"yt:synthetic",title:"Example",artist:"Example Artist",source:.youtubeMetadata,externalURL:URL(string:"https://music.youtube.com/watch?v=synthetic"))
        XCTAssertNil(library.resolvedTrack(track))
        XCTAssertNil(library.attachAuthorizedURL(URL(string:"https://music.youtube.com/watch?v=synthetic")!,to:track))
        let linked=try XCTUnwrap(library.attachAuthorizedURL(URL(string:"https://example.invalid/authorized-audio.m4a")!,to:track))
        XCTAssertEqual(linked.id,track.id)
        XCTAssertEqual(linked.title,track.title)
        XCTAssertEqual(library.resolvedTrack(track),linked)
        XCTAssertEqual(MusicLibrary(folder:dir).resolvedTrack(track),linked)
        XCTAssertFalse(MusicLibrary.isDirectAudioURL(URL(string:"https://media.googlevideo.com/file")!))
    }

    @MainActor func testMissingSourceStaysInsideNativePlayer() {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let library=MusicLibrary(folder:dir)
        let player=MusicPlayer(library:library,allowMediaLibraryPrompt:false)
        let metadata=MediaTrack(id:"yt:example",title:"Example",artist:"Example artist",source:.youtubeMetadata)
        player.play(metadata)
        XCTAssertNil(player.current)
        XCTAssertNil(player.requestedSource)
        XCTAssertNotNil(player.notice)
        player.linkSource(metadata)
        XCTAssertEqual(player.requestedSource,metadata)
        player.cancelSource()
        XCTAssertNil(player.requestedSource)
    }
}
