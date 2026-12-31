# NAT Player

A native **Jellyfin + Seerr (Jellyseerr / Overseerr)** media player built in Flutter for **iOS** and **Fire TV / Firestick (Fire OS)**.

## Features
- **Jellyfin Native Client**: Browse libraries, Hero spotlight, Continue Watching (long-press / menu to remove), Next Up, Recently Added, Watchlist (Favorites), and full TV Season/Episode browsing.
- **Direct Play with `libmpv` (`media_kit`)**: Plays MKV, HEVC, Dolby/AC3/DTS, and ASS/PGS subtitles natively with minimal server transcoding, plus HLS transcode fallback.
- **Intro Skipper / Media Segments**: Automatically detects intro/credits segments via Jellyfin's MediaSegments API or the Intro Skipper plugin and shows a **Skip Intro / Skip Credits** button.
- **Quality Badges & Ratings**: Displays 4K, HDR, DV, Atmos, 5.1/7.1 badges and ratings on posters and detail views.
- **Integrated Seerr Discovery & Requests**: Browse Trending, Popular Movies, Popular TV, and Upcoming titles; request movies or individual TV seasons (including 4K) directly to Sonarr & Radarr in the background; track request status and jump straight into Jellyfin once available.
- **Unified Search**: Search your Jellyfin library and Seerr catalog from a single screen.
- **Adaptive iOS + Fire TV UI**: Bottom navigation bar & touch gestures on iOS; 10-foot left navigation rail, focus-highlighted cards, Quick Connect login, and D-pad / media-key player controls on Firestick.

## Build & Install

### Firestick (Fire OS / Android)
```bash
flutter pub get
flutter build apk --release
```
Sideload `build/app/outputs/flutter-apk/app-release.apk` to your Firestick via ADB:
```bash
adb connect <FIRESTICK_IP>:5555
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

### iOS (Requires macOS + Xcode)
```bash
flutter pub get
open ios/Runner.xcworkspace
```
Select your development team (free Apple ID for 7-day testing, or Apple Developer account for TestFlight / App Store) and run on your iPhone/iPad.
