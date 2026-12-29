import XCTest
@testable import DaikiMusic
final class LocalAudioResolverTests:XCTestCase {
    func testMatchesAuthorizedDeviceLibraryWithoutPrompt() throws {
        let c=MediaTrack(id:"catalog-1",title:"Synthetic Track (Official Video)",artist:"Studio Norte - Topic",duration:150,source:.youtubeMetadata)
        let local=MediaTrack(id:"device:42",title:"Synthetic Track",artist:"Studio Norte",duration:149,source:.deviceLibrary,devicePersistentID:42)
        XCTAssertEqual(LocalAudioResolver.match(c,in:[local],available:{_ in true}),local)
        XCTAssertNil(LocalAudioResolver.match(c,in:[local],available:{_ in false}))
    }
    func testAmbiguousOrDifferentRecordingNeverMatches() {
        let c=MediaTrack(id:"catalog",title:"Synthetic Track",artist:"Studio Norte",duration:150,source:.youtubeMetadata)
        let a=MediaTrack(id:"device:1",title:"Synthetic Track",artist:"Studio Norte",duration:150,source:.deviceLibrary,devicePersistentID:1)
        let b=MediaTrack(id:"device:2",title:"Synthetic Track",artist:"Studio Norte",duration:150,source:.deviceLibrary,devicePersistentID:2)
        XCTAssertNil(LocalAudioResolver.match(c,in:[a,b],available:{_ in true}))
        var remix=a;remix.title="Synthetic Track (Remix)"
        XCTAssertNil(LocalAudioResolver.match(c,in:[remix],available:{_ in true}))
        var longer=a;longer.duration=170
        XCTAssertNil(LocalAudioResolver.match(c,in:[longer],available:{_ in true}))
    }
    func testAppleLibraryCandidateRequiresExactIdentityAndAvailability(){
        let catalog=MediaTrack(id:"catalog",title:"Synthetic",artist:"Test",duration:120,source:.youtubeMetadata)
        let item=MediaTrack(id:"apple-library:p1",title:"Synthetic",artist:"Test",duration:120,source:.appleLibrary,appleLibraryID:"p1")
        XCTAssertEqual(LocalAudioResolver.match(catalog,in:[item],available:{_ in true}),item)
        XCTAssertNil(LocalAudioResolver.match(catalog,in:[item],available:{_ in false}))
        var absent=item;absent.appleLibraryID=nil
        XCTAssertFalse(absent.canPlay)
        var wrong=item;wrong.artist="Different artist"
        XCTAssertNil(LocalAudioResolver.match(catalog,in:[wrong],available:{_ in true}))
    }
    @MainActor func testAppleLibraryItemIsNeverExposedAsURL(){
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let library=MusicLibrary(folder:dir)
        let item=MediaTrack(id:"apple-library:p1",title:"Synthetic",artist:"Test",source:.appleLibrary,streamURL:URL(string:"https://example.invalid/asset"),appleLibraryID:"p1")
        XCTAssertNil(library.audioURL(item))
        XCTAssertNil(library.appleSong(item))
    }
    func testMetadataOnlyIsNeverPlayable(){
        let t=MediaTrack(id:"catalog",title:"Example",artist:"Test",source:.youtubeMetadata)
        XCTAssertFalse(t.canPlay)
        XCTAssertNil(LocalAudioResolver.match(t,in:[t],available:{_ in true}))
    }
}
