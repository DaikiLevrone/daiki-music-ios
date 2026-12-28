# Daiki Music for iOS

Native SwiftUI iPhone/iPad port. Unlike a WebView wrapper, playback, the queue, search, time controls and audio session live in Swift. The project retains the open-source Daiki TV lineage and the same note/logo; Windows and tvOS are independent and unchanged.

Upstream reference: https://github.com/DaikiLevrone/aeri-tvos/tree/63eb5deaea5bb9a946fe664e623b042864bd81f3 (GPL-3.0). The Swift implementation adapts the tvOS account-only recommendation layout, native search, timed-lyrics representation and playback behavior, while using AVPlayer (as requested for iOS). The upstream repository is pinned as a Git submodule for provenance. It is not linked into the app as a Rust playback library. 

The official Google API supplies authorized playlist metadata. It does not expose the native YouTube Music personalized feed or direct audio playback; the app does not bypass protected content access. Native playback requires local user files or authorized HTTPS audio. Google iOS client registration and physical iPhone verification are necessary before release.

No Apple/Google account credentials or pairing files are committed. Build and validation workflow produces a single unsigned device IPA. Signing and installation are handled separately.
