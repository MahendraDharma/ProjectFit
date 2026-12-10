# Compute wire format v1 — workout detection

Client: `app/lib/sync/server_compute.dart`. Server: `lib/workout_compute.dart`.

`POST <base>/v1/compute/workouts/<device>/<day>` with `Authorization: Bearer <token>`;
`<device>` = `d_<deviceId>`, `<day>` = local day label `YYYY-MM-DD`. Body = gzip of:

| key | type | meaning |
|---|---|---|
| `v` | 1 | format version |
| `rhr`, `hr_max` | int | resting HR and HR ceiling the app derived for the day |
| `step_factor` | number? | learned pedometer ticks→steps factor (default 1) |
| `saved` | `[[start,end],…]` | saved workouts (unix s) to exclude |
| `t0` | int | unix s every delta stream starts from |
| `hr_dt`, `hr` | int[] | HR timestamps as deltas from the previous (first from `t0`), bpm |
| `m_dt`, `mx`,`my`,`mz` | int[] | seconds carrying a real gravity vector; milli-g |
| `s_dt`, `s` | int[] | per-second pedometer ticks (gen5), seconds the counter covered |

Response (also stored, and returned by `GET` on the same path):
`{"v":1,"compute_version":n,"bouts":[{"start_ts","end_ts","avg_bpm","peak_bpm","duration_min","sport"}],"funnel":{…}}`.
