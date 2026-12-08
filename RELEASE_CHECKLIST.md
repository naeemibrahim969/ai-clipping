# Clipcraft Android release checklist

## Implemented in the current MVP

- Android only, Flutter + Riverpod.
- On-device transcription and rendering; the original source remains in its selected location.
- App-private clip library with preview, rename, delete, recreate, storage cleanup, Gallery export, and share sheet actions.
- AppLovin MAX integration for banner, rewarded, interstitial, and app-open formats.
- Ads do not block selection, editing, rendering, or saving. Reward unlocks follow the 5 free + 2 optional batches of 5 limit.
- Local ad configuration is read from `.env`; `.env` is ignored by Git and `.env.example` is the template. The app asset is packaged in the APK, so SDK and ad-unit values are client identifiers, not secrets.

## Before any store or production release

- Fill `.env` with the Android AppLovin SDK key and the four ad-unit IDs from the same MAX app. For development, set the ad units to test mode in MAX and supply the emulator/device advertising ID in `APPLOVIN_TEST_DEVICE_ID` if required by the account setup. `APPLOVIN_TEST_MODE=true` enables verbose SDK logging; it does not by itself turn a production ad unit into a test ad.
- Confirm that the Android application ID in Gradle (`com.fog.myclipcraft.makingshortclips`) matches the package name registered in MAX.
- Run rewarded, banner, interstitial, and app-open placements with test inventory. Verify failed loads, dismissed rewarded ads, consent choices, full-screen cooldowns, and returning after a long absence. Live ad delivery has not been verified in this workspace because no real IDs were provided.
- Install on physical Android devices across supported Android versions. Check document-provider URI persistence, resume after picker/share UI, gallery insertion, playback, caption/crop output on rotated videos, storage exhaustion, cancel/restart, and app-private data behavior after uninstall.
- Review the final privacy policy and Play Data safety answers against the selected MAX mediation partners and SDK behavior. Add the final policy URL and any regional CMP requirements before enabling production ads.
- Review notices/licenses for Whisper.cpp/model assets, Media3, AppLovin mediation adapters, and all transitive packages. The current debug build is not a signed store release.
- Create and protect a production signing key; build and install a signed Android App Bundle; complete Play listing, screenshots, content rating, target API, and policy declarations.

## Current local ad keys

See `.env.example`. Leave any placement blank to disable that ad format; leave the SDK key blank to disable MAX entirely.
