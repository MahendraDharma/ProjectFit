import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

// Collect what is newer than the phone's ask, cut it into messages, transmit
// them one after another, and end with a summary. One message at a time: the
// next goes only when the last one completed, and a failure stops the run
// (the phone asks again from where its data ends, so nothing is lost).
//
// THE ASK (from the phone):
//   {"cmd" => "pull", "since" => <epoch s>,
//    "from" => {"hr" => s, "stress" => s, "body_battery" => s, "spo2" => s}}
//   "from" is each series' newest sample the phone holds (0 = none); a
//   series missing from it, or a phone that sends no "from", uses "since".
//   Either way no more than MAX_BACK_S is looked back.
//
// THE WIRE, one Dictionary per message:
//   {"k" => "hr" | "stress" | "body_battery" | "spo2", "d" => [t, v, t, v, ...]}
//       t = epoch seconds, v = the watch's value (whole numbers). "hr" is
//       thinned to one sample per HR_STEP_S (see series()).
//   {"k" => "steps_day", "d" => [t, steps, ...]}  t = the day's start
//   {"k" => "bundle", "m" => {key => [t, v, ...], ...}}  small series in one
//       message: "kcal_day", "distance_day" (cm), "floors_up_day",
//       "floors_down_day", "intensity_moderate_day", "intensity_vigorous_day",
//       "intensity_total_day" (t = the day's start; today so far and the days
//       ActivityMonitor still keeps); "rhr_7d" (the watch's own 7-day average
//       resting HR), "vo2max_run", "vo2max_bike" (t = today's start);
//       "resp_now" (breaths/min), "recovery_h" (hours) (t = now). A key the
//       watch has no value for is left out.
//   {"k" => "end", "n" => <messages sent before this>, "now" => <epoch s>,
//    "part" => <part number>, "more" => <true when this run stopped before
//    everything newer was sent; the phone asks again>}
//
// What Connect IQ does not give a third-party app, so is never sent: beat
// intervals / HRV, sleep stages, skin temperature, the day's measured resting
// HR (UserProfile.restingHeartRate is the value the user typed in, not a
// measurement), respiration history (only the current rate).
(:background)
module Sender {
    // The longest look back, whatever the phone asks for. The watch keeps
    // only so much history, and a background run has about 30 seconds.
    const MAX_BACK_S = 172800;
    const CHUNK = 240;
    // A background run stops after this many messages; the phone's next ask
    // picks up from there.
    const MAX_BG_MESSAGES = 10;
    // Messages per series in one run: in the background so steps, the bundle
    // and two of each of the four series fit MAX_BG_MESSAGES (and the run
    // never holds more than that in memory); in the open app, a bound on
    // memory. A series cut here is resumed by the phone's next ask ("from"),
    // and the end message says "more".
    const SERIES_BG_CHUNKS = 2;
    const SERIES_FG_CHUNKS = 8;
    // Heart rate is kept at most once per this many seconds: the cadence the
    // phone reads a Garmin's heart rate at (one a minute, as the watch's own
    // monitoring files hold it), and it keeps 48 h of history to about 24
    // messages instead of however many the watch stored.
    const HR_STEP_S = 60;

    var status as String = "Ready";
    var onChange as Method? = null;
    var queue as Array<Dictionary> = [];
    var sent as Number = 0;
    var background as Boolean = false;
    var busy as Boolean = false;
    var newest as Number = 0;
    // A series was cut at its chunk bound: there is more than this run sends.
    var truncated as Boolean = false;

    function lastSent() as Number {
        var v = Application.Storage.getValue("sent");
        return v instanceof Number ? v : 0;
    }

    function handle(data, inBackground as Boolean) as Void {
        var since = 0;
        var from = null;
        if (data instanceof Dictionary) {
            var s = data["since"];
            if (s instanceof Number) {
                since = s;
            } else if (s instanceof Long) {
                since = s.toNumber();
            }
            var f = data["from"];
            if (f instanceof Dictionary) {
                from = f;
            }
        }
        startFrom(since, from, inBackground);
    }

    function start(since as Number, inBackground as Boolean) as Void {
        startFrom(since, null, inBackground);
    }

    function startFrom(since as Number, from, inBackground as Boolean) as Void {
        if (busy) {
            return;
        }
        busy = true;
        background = inBackground;
        sent = 0;
        newest = 0;
        truncated = false;
        setStatus("Reading...");
        queue = collect(since, from);
        sendNext();
    }

    function setStatus(s as String) as Void {
        status = s;
        var cb = onChange;
        if (cb != null) {
            cb.invoke();
        }
    }

    function sendNext() as Void {
        if (queue.size() == 0 || (background && sent >= MAX_BG_MESSAGES)) {
            var end = {
                "k" => "end",
                "n" => sent,
                "now" => Time.now().value(),
                "part" => System.getDeviceSettings().partNumber,
                "more" => truncated || queue.size() > 0
            };
            queue = [];
            Communications.transmit(end, null, new EndListener());
            return;
        }
        var m = queue[0];
        queue = queue.slice(1, null);
        setStatus("Sending " + (sent + 1) + "...");
        Communications.transmit(m, null, new SendListener());
    }

    function sentOne() as Void {
        sent += 1;
        sendNext();
    }

    function finish(ok as Boolean) as Void {
        busy = false;
        // A run that left a series behind does not move the open app's own
        // start point past it.
        if (ok && newest > 0 && !background && !truncated) {
            Application.Storage.setValue("sent", newest);
        }
        setStatus(ok ? "Sent to phone" : "Phone not reachable");
        if (background) {
            Background.exit(null);
        }
    }

    // Where one series starts: its own entry in the phone's "from", else
    // `since`; never further back than MAX_BACK_S.
    function startOf(key as String, since as Number, from, now as Number) as Number {
        var s = since;
        if (from != null) {
            var f = from[key];
            if (f instanceof Number) {
                s = f;
            } else if (f instanceof Long) {
                s = f.toNumber();
            }
        }
        if (s < now - MAX_BACK_S) {
            s = now - MAX_BACK_S;
        }
        return s;
    }

    function optsFor(start as Number, now as Number) as Dictionary {
        return {
            :period => new Time.Duration(now - start),
            :order => SensorHistory.ORDER_OLDEST_FIRST
        };
    }

    // Small, whole-day messages first, so a run cut at MAX_BG_MESSAGES
    // still carries them; then heart rate, then the watch's own scores.
    function collect(since as Number, from) as Array<Dictionary> {
        var now = Time.now().value();
        var out = [] as Array<Dictionary>;
        var cap = background ? SERIES_BG_CHUNKS : SERIES_FG_CHUNKS;
        steps(out);
        bundle(out, now);
        var s = 0;
        if (SensorHistory has :getHeartRateHistory) {
            s = startOf("hr", since, from, now);
            series(out, "hr", SensorHistory.getHeartRateHistory(optsFor(s, now)), s, HR_STEP_S, cap);
        }
        if (SensorHistory has :getStressHistory) {
            s = startOf("stress", since, from, now);
            series(out, "stress", SensorHistory.getStressHistory(optsFor(s, now)), s, 0, cap);
        }
        if (SensorHistory has :getBodyBatteryHistory) {
            s = startOf("body_battery", since, from, now);
            series(out, "body_battery", SensorHistory.getBodyBatteryHistory(optsFor(s, now)), s, 0, cap);
        }
        if (SensorHistory has :getOxygenSaturationHistory) {
            s = startOf("spo2", since, from, now);
            series(out, "spo2", SensorHistory.getOxygenSaturationHistory(optsFor(s, now)), s, 0, cap);
        }
        return out;
    }

    // Samples newer than `from`, oldest first, in messages of CHUNK numbers,
    // at most `cap` messages. `step` > 0 keeps a sample only `step` seconds
    // or more after the last one kept (the first after `from` likewise), so
    // a resumed run thins the same way. The watch's own values: nothing is
    // averaged or filled in.
    function series(out as Array<Dictionary>, key as String, it, from as Number,
            step as Number, cap as Number) as Void {
        if (it == null) {
            return;
        }
        var flat = [] as Array<Number>;
        var chunks = 0;
        var last = from;
        var s = it.next();
        while (s != null) {
            var v = s.data;
            var when = s.when;
            if (v != null && when != null) {
                var t = when.value();
                if (t > from && (step == 0 || t >= last + step)) {
                    flat.add(t);
                    flat.add(v.toNumber());
                    last = t;
                    if (t > newest) {
                        newest = t;
                    }
                    if (flat.size() >= CHUNK) {
                        out.add({"k" => key, "d" => flat});
                        flat = [] as Array<Number>;
                        chunks += 1;
                        if (chunks >= cap) {
                            // The phone resumes from the last sample sent.
                            truncated = true;
                            return;
                        }
                    }
                }
            }
            s = it.next();
        }
        if (flat.size() > 0) {
            out.add({"k" => key, "d" => flat});
        }
    }

    // Today's total so far, and the days the watch still keeps.
    function steps(out as Array<Dictionary>) as Void {
        var flat = [] as Array<Number>;
        var info = ActivityMonitor.getInfo();
        if (info != null && info.steps != null) {
            flat.add(Time.today().value());
            flat.add(info.steps);
        }
        var hist = ActivityMonitor.getHistory();
        if (hist != null) {
            for (var i = 0; i < hist.size(); i++) {
                var h = hist[i];
                if (h != null && h.startOfDay != null && h.steps != null) {
                    flat.add(h.startOfDay.value());
                    flat.add(h.steps);
                }
            }
        }
        if (flat.size() > 0) {
            out.add({"k" => "steps_day", "d" => flat});
        }
    }

    // [t, v] appended under `key` in `m`, when there is a value.
    function put(m as Dictionary, key as String, t as Number, v) as Void {
        if (v == null) {
            return;
        }
        var a = m[key];
        if (a == null) {
            a = [] as Array<Number>;
            m[key] = a;
        }
        a.add(t);
        a.add(v.toNumber());
    }

    // One day's activity totals (today's Info or a History entry).
    function dayTotals(m as Dictionary, t as Number, kcal, cm, up, down, active) as Void {
        put(m, "kcal_day", t, kcal);
        put(m, "distance_day", t, cm);
        put(m, "floors_up_day", t, up);
        put(m, "floors_down_day", t, down);
        if (active != null) {
            put(m, "intensity_moderate_day", t, active.moderate);
            put(m, "intensity_vigorous_day", t, active.vigorous);
            put(m, "intensity_total_day", t, active.total);
        }
    }

    // The small series in one message (see THE WIRE).
    function bundle(out as Array<Dictionary>, now as Number) as Void {
        var m = {} as Dictionary;
        var today = Time.today().value();
        var info = ActivityMonitor.getInfo();
        if (info != null) {
            dayTotals(m, today, info.calories, info.distance, info.floorsClimbed,
                info.floorsDescended, info.activeMinutesDay);
            if (info has :respirationRate) {
                put(m, "resp_now", now, info.respirationRate);
            }
            if (info has :timeToRecovery) {
                put(m, "recovery_h", now, info.timeToRecovery);
            }
        }
        var hist = ActivityMonitor.getHistory();
        if (hist != null) {
            for (var i = 0; i < hist.size(); i++) {
                var h = hist[i];
                if (h != null && h.startOfDay != null) {
                    dayTotals(m, h.startOfDay.value(), h.calories, h.distance,
                        h.floorsClimbed, h.floorsDescended, h.activeMinutes);
                }
            }
        }
        if (Toybox has :UserProfile) {
            var p = UserProfile.getProfile();
            if (p != null) {
                if (p has :averageRestingHeartRate) {
                    put(m, "rhr_7d", today, p.averageRestingHeartRate);
                }
                if (p has :vo2maxRunning) {
                    put(m, "vo2max_run", today, p.vo2maxRunning);
                }
                if (p has :vo2maxCycling) {
                    put(m, "vo2max_bike", today, p.vo2maxCycling);
                }
            }
        }
        if (m.size() > 0) {
            out.add({"k" => "bundle", "m" => m});
        }
    }
}

(:background)
class SendListener extends Communications.ConnectionListener {
    function initialize() {
        ConnectionListener.initialize();
    }

    function onComplete() as Void {
        Sender.sentOne();
    }

    function onError() as Void {
        Sender.finish(false);
    }
}

(:background)
class EndListener extends Communications.ConnectionListener {
    function initialize() {
        ConnectionListener.initialize();
    }

    function onComplete() as Void {
        Sender.finish(true);
    }

    function onError() as Void {
        Sender.finish(false);
    }
}
