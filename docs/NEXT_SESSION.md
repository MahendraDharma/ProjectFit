# Next session

State at the end of the last session, and what to pick up.

## Ground rules
- Work on `main`. Push the designated session branch and `main` together.
- **Commits are authored by the repository owner only**
  (`Mahendra Dharma Putra <65089209+MahendraDharma@users.noreply.github.com>`), with no
  co-author or session trailers. The same applies to PR bodies and GitHub comments.
- The owner writes in Indonesian; reply in Indonesian.
- Standing permissions (skill search via deep-skill-finder, reading GitHub sources, scientific
  papers) are in the root `CLAUDE.md`; use them without asking again.
- Personal health exports never go in the repository (`.gitignore` covers them). The owner's
  OpenStrap export lived only in the previous session's scratchpad, so ask for it again if a
  task needs real data.

## State
- CI (`test.yml`) is green on `main`. Superseded runs are cancelled only on PRs.
- Tests: protocol 672, analytics 824, app 6178 (`flutter test`, Flutter 3.41.6), all green on
  2026-11-03 before v0.21.0. App on 2026-12-08 (Mac, full run, 32 min): +6317 ~26 -3: the owner's
  `ios_ask_plist_test` plus the two load-sensitive `lowres_validation_test` cases below.
- DB schema v62 (v60: the parallel Garmin lane tables; v61: `archive_upload` for Personal Server
  Mode; v62: WHOOP 4 `skin_temp_cand` from u16@72, see below), `kAlgoVersion` 115,
  `kGarminLaneVersion` 1. Garmin phase C (WHOOP / Garmin / average display choice) added no
  schema. Parity status is in `docs/WHOOP_PARITY.md`.
- WHOOP 4.0 v25 records are decoded (`parseV25Waveform`). They carry one optical channel, so
  they do not unlock SpO₂ or skin temperature.
- README and `docs/IOS_SIDELOAD.md` are written for beginners, in Indonesian. They cover
  Tutorial A (iPhone only: SideInstaller → SideStore), B (Sideloadly) and C (Mac + Xcode), plus
  a troubleshooting table keyed by error message.

## Upstream port (2026-12-08)
Fixes and selected features from OpenStrap, cherry-picked one commit at a time, each step
analyzed and tested before its commit (not pushed). Every upstream commit taken is listed,
by repository and hash, in `docs/UPSTREAM_PORTS.md`; licenses are in `NOTICE.md`.
`kProtocolPin` / `kAnalyticsPin` stay at the import bases (89080bc / 77fe373): these are
cherry-picks, not re-pins.

- Algo versions: 113 → 114 (WHOOP 4 skin temperature from the v24 record's u16@72 instead
  of @68; `kGen4TempCutover` = 114 keeps @68 nights out of the new baseline) → 115 (the
  October analytics batch up to 3a7ca34 plus the December fixes: steady median resting HR
  for strain, saved sessions and the live gauge; 5x-basal energy ceiling; HR-fallback hole;
  low-HR RMSSD gate second look; anomaly run carry across short gaps; luteal 60-day cap).
  Freeze goldens were regenerated deliberately at each bump; the commit messages explain
  every changed field.
- Schema: v62 only (`skin_temp_cand`; drops the stale gen4 skinTempRaw coverage). Steps 5-9
  needed none (WHOOP re-import tombstones live in preferences, like upstream).
- Garmin lane: runs the same `deriveDayBundle` with its own lane history, so it inherits the
  steady-RHR fix with no lane code change; its stale key includes `kAlgoVersion`, so
  `kGarminLaneVersion` stays 1.
- Protocol: gen4 alarm echo guard, FIT hardening, r10/hello/battery robustness, v24 status
  decoder, event 32 wear-detect decoder (decoder only, not acted on yet).
  `giveUpTruncatedFrames` stays off for gen4.
- BLE: history-drain stall, phone-clock grace, alarm hardening (edge Gen4 batch); the
  night-optics hold needed no code (pinned by a test).
- Health: HealthKit sleep replace stops after yesterday's after-noon wake; workouts and
  measurements deleted in the health app are dropped on the next read (an empty read deletes
  nothing); "Delete everything" takes the derive latch first and stops with nothing deleted
  if a pass will not finish in 120 s; a coach reply in flight during a reset is not saved
  back; coach journal logging merges; journal "add field" keeps unsaved edits; the workout
  Live Activity goes stale after 60 s without a push.
- WHOOP CSV re-import: export times read in the row's own zone (60a20528, a prerequisite);
  edits, private flag and deletions survive a re-import; zone-moved workouts are moved, not
  duplicated.
- Connect IQ: samples outside 2020-01-01 .. now+1 h are dropped (`ciqTsPlausible`).
- P3 features: band firmware row on the band details page (gen5 HELLO; gen4 shows
  "Unavailable"); provisional sleep on Home while the night settles (greyed, "Finishing up";
  provisional RHR/HRV keys are served but not drawn yet); "Buzz again if I fall back asleep"
  alarm option (off by default). New strings in all 8 locales.
- Rebrand slip fixed: upstream issue refs that read `MahendraDharma/Project-Fit#265` / `#160`
  are `OpenStrap/edge` issues again.

Skipped, and why:
- edge dafd09e3: upstream's own algo-version renumbering.
- edge 84fc9f23: our import path reports no per-day failures, so there is nothing to fix.
- edge 2ba2a08d (firmware for every wearable): needs `sensor_firmware.dart` and Coros/Garmin
  link changes we do not carry. Upstream's WHOOP firmware warning card is not in our tree
  either, so the firmware shows only on the band details page.
- e74472e0's calories-row clear (we still file the WHOOP daily total as `calories`;
  upstream f061ade5 moved it to `calories_total`, not ported) and b55ec8c7's journal-export
  encoding note (needs upstream's not-UTF-8 detection).
- Home provisional sleep: upstream's stage arcs and note-row slot (our ring card differs).
- 68ef04c7: our no-night Apple clear still sweeps the calendar day (upstream's
  `noNightCleanupRange` is an earlier change we have not taken).

Open for the owner:
- Whether to take upstream f061ade5 (WHOOP daily total as `calories_total`) and the
  no-night `noNightCleanupRange`; both would make the skipped halves above apply.
- Whether to draw the provisional resting HR / HRV on Home.
- The local stash `step2 attempt1 (stacked conflicts)` is a discarded first attempt at step 2
  and can be dropped.

Tests after the port: app full `flutter test` +6422 ~26 -1 (only the owner's uncommitted Info.plist breaks `ios_ask_plist_test`; `lowres_validation_test` passed in this run), `packages/protocol` +719 ~4, `packages/analytics` +993 ~6 with `TZ=UTC`.
`packages/analytics`: `sleep_test.dart` "segmentSleep single-source segmentation" (a)(b)(d)
fail in a non-UTC local zone, already at the import base 77fe373; run it with `TZ=UTC`.

## iPhone release
- Latest release: **v0.27.0** (2026-11-11): Hevy-style share cards for gym and calisthenics
  (Workout / Muscles / Best sets designs), sticker text colour, Indonesian summary and share copy.
- Previous: v0.26.0 (2026-11-11): share to Instagram (named Share button, transparent sticker,
  direct story button once a Facebook App ID is set).
- **The repository was renamed to `MahendraDharma/ProjectFit`** (no hyphen) around 2026-11-11.
  Git push and the GitHub MCP tools still reach it under the old name; `gh api` through the
  session proxy does not (it follows GitHub's redirect to a numeric-ID path, which the proxy
  refuses), so dispatch and read runs with `mcp__github__actions_run_trigger` /
  `mcp__github__actions_list`. The website and `apps.json` URLs still say `Project-Fit` until
  the owner confirms the rename.
  v0.25.0 (2026-11-04): 36 more exercises, Body Battery recalibrated, alarm
  rings until the double tap (AlarmKit / Android full-screen, 520 Hz tone), fit program.
  v0.24.0 (2026-11-04): alarm "try it now", phone tone Normal/Super loud,
  band Normal/Super strong (iOS build needed three attempts: GitHub macOS capacity).
  v0.23.0 (2026-11-03): coach quick answers (no setup), alarm from the +
  sheet that buzzes until a double tap, optional phone tone, install-expiry warning.
  v0.22.0: redesign B through Activity, Health, Profile,
  settings and onboarding (mochi greets and pairs with you), the mochi on Home, the sync as a
  pull-down pop-up. Each release carries `ProjectFit.ipa`,
  `ProjectFit.apk` (release key, checked) and `apps.json`. v0.18.0 Home sentence case; v0.19.0
  Sleep hero + all-caps strings to sentence case; v0.20.0 mochi + nudges; v0.21.0 Activity,
  Health, sync pop-up.
  - Fixed download link: `releases/latest/download/ProjectFit.ipa`.
  - SideStore/AltStore source: `releases/latest/download/apps.json`.
- To cut a release, run **Actions → ios-sideload → Run workflow** with `release_tag`, either
  from the UI or with the MCP `actions_run_trigger` tool. Pushing a `v*` tag also works, but
  this session's git proxy refuses tag pushes (403).

## The app runs on the owner's iPhone (Tutorial C)
Installed with Xcode and a free Personal Team (team ID in the owner's gitignored
`app/ios/Config/Signing.xcconfig`) on iOS 27.0.1. Renewal every 7 days is
`cd ~/Project-Fit/app && git pull && flutter run --release` on the owner's Mac. Sideloadly and
AltServer fail on Apple's October 2026 login block (`-80045`); see `docs/IOS_SIDELOAD.md`.

## Test flakiness to watch
- `adapters/miband234_test.dart` "cancelling the session…" failed once under a loaded full run: its
  wait was a 400 × 5 ms spin count (a 2 s wall budget). Now a 20 s wall-clock deadline. The other
  adapter tests' `_drive` helpers (miband234, miscale, ultrahuman, oura, garmin) use the same
  spin-count shape and then swallow a 2 s timeout; none has failed yet, but a loaded run that
  overshoots would return partial results. Same fix if one ever does.

- `lowres_validation_test` "subject 0: the 1 Hz reference" hit its 4-minute timeout in the
  2026-12-08 full run on the Mac, and "every low-res method sits inside the band…" then failed on
  the missing subject (colmi/sleep_window/hr_5min MAE 30.48 vs band 30). The file passes alone
  (37/37, 10.5 min) and passed in the previous full run; no derivation code changed. If it
  recurs, the per-subject timeout needs headroom (or the band test should skip a subject whose
  reference did not finish rather than fail on the band).

## Android and website (2026-11-01)
- `android-release.yml` builds the APK (ubuntu, Flutter 3.41.6) and attaches `ProjectFit.apk` to a
  release tag. It signs with the release key from secrets `ANDROID_KEYSTORE_BASE64`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`projectfit`), `ANDROID_KEY_PASSWORD`. The key
  was generated in the 2026-11-01 session and handed to the owner; it is NOT in the repository.
  Without the secrets it builds a debug-signed `ProjectFit-test.apk`. The secrets are set (the
  password secrets hold the whole SECRETS.txt; the workflow picks each field out by name).
  v0.16.0 carries a release-signed `ProjectFit.apk`; certificate SHA-256
  `E9:23:9D:F2:FE:AE:1A:4B:1A:96:88:C3:DA:3B:6B:BB:08:EC:B9:62:14:14:74:99:56:96:12:1D:04:E0:92:1A`
  (checked from the APK's v2 signing block). A stale `ProjectFit-test.apk` is still attached to
  v0.16.0; this session type cannot delete release assets.
- Website: four languages (English at `/`, `/id/`, `/ja/`, `/zh/`) generated by
  `python3 tools/site/build.py` (template + translations in that file; commit the output).
  Animations are CSS/vanilla JS only, all inside `prefers-reduced-motion: no-preference`; content
  shows without JS. Built with the html-landing-page / epic-design / internationalization skills.
  `site/` is deployed by `pages.yml` to
  <https://mahendradharma.github.io/Project-Fit/>. Needs Settings → Pages → Source: GitHub Actions
  once; the first deploy failed with "Get Pages site failed" because Pages was off.
- Card images in `site/img/` are rendered from the app gallery (id locale, dark) with a throwaway
  widget test; re-render them when the cards change.

## Logo (2026-11-01)
The owner picked option B, "P.": a geometric lowercase p (stem + round bowl) with a green dot,
white on `#111315`, no glow or gradient. Source SVG geometry is in the splash `_Mark` painter
(`lib/ui2/onboarding/splash.dart`, 1024 box). Assets: `assets/images/icon.png` / `icon_bw.png`,
`assets/launcher/icon_adaptive.png`, iOS AppIcon + AppIconBW, watch icon, Android launcher,
`docs/assets/logo.png`, `social-preview.png`. Do NOT let `dart run flutter_launcher_icons` write
`ios/Runner.xcodeproj/project.pbxproj`: it renames the AppIconBW alternate and the widget colours
to `AppIcon`; revert that file after running it.

## UI redesign (done in v0.12.0: mockup v3)
The owner picked mockup v3, a WHOOP-inspired, data-dense Home (style only: no WHOOP logos,
assets or trade dress).
- Tokens live in `app/lib/ui2/theme.dart`:
  - dark: slate `#1E2328`, Barlow Condensed numerals
  - light: Bevel-like
- The tab bar is a floating pill.
- Home has:
  - a top bar with avatar, wordmark and battery, then rings with the value inside
  - vital chips and a day heart-rate card with zones
  - the recovery calibration card
  - My Day: activities, last night, tonight, health monitor
  - Dashboard rows comparing today against the 30-day mean
- The cards are in `app/lib/ui2/screens/home_vitals.dart` and are listed in the gallery.
- Indonesian (`app_id.arb`) is partial: tabs, rings, the new Home cards and some device copy.
  Other strings fall back to English.
- Not done: Sleep, Recovery, Strain and Health in the new style; the daytime stress chart that
  was offered; the full Indonesian translation.

## Bevel-style detail screens and other devices' data (v0.13.0)
- Recovery, Sleep and Strain open on a sky hero (`lib/ui2/screens/detail_v4.dart`):
  - a big ring, two tiles and a coaching sentence built from stored figures
  - a Trends section with a 30-day sparkline per metric
  - tapping the date opens the month calendar (`month_calendar.dart`)
- Screens handed preloaded data (tests, goldens) keep the plain layout.
- Readings from other devices (`lib/health/health_readings_import.dart`):
  - Read from Apple Health with the source named: VO₂ max (through the native bridge in
    `HealthRoutes.swift`), SpO₂, HRV (SDNN), RHR, breathing rate, steps per day and sleep per
    night.
  - The owner's Garmin Connect writes to Health.
  - Read on a tap in Profile › From your phone, then hourly in the foreground.
  - Display only: never a score input, and never placed against the band's usual range.
  - Trend cards fill the band's missing days with them, drawn hollow, with "Data from …" on the
    card.
- `Vo2MaxScreen` rates VO₂ max on the Cooper Institute table Garmin prints.
- Home shows "From your other devices" when anything has been read.
- Not done:
  - restyling MetricDetail charts like Bevel's 30D/3M/6M/1Y sheet
  - a Biology tab
  - a daytime stress chart

## Rendering screens from a real export (no device needed)
The previous session did this with a throwaway widget test that was deleted afterwards. To
redo it:
1. Point `LocalDb.dbName` at a copy of the export under the sqflite-ffi databases path.
2. Load data with the screens' own loaders, e.g. `HomeData.loadForDay(repo, '<date>')`,
   `SleepData.load(repo, want: '<date>')`, `HealthData.load(repo)` and `loadMonthlyRows(repo)`.
   Here `repo = LocalRepositoryImpl(getProfileMap: ...)`.
3. Load the Manrope, Barlow Condensed, Lucide (`packages/lucide_icons_flutter/Lucide`) and
   MaterialIcons fonts.
4. Pump each screen in a `RepaintBoundary` and run `toImage` inside `tester.runAsync`.
5. Run with `TZ=Asia/Jakarta`.

## Manual GitHub settings (owner)
- Settings → Default branch → `main`, then delete the old `claude/...` branch.
- About:
  - Description: "Local-first fitness app for WHOOP & Garmin — readiness, strain, sleep and
    training load computed on your phone. Fork of OpenStrap."
  - Website: `docs/IOS_SIDELOAD.md`.
  - Topics: whoop, garmin, fitness, hrv, sleep-tracking, flutter, bluetooth-low-energy,
    local-first, health, wearables.
- Settings → Social preview → upload `docs/assets/social-preview.png`.
  (Re-upload after the 2026-11-01 logo change: the "P." mark replaced the pulse logo.)

## Full redesign away from OpenStrap (owner, 2026-11-03)
The owner felt the app still read like OpenStrap and picked **direction B, Bevel-style** from
three mockups on <https://claude.ai/artifact/85u26bPqsGW5aUBhd6BS5C> (style only, no Bevel
assets). Done in v0.17.0:
1. DM Sans bundled (`assets/fonts/DMSans`, OFL, static cuts at opsz 14 and 32 made with
   fontTools from google/fonts' variable font); Manrope is the fallback for Cyrillic etc. Tests
   that load real fonts register Manrope under `DMSans`/`DMSansDisplay` too.
2. Dark look is near-black neutral; cards `R.rXl` on both looks; nav pill tokens `navBg` etc.
3. Tab bar (`app_shell.dart`): dark floating pill, icons only (names via semantics), green +
   in the middle opening `QuickAddSheet` (`screens/quick_add.dart`).
4. Home: date + greeting header, `WeekStrip` (`screens/week_strip.dart`, cells keyed
   `week-<day>`) instead of `DayNav`, each ring in its own tile with plain-case labels.
Done since: v0.18.0 F.label/labelSm sentence case; v0.19.0 flat tinted detail hero, inverted
coaching card, 119 all-caps ARB keys sentence-cased (German left as written, acronyms kept) by a
script; v0.21.0 StartCard dark round card (mascot PNGs deleted), SubTabs dark selected capsule,
icon discs, `detailLinkRow` soft card, Home sync button/line removed for `SyncToast` (pull to
sync). v0.22.0: NavBar round back button, SetRow icon discs, pill BigButton, mochi on Welcome and
Pairing, website card images re-rendered; Data screen's action result moved to the top (it was
off-screen). Note: a macOS runner can fail to start ("not acquired by Runner", GitHub capacity);
re-run the ios-sideload run.

## Mascot and coach (owner, 2026-11-03)
The owner picked the faced **mochi** (canvas <https://claude.ai/artifact/NQRCVuBXBgEcE3YCmYcurn>,
round 9). `lib/ui2/mochi.dart` paints it (six moods, one 2.2 s cycle on appear/mood change/tap,
never loops, nothing under reduced motion; colours in `MochiInk`). `screens/home_nudge.dart`:
`pickNudge` (tested) picks at most one message by fixed priority (battery < 20 %, no alarm after
17:00, no sync for 24 h, tonight's bedtime, morning recovery); closed kinds stay closed for the
day (`Prefs` key `home_nudge_dismissed`). No AI.
Coach plan the owner accepted: rule-based answers first (done: nudges, and since v0.23.0 six
quick answers in the coach screen, `screens/coach_quick.dart`, pure and tested, no model; the
coach screen works with no setup and the Home mochi always opens it), then on-device models (Apple Foundation Models on iPhone 15 Pro+,
Gemini Nano on Android), then a downloadable offline model (owner's iPhone 15 non-Pro needs this),
then BYOK (exists; add Gemini/Groq presets). Never embed an API key in the app.

## Alarm until double-tap (owner, 2026-11-03, v0.23.0)
The + sheet has "Set an alarm" (opens `AlarmScreen`). `state/alarm_ringer.dart` keeps a wake buzz
going: while ringing, each HAPTICS_TERMINATED (event 100) with cause `expired`/`error` sends
RUN_ALARM again; `user_double_tap`, a double-tap gesture event (14), "Stop from the phone" or 20
minutes end it. An unknown cause (WHOOP 5 body not decoded) counts as dismissed, so gen5 gets one
buzz as before. Starts on the band's EXECUTED (57) when live, and after a smart-wake early buzz.
Needs the phone connected at wake time. Setting `alarm_until_double_tap` (default on). The tap
that stops it does not run the double-tap shortcut. Not yet verified on a real band.
Phone sound (opt-in, `alarm_phone_sound`): each buzz posts notification 2010 on its own channel
`alarm_sound` (alarm audio usage) with the bundled 28 s `alarm_tone.wav` (synthesized in-session,
`res/raw` + `ios/Runner`, registered in the pbxproj); the ring's end cancels it. iOS: silent in
silent mode; time-sensitive level for Focus.

v0.24.0 (owner, 2026-11-04): "Try the alarm now" runs the real flow (RUN_ALARM, ring until the
double tap, phone tone) with no alarm armed; "Hear the sound" previews the tone. Levels:
`alarm_vibration_strong` (ring restarts every 10 s on a timer instead of on `expired`, and a
termination within 2 s of its own restart is ignored; the motor's strength cannot change) and
`alarm_sound_loud` (`alarm_tone_loud.wav`, harsh full-scale beeps, channel `alarm_sound_loud`).
Phone tone re-posts at most every 25 s.

## Exercise catalogue (owner, 2026-11-04, v0.25.0)
`_extraExerciseLibrary` in `ui2/activity/catalogue.dart`: 36 everyday moves the lifting-only wger
selection lacks (chin-up, dips, push-up variants, bodyweight squat, lunges, core work, burpee,
sumo/trap-bar deadlift, good morning, farmer's walk), named in de/es/fr/id and ru (the
`exerciseCatalogueName` select). Not in the picker's short list; search ranks name hits first.

## Sharing to Instagram (owner, 2026-11-11, v0.26.0)
- The summary has a named "Share this <activity>" button (the nav icon stays).
- The share sheet offers Post · Story · **Sticker**: `StoryStickerCard` in
  `ui2/activity/instagram.dart` — the numbers and route on a transparent background.
- **Instagram story** button (direct into Instagram's story editor) appears only when
  `kMetaAppId` is set (`String.fromEnvironment('META_APP_ID')`, or paste it as the default) AND
  Instagram is installed. Meta requires a Facebook App ID for this since 2023; it is the owner's
  (developers.facebook.com → Create app), not made here. iOS: `InstagramBridge` in AppDelegate.swift
  (pasteboard + `instagram-stories://share`, `LSApplicationQueriesSchemes`). Android: the
  `com.instagram.share.ADD_TO_STORY` intent in NativeChannels.kt; images go through the OTA
  FileProvider (`cache-path instagram/` in res/xml/filepaths.xml), `<queries>` has
  com.instagram.android. Untested on a device until the ID exists.

## Strength share cards (owner, 2026-11-11, v0.27.0)
- The owner asked for gym/calisthenics shares "like Hevy". `ui2/activity/strength_share.dart`:
  `StrengthShareCard(r, design:, format:, photo:, clear:, darkInk:)` with three designs, swiped
  (PageView) or picked by name on the share sheet for any `Arch.strength` session with sets:
  **Workout** (each exercise: set count, best set; on a story every set under it),
  **Muscles** (front/back body map shaded by session sets per muscle, `muscleVolume` rule) and
  **Best sets** (heaviest set, Epley 1RM, most reps, most volume; bodyweight: reps per set).
- Bodyweight-only sessions lead with total reps (never a zero volume); the summary no longer
  shows the "Some sets had no load" card unless loaded and unloaded sets are mixed.
- Sticker: a White / Dark text choice (`darkInk`, also on `StoryStickerCard`); the activity
  name on the sticker is set in the ink, not the accent, so it reads over a bright photo.
- Indonesian: the summary, share and stat-label strings are translated (`muscleName` select
  for muscles; `display_text.dart` now maps Sets, Pace, Volume, Elevation, Laps).
- Tests: `test/strength_share_test.dart`.

## Fit program (owner, 2026-11-04, v0.25.0)
`lib/ui2/program/fit_plan.dart` (pure, tested in fit_plan_test.dart) builds an N-day plan from
the person's choices: 14/30/60/90 days, goal (general / strength / fat loss), calisthenics or
gym, level, 3–6 days a week, equipment. Strength days are full body A/B (≤3 a week) or
upper/lower (≥4); each slot picks the first exercise the equipment and level allow; doses
from ACSM (Garber 2011) with +2 reps a week for bodyweight moves, a set added in week 3 and a
deload every 4th week. Cardio is planned against WHO 2020's 150 min/week (225 for fat loss,
Donnelly 2009), beginners ramping from 60 %; the remainder is a finisher after lifting.
`fit_plan_screen.dart`: card on the Activity tab, setup, schedule (weeks, day sheets, Mark
done); Start opens `ActivitySetup(plan: …)`, which seeds the live strength screen's
`exercise_plan`. Stored as choices (`fit_plan_config`) and ticks (`fit_plan_done`).

## Alarm rework (owner, 2026-11-04, ships with v0.25.0)
- A ring ends ONLY on the double tap (HAPTICS_TERMINATED `user_double_tap`, or gesture event
  14) or Stop on the phone: no 20-min cap (`maxRing` null), an unnamed cause keeps ringing, a
  failed buzz retries every 10 s. `engine.runAlarm()` now returns whether the write landed.
- The phone's alarm is registered with the OS at the wake time (`lib/platform/phone_alarm.dart`):
  iOS 26+ AlarmKit (`PhoneAlarmBridge`/`PhoneAlarmKit` in AppDelegate.swift, NSAlarmKitUsage-
  Description; full screen, through silent mode; Stop on it stops the band via `stopped`);
  otherwise 30 notifications 30 s apart (ids 2420–2479). Android: one insistent full-screen
  notification on `AndroidScheduleMode.alarmClock` (ids 2410/2412), USE_EXACT_ALARM +
  USE_FULL_SCREEN_INTENT, MainActivity shows over the lock screen only when the alarm opened it.
  Two slots (scheduled / now); tomorrow's is registered only after a ring ends.
- The manifest lacked flutter_local_notifications' ScheduledNotificationReceiver (required
  since plugin 16): no scheduled notification ever showed on Android. Added.
- Tones: super loud = 520 Hz square wave, ISO 8201 temporal-three (Bruck, Ball, Thomas &
  Rouillard 2009, J Sleep Res 18:196–203: 400/520 Hz square waves had the lowest arousal
  thresholds in deep sleep; Bruck & Thomas 2008, Fire Technology, via abstract only — the
  repository hosts vuir.vu.edu.au and core.ac.uk are blocked here). Normal = the chime over a
  520 Hz bed, compressed (RMS ×2.2).
- AlarmKit and the Android full-screen path compile only on CI and need checking on a phone.

## Body Battery recalibration (owner, 2026-11-04)
Waking rest no longer charges (it slows the 3.6/h cost of being up to 1.4/h at best); past 16 h
since the last sleep costs 3/h more. A typical day runs ~95 → ~31 at bedtime (test in
garmin_parity_test.dart).

## Install expiry warning (owner, 2026-11-03)
`lib/platform/install_expiry.dart` reads the embedded provisioning profile's ExpirationDate through
`ConfigBridge.profileExpiry` (AppDelegate.swift). Inside 48 h Home shows the `redeploy` nudge (top
priority) and notifications 2011/2012 fire 24 h and 3 h before. App Store builds never warn.

## Garmin phase C: primary source of day values (owner, 2026-12-08; not released yet)
- Profile › My sources › "Show numbers from": WHOOP (default) / Garmin / Average, shown only when
  the Connect IQ watch is registered (`garmin_ciq` device row). Average covers everything,
  scores included (owner: "Semua termasuk skor"). Each value the choice touches carries a visible
  tag (WHOOP / Garmin / Garmin watch / Avg, and "no Garmin value" / "no WHOOP value" /
  "not averaged" on fallbacks).
- Read-side only: `lib/data/source_choice.dart` (rules, resolver, payload overlays, chart merge,
  setting `Prefs.primarySource` = `data.primary_source`) over `daySourceRead()` in
  `source_values.dart`. Nothing stored changes; `kAlgoVersion` / `kGarminLaneVersion` unchanged;
  WHOOP mode and days without a Garmin side return the same payload object (golden tests hold).
- Routed: `getToday`, `getDayOverview` (+ `sources.sleep_min`), `getDayStrain`, `getChart`
  (lane series, per-point `src`). Tags: Home rings and HR/steps/energy cards, Recovery screen,
  MetricDetail caption (`sourceChoiceLine`). Coach `get_today` and the morning briefing carry the
  text tag; CSV gets `daily_by_source` (only written when the lane has days).
- Not routed, on purpose: Apple Health / Health Connect writers, the per-night sleep read
  (stages/timestamps), the old daily CSV.
- **Policy (owner, 2026-12-08): external health stores get one consistent source.** The Apple
  Health / Health Connect writers stay WHOOP-derived (`health_export.dart` reads `day_result`)
  whatever the display choice, so a store never holds a mix of band and watch days, and flipping
  the choice never rewrites history there.
- **Widgets and the Watch (follow-up, 2026-12-08)**: compact tag only when the shown number is not
  WHOOP's: `G` (Garmin, ours or the watch's own) or `Avg`. Keys `ring_{recovery,strain,sleep}_src`,
  `hrv_src`, `rhr_src` (App Group, in the change-gate fingerprint), from
  `WidgetService.compactSourceTag`. WHOOP mode and fallbacks to WHOOP write `''`, so the WHOOP
  output is byte-identical. iOS: the tag sits on the ring's sub line (circular lock-screen label
  becomes `RCV·G`; inline/rectangular text gets ` · G`); Watch app titles/hero; Android providers
  the same way. There are no watch complications. Kotlin was not compiled locally (no Android SDK
  on the Mac); Swift typechecks.
- **On-read Garmin-style scores (follow-up, 2026-12-08)**: Body Battery and all-day stress take the
  choice too, with the watch's own numbers as the Garmin side (`daySourceRead` rows `body_battery`
  (last) / `stress` (mean)): `resolveOnReadScore` in `source_choice.dart`, rules `body_battery` /
  `all_day_stress` (unrounded mean). Cards show the tag, and when the headline is not ours a
  caption says the chart is still our estimate. The Sleep Score has no Garmin counterpart (the
  watch sends none): outside WHOOP mode it is labelled "WHOOP · no Garmin equivalent"
  (`noCounterpartSource`). Derivation and `kAlgoVersion` unchanged.
- Open decisions for the owner: (1) the provisional (still finishing) recovery stays WHOOP's;
  (2) `kSourceMetrics` keeps `steps` / `calories_total` device-only, so the band's value comes from
  the displayed payload, not the row; (3) the Sleep Score card labels by mode alone (it does not
  check whether the watch had that day).
- Tests: `test/source_choice_test.dart` (resolver per mode, fallbacks and labels, averaged scores,
  WHOOP identity, setting persistence, option hidden without Garmin, repository round trip on a
  synthetic WHOOP + watch day).

## Auto workout detection + server compute F1 (2026-12-10; v0.28.0)
- Research notes (WHOOP docs, patents US10548513/US10912495, noop/OpenStrap code) are summarised
  in the comments of `packages/analytics/lib/src/onehz/workout/sport_classifier.dart` and
  `auto_detect.dart`; noop is PolyForm Noncommercial: read for ideas only, nothing copied.
- Analytics: `CoarseSportClassifier` (running / walking / cycling / weight_training, else
  "detected") from band-pedometer cadence, %HRR, HR CV and 1 Hz motion; detector second pass
  for gait-proven moderate effort (≥ 20 min, ≥ RHR+0.30·HRR, motion + ≥ 70 spm), moving warm-up
  back-dating, motion-confirmed sessions up to 300 min, `DetectionFunnel`. Tests:
  `sport_classifier_test.dart`, `auto_detect_moderate_test.dart`. `kAlgoVersion` 116.
- Not tuned on real labels yet: compare suggestions against the owner's logged workouts and
  adjust the ramps in `sport_classifier.dart`.
- Server compute F1: see `docs/SERVER_MIGRATION.md` (phases F2-F6 open) and ARCHITECTURE §7.2.
  Deployed on victus (`projectfit-compute`, :8772; Funnel `/pfs/v1/compute`).
- Pre-existing failures seen on 2026-12-10, not caused by this work: analytics `sleep_test`
  segmentSleep (a)(b)(d) fail on a clean `main` too; app `ios_ask_plist_test` fails with the
  owner's uncommitted `Info.plist` change.
- The eight `app_*.arb` files were rewritten by a JSON round-trip when two keys were added: same
  content, inline objects expanded. Reformat back if the diff noise matters.

## Personal Server Mode, F0 (owner, 2026-12-08; not released yet)
- Owner-only, opt-in, off by default: Profile › Your data › Personal server. Old archive buckets
  (`substrate_archive` days, `raw_archive` days by `captured_at`) are uploaded to the owner's own
  server on the tailnet, ACK-verified (sha256 + bytes), pruned locally only after a HEAD re-verify,
  and fetched back (sha-checked) when a reader needs them. 30 most recent days always stay local.
  The CLAUDE.md health-data rule was rewritten for this one exception; see ARCHITECTURE.md §7.1.
- Code: `lib/sync/personal_server.dart` (config, client, pass, fetch-back),
  `lib/data/archive_upload_store.dart` (schema v61 table, user-delete hook),
  `lib/data/raw_archive_bucket.dart`, `SubstrateArchive.restoreBucket`, UI
  `lib/ui2/profile/personal_server_screen.dart`. Tests: `test/personal_server_test.dart`.
- Server: victus `~/projectfit-server/server.py`, service `projectfit-server`,
  `https://victus.tail05ccdb.ts.net:8771` (tailnet only, never Funnel). The app prefixes device ids
  with `d_` on the wire (the primary band's id is empty, which the server refuses).
- **Recovery path (2026-12-08)**: every PUT carries `X-Meta` (base64 JSON). Substrate: `{v, kind,
  substrate: <every substrate_archive column but the blob>, uploaded_at}`; raw: `{v, kind,
  src_version, day_sig, uploaded_at, tz_offset_min}`. Profile › Your data › Personal server ›
  **Restore from server** lists the server (`GET /v1/archive/<kind>/` → devices,
  `GET /v1/archive/<kind>/<device>/` → items with sha256, bytes, stored_at, meta) and rebuilds
  pruned `archive_upload` rows, so `ensureLocal` fetches them back on demand. Ids without `d_` are
  ignored; substrate buckets uploaded before X-Meta cannot be restored (counted as skipped); a v1
  server answers `no_listing`. Needs the mode configured (URL + token).
- **Server v2** (victus only, **not in this repository**: there is no `server/` convention here):
  `~/projectfit-server/server.py` (stdlib, atomic writes, bearer auth, 127.0.0.1 behind tailnet-only
  `tailscale serve`), `/v1/health` → `{"ok": true, "version": 2}`. Sidecar stores `stored_at` and
  `meta` (X-Meta ≤ 8 KiB, must be a JSON object, else 400); GET/HEAD echo `X-Meta`; DELETE removes an
  emptied device dir. Tests `~/projectfit-server/test_server.py` (11). Backups of v1:
  `server.py.bak-20261208`, `test_server.py.bak-20261208`. Synthetic smoke (device `smoke-test`,
  random bytes) passed through the tailnet and left nothing behind. Header names arrive
  case-canonicalized through Tailscale: read them case-insensitively.
- **Funnel path (owner decision, 2026-12-10)**: the owner did not want the Tailscale app on the
  phone, so the server is also published at `https://victus.tail05ccdb.ts.net/pfs` (Funnel :443,
  `tailscale funnel --bg --https=443 --set-path=/pfs http://127.0.0.1:8770`; the mount prefix is
  stripped). The app now accepts any `https://*.ts.net` URL with an optional path (only `?`, `#`
  and user info are refused) and appends API paths to `personalServerBase`. Never turn Funnel
  :443 off wholesale: `/` and `/panel` share it.
- Still open: a full `.db` backup taken after pruning lacks the pruned buckets until Restore is
  run. Re-deriving archived history (the follow-up `substrate_archive.dart` describes) must call
  `PersonalServerSync.ensureLocal` first.

## Translations (2026-12-08)
- All Personal Server and source-choice strings (F0, phase C and the follow-ups) are in all eight
  shipped locales: de, en, es, fr, hi, id, ru, zh, with placeholder metadata copied from `app_en.arb`.
  The rest of de/es/fr/hi/zh is still the OpenStrap set (≈ 2600 of 3849 keys) and falls back to
  English; id is partial; ru is complete.

## Tests fixed (2026-12-08)
- `garmin_lane_test` "a settled lane day is not derived again; a forced one is": not a regression
  (≈ 24 s in isolation both before and after phase C; phase C touched no derivation code). It ran
  past the 30 s default under a loaded full run; it now has the 2-minute timeout the other
  derivation tests use.
- `health_workout_export_delete_gate_test` "a failed delete does not write a duplicate": the test
  was host-dependent, not the app. `HealthExporter.isApple` follows `Platform`, and the test VM on a
  Mac reports macOS, so the group exercised the Apple Health reading (a false delete is the
  documented empty-range answer, so the workout is written: correct). It failed on Macs only, never
  on CI (ubuntu). A `debugIsApple` seam now pins each path, with a test for each.
- `ios_ask_plist_test` still fails locally because of the owner's uncommitted `app/ios` changes.

## Open work, in order
1. Restyle the detail screens to match Home: checked 2026-12-10 against renders of the gallery
   cases and of the live Recovery/Sleep screens. The sky hero, tiles, coaching card and Trends
   already share Home's tokens and ring colours (`recoveryColor`/`sleepColor`/`strainColor`).
   Done: Recovery no longer draws its old OpenStrap score ring under the sky's ring
   (`test/detail_hero_dedup_test.dart`). Left on purpose: Sleep's "Total sleep" card, because
   the sky follows the primary source (WHOOP / Garmin / average) while the card is the band's
   own night. What remains is an owner call on the hero itself (tinted panel vs Home's neutral
   cards), not a mismatch.
2. Garmin account export (the owner requested it; up to 48 h). Run
   `python3 -I tools/garmin_inventory/inventory.py <zip> -o garmin_report.md --json garmin_report.json`
   outside the repo, then plan the Garmin import path (FIT + Apple Health).
3. Body Battery from FIT field 227/3 in the decoder.
4. Skin temperature and SpO₂ field identification on WHOOP 4.0 (needs reference measurements).
5. "Wake when recovery is green".
6. Local versions of WHOOP-cloud and Garmin metrics: see `docs/LOCAL_METRICS_RESEARCH.md`.
   Done (owner decisions §F): all-day stress 0–100, Body Battery, Sleep Score 0–100, VO2max from
   routine + fitness age (waist in profile), all computed on read in
   `app/lib/ui2/screens/garmin_style.dart`; Intensity Minutes and Training Load Focus too. Next
   from §D: Health Snapshot, ambang aerobik DFA-α1 (eksperimen). The owner wants the band alone (no phone GPS/barometer).
