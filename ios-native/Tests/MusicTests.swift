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
    func testUnauthorizedMetadataCannotPlay(){
        let track=MediaTrack(id:"yt:test",title:"Example",artist:"Example Artist",source:.youtubeMetadata,externalURL:URL(string:"https://music.youtube.com/"))
        XCTAssertFalse(track.canPlay)
    }
}
