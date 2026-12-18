# CHZZK Viewer for Android

A Flutter/Dart Android client for CHZZK channel search, native HLS playback, quality selection, live chat, and Naver-cookie authentication without routine DevTools copying.

> Initial source implementation. Builds and tests are delegated to GitHub Actions. Real-device Naver login, HLS rendition selection, and chat sending still require manual validation.

## Architecture

The application is entirely on-device. **No backend server, backend URL, API proxy, or Node.js process is required.**

```text
Flutter Android app
  ├─ Native Naver login WebView
  ├─ Dart CHZZK REST client ───────► api.chzzk.naver.com
  ├─ Dart chat-token client ───────► comm-api.game.naver.com/nng_main
  ├─ Direct chat WebSocket ────────► wss://kr-ss…chat.naver.com/chat
  └─ media_kit playback ───────────► CHZZK CDN HLS/LL-HLS URLs
```

CORS is a browser-enforced restriction and does not apply to Android's native HTTP, WebSocket, or media clients. The proxy guidance for browser users of `kimcore/chzzk` is therefore not used here.

The `server/` directory in older revisions is obsolete, is not referenced by the app, and is not built by CI.

## Project layout

```text
app/                    Flutter Android application
  android/              Native Android configuration
  lib/
    config/             Fixed CHZZK REST and WebSocket endpoints
    controllers/        Auth, live details, and direct-chat state machines
    models/             App DTOs and bounded chat history
    screens/            Home/watch and Naver login screens
    services/           Direct REST, native cookies, and CHZZK chat protocol
    widgets/            Player, search results, and chat UI
  test/                 Headless model/controller/protocol/widget tests
.github/workflows/      Android CI only
```

The old `../staticapp` PyScript project is only a reference and is not used by this application.

## On-device authentication

1. Android opens Naver's real login page in `flutter_inappwebview`.
2. The user completes login, CAPTCHA, and 2FA without application autofill or JavaScript injection.
3. The native cookie manager reads only `NID_AUT` and `NID_SES` after navigation.
4. Dart validates those cookies directly with `getUserStatus` on CHZZK.
5. Direct REST and chat calls use an owned, in-memory credential copy.
6. The WebView's app-private native cookie jar supports later restoration. Cookies are not duplicated into Flutter preferences, files, or `flutter_secure_storage`.
7. Sign-out and unrecoverable authentication failures clear both the in-memory copy and the WebView cookie jar.

NID cookies never leave the device for an application-owned backend. They are sent only as the Naver authentication cookie header on direct HTTPS requests to CHZZK/Naver endpoints.

## Session management

- **Silent refresh:** the app periodically (every 6 hours while open, plus a check ~3 seconds after login/restore) loads a first-party Naver page in a hidden `HeadlessInAppWebView` sharing the app's native cookie jar. If the underlying Naver SSO session is still alive, Naver re-issues/refreshes `NID_AUT`/`NID_SES` transparently. The app then revalidates the session with CHZZK; it never performs credential automation or CAPTCHA bypass.
- Naver has no documented NID cookie renewal endpoint; this is best-effort. Expiry is always handled reactively on HTTP 401 as before.
- **Favorites:** star any channel in search results or in the watch header. Favorites persist locally (SharedPreferences) and appear on the home screen before searching.
- **Back navigation:** while watching, Android's back button returns to the search/results view instead of exiting the app.

## Direct CHZZK behavior

- **Search:** `GET /service/v1/search/channels`
- **Live details:** `GET /service/v2/channels/:id/live-detail`
- **Live/chat-channel status:** `GET /polling/v2/channels/:id/live-status`
- **Naver user status:** `GET /nng_main/v1/user/getUserStatus`
- **Chat access:** `GET /nng_main/v1/chats/access-token`
- **Playback:** direct HTTPS media URL selected as LL-HLS first, then HLS
- **Chat:** direct CHZZK WebSocket with read/send handshakes, recent history, notices, ping/pong, and reconnects

Outgoing chat includes the required `extraToken` in its `extras` JSON string. The app waits for CHZZK's `13101` acknowledgement and reports rejection or timeout instead of treating a written WebSocket frame as confirmed delivery.

## Playback and watch UI

- **Picture-in-picture:** the player has a PiP button and also enters PiP when Android Home is pressed during active playback. Android 12+ uses `setAutoEnterEnabled`; Android 8–11 uses the native `onUserLeaveHint` fallback. PiP switches to a video-only layout while preserving the same player/controller. Native PiP play/pause actions and a centered resume button are available; the button hides after three seconds without touch. Resume always performs a deliberate stop-and-open, including when a frozen player still reports `playing == true`. Stall detection uses playback-position progress rather than requiring `buffering == true`. One automatic resume attempt is allowed per PiP entry, with later stalls requiring an explicit Resume action.
- **Background play:** the headphone button starts a native foreground `mediaPlayback` service and moves the app to the background. Non-PiP background/screen-off transitions use the same service. It holds a partial wake lock while active and stops when playback stops, the notification Stop action is used, or the task is removed.
- **Resilient playback:** actual player errors and a 15-second stall watchdog use bounded retries of 2, 4, 8, 16, and 30 seconds. The demuxer now uses `demuxer-lavf-o=reconnect=1,reconnect_on_network_error=1,reconnect_delay_max=5,seg_max_retry=3,max_reload=10` so transient segment/network failures are retried inside FFmpeg instead of dropping the stream. Only exhausted same-URL retries request a fresh signed URL. `reconnect_streamed=1` is intentionally not used. TCP/DNS log lines alone are not treated as fatal. `cache-secs=10`, `demuxer-readahead-secs=6`, `demuxer-max-bytes=150MiB`, `demuxer-max-back-bytes=192MiB`, and `network-timeout=10` keep the live edge low-latency while giving ~10 minutes of back-buffer.
- **PiP robustness:** PiP state is re-synced with the platform on app resume, so a stale Flutter PiP flag can never strand the UI on an empty black player screen; a resume affordance is always shown while paused/stalled/erroring in PiP and auto-hides after 3 seconds otherwise.
- **Guarded live controls:** play/pause, a custom buffered seek bar, horizontal seek gestures, and double-tap rewind/fast-forward are enabled. Seek targets are clamped to the cached back window and a one-second live-edge margin instead of requesting a network refresh. Built-in unguarded seek gestures are disabled. `--force-seekable=yes` is intentionally not used because it cannot repair DNS/TCP failures and is unsafe for some live sources.
- **Auto-hiding controls:** search, quality, recording, and other custom player overlays hide after three seconds without touch; the native media controls use the same timeout.
- **Reliable quality selection:** the app parses the HLS master playlist and opens the selected variant URL directly instead of assuming HLS renditions are ordinary decoder tracks. Auto mode uses the master playlist.
- **PiP settings:** the settings pane selects 360p, 480p, 720p, or Auto for PiP. **Auto is the default and performs no source reopen on entry**, avoiding a PiP transition rebuffer. Entering and leaving PiP never changes the active source or resolution, even when a fixed-quality setting is selected. A fixed option is applied only when explicitly changed while already in PiP; its previous source is restored on exit. Non-video UI and error banners are hidden while in PiP. Auto preserves the current source rather than claiming a custom bandwidth-adaptive algorithm. Recovery reopens are deferred until PiP exits so a small-window stall cannot refresh the cache unexpectedly.
- **Bounded playback cache:** an 8-second forward target, 64 MiB forward cap, 256 MiB back-buffer cap, 1-second rebuffer wait, and 2-second refill hysteresis are configured once through `NativePlayer`. The back buffer is RAM-resident and approximately ten minutes at typical bitrates; mpv caps bytes, not an exact duration.
- **Opt-in recording:** Record uses mpv `stream-record` for raw live capture in 10-minute chunks with no second download or re-encode. Save clip uses `dump-cache` to export up to the last 10 minutes from the existing cache, also without re-downloading or re-encoding. A large cache export may briefly pause playback. Output format is selected from the HLS TS/fMP4 probe and saved under the app-specific recordings directory. Recording is stopped before a source change to avoid broken output.
- **Persistent layouts:** one `GlobalKey` preserves the player across orientation, fullscreen, PiP, and responsive layout changes. Opening the keyboard hides video chrome with `Offstage` instead of disposing it.
- **Search while watching:** search results open in a modal sheet above the still-running player. Every watch layout now removes the fixed title/search bar; a transparent search icon floats over the video.

Android declares the `mediaPlayback` foreground-service type, wake lock, PiP support, and notification permission. Notification display and long screen-off behavior still need testing on the target Android version/OEM.

## GitHub Actions build

Push the **contents of this directory** to the root of a GitHub repository. The workflow is `.github/workflows/android.yml`.

For normal pushes and pull requests, Actions will:

- run `flutter analyze` and `flutter test`;
- bootstrap the standard Gradle wrapper using the same pinned Flutter SDK;
- build and upload `stream-viewer-debug-apk`.

The Flutter SDK is pinned to `3.35.7`. No local Android SDK, Gradle installation, Node installation, or backend deployment is needed.

There is **no `API_BASE_URL` variable**. Debug and release APKs both use the fixed public CHZZK/Naver HTTPS endpoints directly.

### Signed releases

Tag a commit as `v*` after configuring these repository secrets:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded release JKS |
| `ANDROID_KEY_ALIAS` | Key alias |
| `ANDROID_KEY_PASSWORD` | Key password |
| `ANDROID_STORE_PASSWORD` | Keystore password |

The release job builds a signed AAB and per-ABI signed APKs. Keystore files and `key.properties` are excluded by `.gitignore` and exist only on the CI runner. These are Android signing credentials—not backend credentials.

When these secrets are available, the debug job uses the **same signing key** as release builds. This lets debug and release APKs update one another in place. Debug and release artifacts also receive an increasing `versionCode` from `github.run_number` and share the same human-readable version name. Fork PRs without secrets still build, but their APKs warn that signature-compatible updates are not guaranteed.

APKs produced by the old workflow may have different signatures, so the first installation of a consistently signed APK over one of those old builds can still require a single uninstall. Later updates using this workflow should install normally without uninstalling.

Release workflows now fail early with a clear error if signing secrets are missing instead of uploading an unsigned, potentially uninstallable release APK. Before every APK upload, CI runs `apksigner verify --verbose` to confirm that the artifact is signed.

## Real-device validation checklist

Headless CI cannot verify Naver policy behavior or live media/chat behavior. Test at least one current physical Android device:

- [ ] Fresh Naver login, CAPTCHA, and 2FA in the embedded WebView
- [ ] Automatic NID cookie capture and direct CHZZK validation
- [ ] Manual cookie fallback on a device/WebView where native capture fails
- [ ] Search, offline channel handling, and direct HLS startup
- [ ] Auto/manual quality selection and fullscreen in portrait and landscape
- [ ] Fullscreen exit resumes without reopening the stream
- [ ] Home-button and in-app-button PiP entry/exit on the target Android versions
- [ ] Background audio for 10+ minutes with the screen off, including notification Stop
- [ ] Chat composer with the software keyboard open and no bottom overflow
- [ ] Search-sheet selection while the current stream continues playing
- [ ] Recovery after temporary DNS failure, TCP loss, and a 15+ second buffering stall
- [ ] Manual HLS quality changes, Auto mode, and 360p PiP entry/quality restoration
- [ ] In-place APK update with the same shared signing key and an increasing build number
- [ ] Anonymous chat receive, authenticated chat send, and restricted-channel behavior
- [ ] Send acknowledgement, rejection, and timeout handling
- [ ] Reconnection after screen lock, network switching, broadcast restart, and app restart
- [ ] Watch↔PiP and PiP↔watch transitions no longer clear the buffer or reopen the stream (video subtree stays mounted in the same tree position)
- [ ] Buffer remains filled across PiP enter/exit and screen-on/off transitions
- [ ] Silent session refresh after the scheduled check, and re-login after forced expiry
- [ ] Favorite toggle, favorites list on home, and back-button returns to search during playback
- [ ] Session-expiry re-login and sign-out/WebView cookie clearing

`media_kit` exposes native track selection, but HLS variant behavior must be confirmed on actual CHZZK streams. If it cannot select the desired renditions, keep the UI/models and replace only the player implementation with a Media3 platform-channel adapter.

## Security and maintenance notes

- This uses CHZZK's unofficial API and chat protocol directly in Dart; upstream behavior can change without notice.
- Official CHZZK OAuth is intentionally deferred until arbitrary-channel viewer chat is confirmed.
- Do not add Naver ID/password automation, CAPTCHA bypasses, request-header logging, or credential analytics.
- No real credentials belong in tests, GitHub Actions, fixtures, screenshots, or issue reports.
- The current UI refreshes live details manually. Chat reconnection retrieves the current chat channel before reconnecting.
