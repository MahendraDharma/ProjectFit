# Upstream ports

Every upstream OpenStrap commit cherry-picked or adapted into ProjectFit after the
initial import (`NOTICE.md` lists the import bases). Hashes are the upstream
repositories' own (`OpenStrap/edge`, `OpenStrap/protocol`, `OpenStrap/analytics`).
"Adapted" means the change was rewritten to fit our tree; the ProjectFit commit
message says how. The import pins in the app (`kProtocolPin`, `kAnalyticsPin`) stay at
the import bases: these are cherry-picks, not re-pins.

All commits below are AGPL-3.0 upstream (each one is after the upstream relicense
commit: `OpenStrap/protocol` dba7856, `OpenStrap/analytics` a1ccc53; `edge` was already
AGPL-3.0 at our import base).

## OpenStrap/protocol → `packages/protocol/`

| Upstream | Subject | Note |
|---|---|---|
| `9d5481a` | gate the r10 decoders on the packet type |  |
| `f948597` | parseR10Lite now refuses short historical records with layout byte 10 |  |
| `e69502f` | hello battery reads past the field when the band is below 1% |  |
| `3223b21` | garmin fit: a timestamp that isn't a plain integer now fails as a FormatException |  |
| `779ec2a` | garmin fit views skip a NaN or Inf sample instead of throwing |  |
| `b15a6cc` | stop trusting battery_level millivolts and charging from a garbage body |  |
| `c9f78a0` | battery level: read soc and millivolts as the u32s they are |  |
| `a1a7ce8` | reject non-finite values before the int check in the fit reader |  |
| `887771f` | refuse FIT timestamps declared as floats |  |
| `9155f99` | garmin stress: drop a sample whose own time is unreadable |  |
| `17854ab` | garmin stress: a sent-but-invalid or float time field also drops the sample |  |
| `5f34450` | decode event 29 on gen4 too, document backlog percent and freerecords |  |
| `b2e0dd3` | short 0x2b frames are not compact hr, only 0x28 is |  |
| `973d43d` | fit: compressed-timestamp records get the overrun check too |  |
| `086a457` | gen4 set alarm reply: don't read the echoed epoch's low byte as alarm status |  |
| `a93ae90` | require a plausible epoch before treating the set reply as an echo, document it |  |
| `b5e9d51` | pin echo guard: gen5 keeps status, threshold boundary, drop dup assert | GET_CLOCK subsecond test hunk not taken |
| `b0920d2` | WHOOP 4 v24: decode the record tail | WHOOP 4 v24 status (skin temp @72) |
| `2f8d0af` | v24 tail: null slot getters on short lists or unseen codes, reject bad lane codes, real te | WHOOP 4 v24 status (skin temp @72) |
| `a9f5720` | v24 status: raw beat confidence, quality flags, motion intensity (opt-in) | WHOOP 4 v24 status (skin temp @72) |
| `379b025` | v24 status: open percentLikeValue for drive pairs 11/7 and 11/8 | WHOOP 4 v24 status (skin temp @72) |
| `c8f2d79` | WHOOP 4: decode event 32 (wear-detection report) | decoder only; v25_samples export not taken |

## OpenStrap/analytics → `packages/analytics/`

October batch, cherry-picked in upstream order (77fe373..3a7ca34, license/docs-only
commits skipped):

| Upstream | Subject | Note |
|---|---|---|
| `1e65bef` | sleep cycles no longer span RR holes |  |
| `cfa4959` | sleep cycles: gate holes on raw minutes, not the smoothed series |  |
| `fe9c47d` | keep the pre-dawn sleep tail when the night chain opens on an evening doze |  |
| `75fc7ae` | stop booking dropped pre-dawn night tails as morning naps |  |
| `c130b25` | only treat short dipped bouts after waking as night tails |  |
| `b8f0a42` | stop saving 0 g motion cuts from a motion-less night into the sleep profile |  |
| `8b6b948` | sri no longer publishes a score from a few shared minutes |  |
| `39c33f2` | remove the withdrawn cardiopulmonary coupling api |  |
| `7025d08` | van hees immobility tested 5 degrees per second, not per 5 s epoch |  |
| `1fa4081` | night hrv shape: abstain when every bin is a hole |  |
| `141c7f1` | sleep: stop calling the arousal-bridging pass webster's rescore |  |
| `5365b92` | sleep: drop the dead second copy of the arousal-bridging pass |  |
| `114ef5b` | naps: stop requiring an exact 1 s step between samples |  |
| `7f13e35` | stop flagging unusually good nights as illness anomalies |  |
| `7089da7` | nocturnal rmssd read the stage mask from the first kept beat |  |
| `88cab22` | journal numeric insights: stop the shuffle count blanking every finding past 12 fields |  |
| `27b35f5` | active minutes cold-start note reports the frozen-floor gate |  |
| `29a42e4` | sleep debt no longer compares from one or two free nights |  |
| `75ddd10` | overreaching detector reported a coarse baseline as a cold start |  |
| `004fe6e` | sleep need no longer rests on a single free night |  |
| `e9aed13` | change-point cusum no longer throws away the baseline on a one-night gap |  |
| `0952633` | stress index no longer scores short gap fragments against the 5-min bands |  |
| `4d66a42` | cycle length series refuses intervals over 60 days, not 90 |  |
| `e0042b5` | illness cusum: a short gap no longer wipes the accumulated run |  |
| `4c91729` | workout suggestions: treat a window with no motion samples as hr-only |  |
| `56b09b7` | strain target named recent load as an input even with no load history |  |
| `9a02284` | prsa deceleration capacity was published as a high-tier number and anchored across holes |  |
| `f09cc56` | temp circadian acrophase came out in utc hours, not local |  |
| `743dc02` | one-sided anomaly distance could exceed the two-sided one |  |
| `c25e332` | cosinor: no acrophase when there is no rhythm to place |  |
| `4ed8648` | alertness forecast claimed a fitted phase while drawing the population curve |  |
| `ec2c70f` | anomaly: an improving feature could push a night over the gate |  |
| `e68a62b` | alertness forecast put the post-lunch dip in mid-morning |  |
| `b99039f` | lnrmssd readiness band compares the 7-night rolling mean, not one night |  |
| `295a6b3` | lnrmssd band: decide tonight against a single-night threshold |  |
| `92c4a25` | vo2max: abstain on non-finite heart rate instead of throwing |  |
| `16052f2` | cvhr screen published full confidence from a minute of data |  |
| `f1466cb` | drop safeLn from util |  |
| `282c870` | lnrmssd band: widen for how few nights the baseline comes from |  |
| `7c0c7c5` | human: drop personalRecord, nothing calls it |  |
| `af4d1b8` | strain: share one honesty envelope between the lump and series scorers |  |
| `4c267fd` | cvhr: bound the personal distribution to the last 30 calendar days |  |
| `87479e5` | load_trimp: delete the leftover 0-100 strain scale |  |
| `24adbaf` | naps: abstain on a day with no decoded accel outside the main sleep |  |
| `7d68d3e` | cvhr: stop calling ordinary night-to-night noise "running higher" |  |
| `8b94214` | naps: only abstain on low accel coverage when nothing was found |  |
| `b0fd340` | cvhr: say nothing comparative until there are enough older nights |  |
| `215e38d` | sleep: stop staging an awakening between two accel holes as sleep |  |
| `83a61c2` | respiration: withhold rsa rate when the peak is pinned to the 9 br/min floor |  |
| `8d06516` | sleep: keep both halves of a night split by a 60-90 min awakening |  |
| `db0f5ed` | respiration: stop the rsa floor guard widening on short windows |  |
| `76ebd3f` | sleep: defer a night still going when a day slice is cut at midnight |  |
| `d44fedd` | temp illness flag: carry the elevated run across a short unscored gap |  |
| `8da48e3` | sleep: keep the hr-led fallback from republishing a deferred night |  |
| `2c66e59` | workout suggestions: abstain when there is no hrmax instead of assuming 190 |  |
| `ce5b00c` | naps: count time asleep and day coverage in wall-clock seconds |  |
| `f46ac2c` | sleep cycles: keep the tallest peak of an island between two rr holes |  |
| `e1f2454` | van hees: an unmeasured second inside the compared span is not stillness |  |
| `de48a81` | naps: use the measured cadence unfloored when converting samples to seconds |  |
| `a430627` | van hees: keep scanning past a gap so later movement in the window decides it |  |
| `ba9ff61` | prsa: abstain on misaligned beat times, treat backwards time as a seam, report beat_times |  |
| `a13b5f9` | temp circadian: drop a cosinor fit with no phase, keep a repeated fall-back hour as two ep |  |
| `b98fcf8` | journal correlations: fdrAlpha 0 no longer throws on the shuffle count |  |
| `943ae05` | sleep debt: a NaN night does not count toward the minimums |  |
| `e62af11` | active minutes: no met need_baseline note when the floor is unusable |  |
| `d574209` | docs: drop personal records from the readme, describe the widened lnrmssd band |  |
| `8e70fc5` | sleep: only widen the session bridge to 90 min for an overnight chain |  |
| `f86491d` | sleep: keep a finished daytime sleep when deferring the one still going |  |
| `9b04ea3` | temp circadian: list accel as an input on the degenerate-fit result too |  |
| `ddbe0fb` | sleep fallback: defer only the chain segmentSleep would defer |  |
| `d61da3a` | tier docs: say what a relative number may carry |  |
| `0b8b3b5` | sleep fallback tests: pin the overnight chain and the tz resolver |  |
| `8e48957` | sleep fallback tests: a finished overnight dip past the chain gap is kept |  |
| `9db83ce` | steps: replace the peak pedometer with a stride-periodicity gait counter (#97) |  |
| `3a7ca34` | autoDetectWorkouts: keep a mid-session rest inside one workout (#98) |  |

December fixes:

| Upstream | Subject | Note |
|---|---|---|
| `a0fb122` | rmssd gate: let the breathing exemption see a low-heart-rate night |  |
| `315e53e` | rmssd gate: make the low-HR change a second look after a refusal |  |
| `5e09654` | rmssd gate: bump sleep.stage too; don't clean across a dropped window |  |
| `a39d6a7` | rmssd gate: second look only for a night main's path leaves blank |  |
| `abbacda` | strain: score against the nights the quiet level came from, not this morning's rhr |  |
| `6feab93` | energy: refuse a day above 5x basal instead of billing artifact hr (#111) |  |
| `f931073` | energy: bound partial windows by the same daily ceiling |  |
| `e89b35f` | energy: cite the 5x basal ceiling in the constant doc |  |
| `0375089` | hr fallback: don't skip first sample after a hole as run start |  |
| `c3ee838` | multivariateAnomaly: carry the persistence run across short unscored gaps |  |
| `a011384` | pin the long-gap side of the mv anomaly run carry |  |
| `5ce0e81` | luteal flags: skip closed cycles over the 60 day cap (missed log, not a cycle) | adapted into app/lib/compute/crossday_pipeline.dart (_lutealFlags) |
| `bf8d49b` | luteal flags: pin the 60 day boundary, document the cap | adapted, same place |

## OpenStrap/edge → `app/`

| Upstream | Subject | Note |
|---|---|---|
| `ca829e17` | keep unsettled nights out of the skin temp baseline |  |
| `4a22a386` | temperature flag: score the raw nightly skin temp, not skin_temp_z |  |
| `988044a9` | nightly skin temp averaged in the cold warm-up samples on nights that passed the settle ga |  |
| `aec960a2` | the illness anomaly standardised skin temp twice and ignored warm-room nights |  |
| `8c46f5da` | a warm-bedroom night hid an open skin temperature run |  |
| `ea06c1f3` | gen4 skin temp from u16@72, not @68 | adapted (WHOOP 4 skin temp @72, schema v62) |
| `8c143ec9` | gen4 temp: no settle band for @72, drop old z from cross-day, keep replay off the new colu |  |
| `270cd839` | gen4 temp baseline: skip skin_temp_adc nights with no version stamp |  |
| `e287bffa` | backfills: drop legacy @68 skin temp when rewriting old gen4 days |  |
| `d07ecb1d` | db: v63 drops stale skinTempRaw coverage built from the old channel | adapted (their v63 = our v62) |
| `02e64315` | gen4 temp: no temp row in readiness breakdown, backfills clear stale z, restore skips pre- |  |
| `a47149b7` | skin temp need_baseline counts only admitted nights |  |
| `b846a4b9` | gen4 temp: unstamped nights stay out of the breakdown too, partial rows still drop the leg |  |
| `c56db367` | skin temp: say the temp input is missing when baseline is already enough |  |
| `867046d1` | skin temp: a recorded or unreadable night with enough baseline never reads as need more ni |  |
| `1778c670` | alarm: don't announce a strap fire that arrives hours late |  |
| `8f8ff2e0` | cancelling the alarm said 'alarm cancelled' even when the disable never reached the strap |  |
| `436c48de` | headless sync confirmed the alarm on a replayed ALARM_SET |  |
| `7a5b6b01` | the 7pm no-alarm check went off every evening for anyone who doesn't use the alarm |  |
| `2ffc5cb4` | phone-clock-suspect grace stalled for days on a sleeping phone |  |
| `b648bcd8` | alarm 'fired at' showed the strap's raw clock instead of wall time |  |
| `faa47419` | gen4: hold the imu arm until the history drain ends |  |
| `91170a45` | gen4: a history claim mid-arm stops the rest of the imu bundle, replayed after |  |
| `3466c52f` | gen4: hold the keep-alive live reassert until the drain ends |  |
| `698b7ce7` | pick up the analytics sleep, scoring, step and workout fixes | edge side of the October analytics batch |
| `7d3b241a` | drop the 0-100 strain probe from the cadence rig |  |
| `541903e0` | strain: price the day on the median of prior nights' resting hr, repin analytics, algo 142 |  |
| `a5729528` | sessions: price strain and kcal on the steady median rhr, not the newest night | adds `since` to LocalDb.trailingSeriesValues |
| `78ec76d0` | live workout gauge: price strain on steady median rhr like the day and saved sessions |  |
| `5de34104` | test: shorter synthetic day so the 5x basal guard does not refuse it | test only |
| `68ef04c7` | apple health sleep export deleted the previous night when it woke after noon | adapted (HealthKit side; no-night clear unchanged) |
| `22b5da0e` | workouts deleted in apple health or health connect stayed in the history |  |
| `83772000` | drop imported measurements that were deleted or edited in the health app | adapted (read errors still swallowed) |
| `bee27897` | a reset no longer wipes underneath a calculation that is still running | idea: derive latch before the reset wipe |
| `918802d9` | a data reset waited on its own derive hold before the wipe | idea (no self-wait in our reset) |
| `f958d0b6` | nothing started before a data reset can write after it | ResetGate generation counter only |
| `fc42b1cd` | do not save a coach chat back after the data was deleted |  |
| `0dc62368` | coach journal logging no longer wipes the day's existing entry |  |
| `72ddd1a8` | journal: adding a field no longer wipes unsaved edits (#858) |  |
| `27959188` | the workout live activity kept showing the last heart rate as live after the band or app w | Live Activity stale date (Swift) |
| `60a20528` | whoop export times were read in the phone's zone, not the export's | prerequisite for the WHOOP re-import fixes |
| `02d4fe9f` | re-importing a whoop export reverted workout edits and brought back deleted workouts |  |
| `3fbf5275` | re-importing a whoop export duplicated workouts recorded in another zone |  |
| `e74472e0` | whoop re-import: clear the old calories row, don't duplicate a moved workout | partial: calories-row clear not taken |
| `b55ec8c7` | keep a moved whoop workout deleted, and keep the encoding note on a failed import | partial: encoding-note part not taken |
| `4310a473` | Show the connected band firmware in My sources and band details | adapted: band details row only |
| `710784d5` | feat(today): serve last night's resting HR and HRV provisionally while it settles |  |
| `1641e316` | fix(home): show today's provisional sleep before the night settles | adapted to our Home ring card |
| `b3e4b660` | alarm: option to buzz again if heart rate settles back to sleep after it fires |  |
| `1ac1b963` | Add WHOOP Heart Rate Broadcast toggle in Settings | adapted: the switch sits on the band's own page |

## Looked at and not taken

| Upstream | Why |
|---|---|
| `edge` dafd09e3 | upstream algo-version renumbering; ours has its own numbering |
| `edge` 84fc9f23 | our import path reports no per-day failures, so nothing to fix |
| `edge` 2ba2a08d | firmware for every wearable; needs sensor_firmware.dart and link changes we do not carry |
| `edge` giveUpTruncatedFrames for gen4 | deliberately left off |
