# Raef TV

A kid-friendly video app (Flutter) that looks and feels like a familiar video app, but only ever shows videos from channels a parent has approved.

## What it does

- **Home**: a recommended feed built from the newest uploads of approved channels, nudged toward the channels your kid watches most, with channel filter chips.
- **Shorts**: a swipe-up vertical player for short videos from approved channels.
- **Search**: results are limited to approved channels (both the cached catalog and live YouTube search, filtered).
- **Saved for offline**: every video watched with internet is saved to the phone in the background. Next time it plays from the phone, not the internet.
- **Offline mode**: with no internet (or when the parent turns on Offline mode), Home, Shorts and Search only show saved videos.
- **Parent settings** (lock icon, PIN protected): add channels by link, @handle or any video link from the channel; remove channels; turn saving on or off; force offline mode; see storage used and delete saved videos; change the PIN.

No API key is needed. Channel pages and streams are read with [`youtube_explode_dart`](https://pub.dev/packages/youtube_explode_dart) plus a small channel-page parser in `lib/services/youtube_service.dart`. If YouTube changes its pages, the parser or the library may need an update.

> **Note:** Saving YouTube videos to a device outside of YouTube Premium is against YouTube's Terms of Service. This app is meant for private family use; the parent can turn saving off in Parent settings.

## Run on Android

```
flutter pub get
flutter run            # with a phone connected (USB debugging on)
flutter build apk      # build/app/outputs/flutter-apk/app-release.apk
```

Videos are saved at 360p (the best single-file quality YouTube offers), roughly 3 MB per minute.

## Web version (GitHub Pages)

Every push to `main` builds the web version and publishes it to the `gh-pages` branch (see `.github/workflows/pages.yml`).

The web version is a **preview of the interface only**. Browsers block websites from reading YouTube's pages and video streams (CORS), so loading channels, playing videos and saving for offline only work in the phone app.

## Code map

- `lib/app_state.dart`: approved channels, catalog, recommendations, search, history, downloads, offline logic, PIN.
- `lib/services/youtube_service.dart`: channel lookup, channel video/Shorts listing, filtered search, stream lookup.
- `lib/services/download_service.dart`: saves videos and thumbnails to app storage.
- `lib/screens/`: Home, Shorts, Watch, Search, Saved, Parent settings.
- `lib/widgets/`: player (plays from phone when saved), video cards, logo.
