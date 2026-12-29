
import XCTest
@testable import DaikiMusic
final class TVFeedTests:XCTestCase {
    func fixture(_ status:String="ok",revision:String="opaque-1")->[String:Any]{
        ["t":"home_metadata","n":1,"status":status,"revision":revision,
         "shelves":[["title":"For you fixture","kind":"songs","rows":4,"items":[["title":"Synthetic label","artist":"Test","album":"Local album"]]]]]
    }
    func testOptInAndScope(){
        var f=TVFeedSession()
        f.receive(fixture(),now:Date())
        XCTAssertTrue(f.shelves.isEmpty)
        f.setEnabled(true);f.receive(fixture(),now:Date())
        XCTAssertEqual(f.shelves.first?.items.first?.title,"Synthetic label")
        f.invalidate();XCTAssertTrue(f.shelves.isEmpty)
        f.setEnabled(false);f.receive(fixture(),now:Date());XCTAssertTrue(f.shelves.isEmpty)
    }
    func testStatusesAndLifetime(){
        var f=TVFeedSession();f.setEnabled(true)
        let now=Date();f.receive(fixture(),now:now);XCTAssertFalse(f.shelves.isEmpty)
        f.expire(now:now.addingTimeInterval(61));XCTAssertTrue(f.shelves.isEmpty)
        f.receive(fixture(),now:now);f.receive(fixture("logged_out"),now:now)
        XCTAssertTrue(f.shelves.isEmpty);XCTAssertEqual(f.status,"logged_out")
        f.receive(fixture(),now:now);f.receive(fixture("unavailable"),now:now)
        XCTAssertTrue(f.shelves.isEmpty)
    }
    func testUnexpectedMediaFieldsRejected(){
        var f=TVFeedSession();f.setEnabled(true)
        var bad=fixture();bad["shelves"]=[["title":"Fixture","kind":"songs","rows":4,"items":[["title":"Synthetic","artist":"Test","album":"","url":"https://invalid.example"]]]]
        f.receive(bad,now:Date());XCTAssertTrue(f.shelves.isEmpty)
    }
}
