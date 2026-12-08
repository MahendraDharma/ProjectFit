// The token boundary. Nothing below this file defines a colour, a size, a
// radius or a duration — everything else in lib/ui2 spends what is declared
// here, and `test/ui2_tokens_test.dart` fails the build if it doesn't.
//
// Three things this file owns that the previous design system did not:
//
//   1. CONTRAST IS SOLVED, NOT ASSERTED. Muted ink and every accent used as
//      text or as a fill are pushed to a WCAG AA (4.5:1) floor by `P.on` /
//      `P.fill`, against the worst surface they can legally land on. The old
//      caption token measured 2.20–2.71:1 across 223 call sites; a token that
//      *can* be misused eventually is. `test/ui2_contrast_test.dart` proves
//      the floor holds in both themes for every accent.
//   2. MOTION IS GATED ONCE. `motion()` and `animate()` are the only way to
//      get a non-zero duration, and they return `Duration.zero` when the
//      platform asks for reduced motion. No call site can opt out, and the
//      tokens test forbids `.repeat(` anywhere in lib/ui2 so an infinite loop
//      can never survive the gate. That gate reaches the NAVIGATOR too:
//      `buildTheme` installs a `pageTransitionsTheme` that returns the page
//      unanimated (22 routes were sliding at full duration under Reduce
//      Motion), and `sheetMotion()` does the same for the four modal sheets,
//      which do not consult a theme at all. Dialogs still use Flutter's own
//      fade-and-scale — small, centred, and the least nauseogenic of the
//      three — so they are deliberately left alone.
//   3. BOTH THEMES ARE DESIGNED. Every colour is defined for light and dark in
//      the same expression. There is no token that exists only inside a
//      dark-mode branch.

import 'dart:math' as math;
import 'package:flutter/material.dart';

/// ── COLOUR ────────────────────────────────────────────────────────────────
///
/// Raw pigment. These are *not* safe to paint text with directly — most of
/// them fail AA on white. Run them through [P.on] (accent as text) or
/// [P.fill] (accent as a filled surface under [P.inkOnFill]) first.
class C {
  // primary
  static const green = Color(0xFF22C55E);
  static const greenD = Color(0xFF16A34A);
  static const blue = Color(0xFF3B82F6);
  static const purple = Color(0xFF8B5CF6);

  // secondary
  static const orange = Color(0xFFF97316);
  static const red = Color(0xFFEF4444);
  static const teal = Color(0xFF14B8A6);
  static const yellow = Color(0xFFEAB308);
  static const pink = Color(0xFFEC4899);
  static const indigo = Color(0xFF6366F1);

  /// Two light blues the ramps need and nothing else does: the light-sleep
  /// lane sits between REM and deep, and zone 1 sits below `blue`. They live
  /// here rather than inside the painters because a palette that is partly in
  /// theme.dart and partly in charts.dart is two palettes.
  static const sky = Color(0xFF7DD3FC);
  static const blueSoft = Color(0xFF93C5FD);

  /// The route ramp, and only the route ramp.
  ///
  /// Brighter and more saturated than the UI accents on purpose: this is the
  /// one mark in the app that is drawn over an arbitrary photograph and a
  /// darkened basemap rather than over a known surface, and the UI greens and
  /// reds — tuned to clear 4.5:1 as TEXT on a card — go muddy there.
  ///
  /// Deliberately NOT in [all]. `all` is the set the contrast sweep measures
  /// as ink and as fill, and these are neither: they are a line on a picture.
  /// Putting them in would be asking the wrong question of them.
  ///
  /// Slow to fast it runs blue, sky, amber, orange: the same direction as the
  /// in-app route (blue slower, orange faster), and no red against green for
  /// a colour-blind reader to lose.
  static const routeFast = Color(0xFFFF8A30);
  static const routeMid = Color(0xFFFFC83D);
  static const routeHard = Color(0xFF7DD3FC);
  static const routeSlow = Color(0xFF3D9BFF);

  /// The basemap's two ends, which is the whole of the map's styling: every
  /// tile pixel is mapped onto the line between them by `_themeFilter`.
  ///
  /// What makes the map READABLE is the distance between these two, not how
  /// low either one is. Both ends have been wrong once:
  ///
  ///   · ceiling `#4A5568` — OSM's land polygon is near-white and lands on
  ///     the ceiling, so the whole card became a mid-grey slab.
  ///   · ceiling `#232B39` — dark enough that land, water and roads all
  ///     collapsed into each other and the map vanished entirely. On a card
  ///     with no photo the map IS the content, so that is worse.
  ///
  /// This pair keeps the card unmistakably dark while leaving enough range
  /// between water, land and roads to read as a place. It is also the only
  /// lever there is on the labels and street names, which are rendered into
  /// the raster and cannot be asked for separately — they sit near the
  /// ceiling, so a ceiling this far down leaves them as texture, not type.
  static const mapFloor = Color(0xFF0A1018);
  static const mapCeil = Color(0xFF44536D);

  // neutrals
  static const n900 = Color(0xFF0F172A);
  static const n800 = Color(0xFF1E293B);
  static const n600 = Color(0xFF475569);
  static const n500 = Color(0xFF64748B);
  static const n400 = Color(0xFF94A3B8);
  static const n300 = Color(0xFFCBD5E1);
  static const n200 = Color(0xFFE2E8F0);
  static const n100 = Color(0xFFF1F5F9);
  static const n50 = Color(0xFFF8FAFC);

  static const white = Color(0xFFFFFFFF);

  /// Each domain owns an accent — the mental map is colour-coded, and the map
  /// is the point. Today, Sleep, Activity and Health are the four tabs; food
  /// and mind keep their accents as sections inside Activity and Health.
  static const domHome = green;
  static const domSleep = indigo;
  static const domHealth = blue;
  static const domFood = orange;
  static const domMove = purple;
  static const domMind = teal;

  /// Every accent the contrast test sweeps. Adding a colour above without
  /// adding it here means it ships unverified.
  static const all = <Color>[
    green, greenD, blue, purple, orange, red, teal, yellow, pink, indigo,
    sky, blueSoft,
    domHome, domSleep, domHealth, domFood, domMove, domMind,
  ];
}

/// The mochi's own pigment (see `mochi.dart`): a lit body, its ink and its
/// sheen. Drawn on an illustration, never used as text, so they sit outside
/// [C.all] and the contrast sweep.
class MochiInk {
  static const green = [Color(0xFFE4FBEC), Color(0xFF4FCB86), Color(0xFF17804A)];
  static const blue = [Color(0xFFE6EBFF), Color(0xFF7189F0), Color(0xFF3142A6)];
  static const orange = [Color(0xFFFFF0DE), Color(0xFFF79A48), Color(0xFFB0520F)];
  static const inkGreen = Color(0xFF06140C);
  static const inkBlue = Color(0xFF0A1034);
  static const inkOrange = Color(0xFF1E0D02);
  static const shadow = Color(0x3317181C);
  static const sheen = Color(0x8CFFFFFF);
  static const shade = Color(0x1A000000);
  static const glint = Color(0xD9FFFFFF);
  static const cheek = Color(0x73FF9DB0);
  static const tongue = Color(0xFFF07C8C);
}

/// ── SURFACES + LEGIBLE INK ────────────────────────────────────────────────
///
/// Brightness-resolved. `P.of(context)` in every build method.
class P {
  final bool dark;
  const P(this.dark);

  static P of(BuildContext c) => P(Theme.of(c).brightness == Brightness.dark);

  // Two looks, one token set, both in the soft, round style the owner picked
  // in November 2026 (mockup B). DARK is a near-black neutral page with
  // charcoal cards a step lighter, so the scores and rings carry the colour.
  // LIGHT is a cool off-white page with white, softly lifted cards.
  Color get bg => dark ? const Color(0xFF0D0E10) : const Color(0xFFF3F4F7);
  Color get card => dark ? const Color(0xFF1C1D22) : C.white;
  Color get card2 => dark ? const Color(0xFF25272C) : const Color(0xFFECEEF3);
  Color get line => dark ? const Color(0xFF34373E) : const Color(0xFFE3E6EC);

  /// The 1 px hairline round a dark card, the dark StartCard and the dark tab
  /// pill. A black shadow on a near-black page is invisible, so on the dark
  /// look the card (1.15:1 on [bg]) needs an edge to separate; this one
  /// measures 1.21:1 on [card] — present, not a frame. The light look floats
  /// on its shadow and gets no stroke at all (transparent).
  Color get stroke => dark ? const Color(0xFF2A2C32) : const Color(0x00000000);

  /// A control's boundary: a text field's underline, a switch's idle
  /// outline. Non-text UI needs 3:1, which [line] (1.25:1) never was. Solved
  /// against every surface a field can sit on: light 3.49 (card) / 3.18 (bg)
  /// / 3.01 (card2); dark 3.41 (card) / 3.91 (bg) / 3.03 (card2).
  Color get field => dark ? const Color(0xFF6B7080) : const Color(0xFF83899A);

  /// [stroke] as a border, or null on the light look so nothing is drawn.
  Border? get cardBorder => dark ? Border.all(color: stroke) : null;
  Color get track => dark ? const Color(0xFF2E3036) : const Color(0xFFE3E6EC);

  Color get ink => dark ? const Color(0xFFF5F6F8) : const Color(0xFF17181C);
  /// Secondary ink. On the light look it is a clear step darker than [ink3]
  /// (1.52:1 apart; the old `#5B6170` sat 1.06:1 from it, so the two levels
  /// read as one): 8.86:1 on white, 7.63:1 on [card2].
  Color get ink2 => dark ? const Color(0xFFC3C6CE) : const Color(0xFF454A57);

  /// The muted caption ink. Hand-solved to clear 4.5:1 on [card2], the darkest
  /// (light theme) / lightest (dark theme) surface it can sit on — so it is
  /// legible on every surface, not just the one it was eyeballed against.
  /// 6.13:1 (dark) and 5.03:1 (light) on that surface.
  Color get ink3 => dark ? const Color(0xFFA2A6AF) : const Color(0xFF5E6575);

  /// A card's corners: soft and round on both looks.
  BorderRadius get cardRadius => R.rXl;

  /// The ink that goes on top of a [fill]. White by construction — [fill]
  /// darkens the accent until white clears AA on it.
  /// The floating tab pill: dark on both looks (charcoal on the light page,
  /// a step above the card on the dark one). [navInk] is an idle icon on it
  /// (≥ 3:1, non-text); [navOn] is the selected tab's disc, [navOnInk] its icon.
  Color get navBg => dark ? const Color(0xFF2A2C32) : const Color(0xFF17181C);
  Color get navInk => const Color(0xFFB4B8C1);
  Color get navOn => dark ? const Color(0xFFF5F6F8) : C.white;
  Color get navOnInk => const Color(0xFF17181C);

  Color get inkOnFill => C.white;

  /// [accent] rendered as TEXT on one of this brightness' surfaces, nudged
  /// toward the page ink until it clears [_aa] against the worst legal
  /// surface ([card2]). `C.green` on white measures 2.28:1 raw; `on(C.green)`
  /// measures 4.53:1 and still reads unmistakably green.
  ///
  /// Solved TWICE, against the two worst surfaces it can land on. `card2` is
  /// the flat one; the other is `wash(accent)` over it — the Pill and the
  /// active SubTabs chip put this ink on a tinted background nothing was
  /// solving against, and five of six accents measured 4.30–4.49 there. The
  /// solver only ever nudges toward the page ink, so clearing the second
  /// surface cannot un-clear the first.
  Color on(Color accent) {
    final toward = dark ? ink : C.n900;
    final flat = _solve(accent, toward, card2, dark);
    return _solve(flat, toward, Color.alphaBlend(wash(accent), card2), dark);
  }

  /// [accent] rendered as a FILLED surface under [inkOnFill], darkened until
  /// white text on it clears [_aa]. Buttons, chips, CTA badges.
  Color fill(Color accent) => _solve(accent, const Color(0xFF000000), C.white, false);

  /// A tinted wash of [accent] — the InsightCard / Pill / active-tab
  /// background. Never carries text of its own colour; pair it with [on].
  ///
  /// [strength] is capped at 1: full strength is the tint [on] and [ink3] were
  /// solved against, and a caller asking for 1.6 was pushing muted ink to
  /// 2.99:1 on its own card. A wash darker than a wash is a fill.
  Color wash(Color accent, {double strength = 1}) =>
      accent.withValues(alpha: (dark ? .18 : .11) * strength.clamp(0.0, 1.0));

  List<BoxShadow> el(int level) {
    if (level <= 0) return const [];
    if (dark) {
      return [
        BoxShadow(
          color: const Color(0xFF000000).withValues(alpha: .32 + level * .06),
          blurRadius: 6.0 * level,
          offset: Offset(0, level.toDouble()),
        ),
      ];
    }
    // Light cards float: a wide, faint, slightly lowered shadow rather than a
    // tight edge, so the card reads as lifted off the page, not outlined.
    return [
      BoxShadow(
        color: const Color(0xFF1B2340).withValues(alpha: .035 + level * .015),
        blurRadius: 14.0 * level + 4,
        spreadRadius: -2,
        offset: Offset(0, 3.0 * level + 1),
      ),
    ];
  }

  // ── the solver ──────────────────────────────────────────────────────────
  // WCAG 2.1 AA for body text. Non-text UI is allowed 3:1, but a caption that
  // is "technically an indicator" is how the 2.20:1 tokens got shipped, so
  // there is one floor here and it is the strict one.
  static const _aa = 4.5;

  static final _cache = <int, Color>{};

  /// Binary-search the lerp from [c] toward [toward] for the first colour that
  /// clears [_aa] against [against]. 24 steps is well past 8-bit resolution.
  static Color _solve(Color c, Color toward, Color against, bool dark) {
    final key = Object.hash(c.toARGB32(), toward.toARGB32(),
        against.toARGB32(), dark);
    final hit = _cache[key];
    if (hit != null) return hit;
    var out = c;
    if (contrast(c, against) < _aa) {
      var lo = 0.0, hi = 1.0;
      for (var i = 0; i < 24; i++) {
        final mid = (lo + hi) / 2;
        if (contrast(Color.lerp(c, toward, mid)!, against) >= _aa) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      out = Color.lerp(c, toward, hi)!;
    }
    // Bounded: one entry per (accent, brightness) pair actually used, and the
    // accent set is a compile-time constant.
    _cache[key] = out;
    return out;
  }

  /// WCAG 2.1 contrast ratio, 1.0 … 21.0. Public so the contrast test and any
  /// future palette work measure with exactly the same function the tokens do.
  /// Luminance is `Color.computeLuminance()` — same WCAG formula, no need to
  /// carry our own copy of it.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = math.max(la, lb), lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }
}

/// ── TYPE ── 7 text steps + 2 card styles, tabular figures on anything that
/// changes ──
///
/// ONE family: DM Sans, bundled (400–800), the face the skill's "premium sans"
/// row and the owner's v0.17 pick agree on. `DMSansDisplay` is the same face
/// registered for the big steps, `DMSans` for the rest; Manrope is only the
/// fallback. Weights in use: 700 (display, titles, card labels, big numerals),
/// 600 (headings, overlines, emphasis) and 400 (body) — a `copyWith` that asks
/// for 300 gets 400, because 300 is not bundled.
///
/// The floor is 12 pt: [over] is the smallest step and nothing that carries
/// information is set below it.
class F {
  static const _f = 'DMSans';
  static const _d = 'DMSansDisplay';
  static const _fb = ['Manrope'];
  static const _tab = [FontFeature.tabularFigures()];

  // The 7 steps.
  static const display = TextStyle(
      fontFamily: _d,
      fontFamilyFallback: _fb,
      fontSize: 34,
      height: 40 / 34,
      fontWeight: FontWeight.w700,
      letterSpacing: -.8);
  static const t1 = TextStyle(
      fontFamily: _d,
      fontFamilyFallback: _fb,
      fontSize: 28,
      height: 34 / 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -.5);
  static const t2 = TextStyle(
      fontFamily: _d,
      fontFamilyFallback: _fb,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w600,
      letterSpacing: -.4);
  static const head = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 17,
      height: 24 / 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -.2);
  /// Running text. 16/24, the platform body size the owner chose over the
  /// Bevel-like 15 (2026-12-08).
  static const body = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 16,
      height: 24 / 16,
      letterSpacing: -.1);
  static const cap = TextStyle(
      fontFamily: _f, fontFamilyFallback: _fb, fontSize: 13, height: 18 / 13);
  /// The smallest step: section labels, chart ticks, chip captions. 12 pt,
  /// the floor for anything that carries information (it was 11, on ~200
  /// call sites). Tracking is tight because the labels are sentence case now.
  static const over = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w600,
      letterSpacing: .2);

  /// Card headings: sentence case, bold, untracked — the soft style the
  /// owner picked (mockup B). The tracked capitals this used to set were the
  /// look of the app this one was forked from.
  static const label = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w700,
      letterSpacing: -.1);
  /// The app's name at the top of Home: widely tracked capitals. Regular
  /// weight, because that is what renders — DM Sans is bundled from 400 up,
  /// so the w300 this used to ask for was drawn at 400 anyway.
  static const wordmark = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 16,
      height: 20 / 16,
      fontWeight: FontWeight.w400,
      letterSpacing: 6);

  // Numerals — a parallel display ramp. Tabular, so a live value never jitters
  // its own layout as digits change.
  //
  // The three big steps are in the display face, the same family as every
  // other word on screen: one face, as Bevel does it. n17 stays in the text
  // face because it sits inline with running text.
  static const _num = _d;
  static const n48 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 48,
      height: 1,
      letterSpacing: -1.8,
      fontWeight: FontWeight.w700,
      fontFeatures: _tab);
  static const n34 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 34,
      height: 1,
      letterSpacing: -1.2,
      fontWeight: FontWeight.w700,
      fontFeatures: _tab);
  static const n24 = TextStyle(
      fontFamily: _num,
      fontFamilyFallback: _fb,
      fontSize: 24,
      height: 1,
      letterSpacing: -.7,
      fontWeight: FontWeight.w600,
      fontFeatures: _tab);
  static const n17 = TextStyle(
      fontFamily: _f,
      fontFamilyFallback: _fb,
      fontSize: 17,
      height: 1,
      fontWeight: FontWeight.w600,
      letterSpacing: -.3,
      fontFeatures: _tab);
}

/// ── SPACING ── 4pt base ───────────────────────────────────────────────────
class S {
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
  static const x10 = 40.0;
  static const x12 = 48.0;
  static const x16 = 64.0;

  /// The minimum comfortable target, enforced inside `Pressable`. Apple HIG
  /// and WCAG 2.5.5 both land here.
  static const tap = 44.0;

  /// The least space between two neighbouring tap targets. 44 pt targets
  /// that touch are still mis-tapped; 8 is the platform guidance.
  static const touchGap = x2;

  // Vertical rhythm, in named tiers instead of ad-hoc x3/x4/x5: rows inside
  // a card, cards inside a group, groups on a screen, and the break before a
  // screen's closing doors.
  static const rowGap = x3;
  static const cardGap = x4;
  static const sectionGap = x6;
  static const groupGap = x8;
}

/// ── ICON SIZES ── one family (Lucide), five steps and two illustrations ────
///
/// `Icon(size:)` takes one of these and nothing else (the tokens test bans a
/// numeric literal there): eleven different sizes between 12 and 24 is how
/// chevrons came out at 14 on one row and 17 on the next.
class I {
  /// Chevrons, inline glyphs beside a caption.
  static const xs = 14.0;

  /// Row icons, checks, icons beside body text.
  static const sm = 16.0;

  /// Actions: close, edit, a card's leading icon.
  static const md = 20.0;

  /// Navigation and primary actions: the tab icons and the green +.
  static const lg = 24.0;

  /// A large glyph inside a disc or a hero row.
  static const xl = 32.0;

  /// An illustration: an empty state's icon, the live workout's centre.
  static const hero = 48.0;

  /// The largest illustration: a full-screen empty or done state.
  static const display = 96.0;
}

/// ── CHART HEIGHTS ── plot heights, not literals ──────────────────────────
///
/// A y-axis needs room for more than two ticks at large text, so a new chart
/// with one should be at least [card] tall (shorter ones thin their ticks);
/// [spark] is for a trace with no axis at all.
class Ch {
  static const spark = 56.0;
  static const card = 120.0;
  static const detail = 200.0;
}

/// ── RADII ─────────────────────────────────────────────────────────────────
class R {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const pill = 999.0;

  static const rSm = BorderRadius.all(Radius.circular(sm));
  static const rMd = BorderRadius.all(Radius.circular(md));
  static const rLg = BorderRadius.all(Radius.circular(lg));
  static const rXl = BorderRadius.all(Radius.circular(xl));
  static const rXxl = BorderRadius.all(Radius.circular(xxl));
  static const rPill = BorderRadius.all(Radius.circular(pill));
}

/// ── MOTION ── one gate, no exceptions ─────────────────────────────────────
///
/// The audit found zero reduced-motion support and 13 infinite `.repeat()`
/// loops. Both are structural problems, so both get structural answers: these
/// are the only durations in the system, and `test/ui2_tokens_test.dart`
/// forbids `.repeat(` in lib/ui2 outright. Ambient motion that genuinely needs
/// to loop takes its phase from a caller-owned value (see `BreathRing.t`), so
/// the screen owns the ticker and the same gate stops it.
class Motion {
  /// True when the platform is NOT asking for reduced motion.
  static bool enabled(BuildContext c) =>
      MediaQuery.maybeDisableAnimationsOf(c) != true;

  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 180);
  static const slow = Duration(milliseconds: 280);

  /// Leaving: about two thirds of [base]. Things that go away should go
  /// faster than they came, so the screen is never waiting on an exit.
  static const exit = Duration(milliseconds: 120);

  /// A card arriving: fade in and settle up from a few points below.
  static const reveal = Duration(milliseconds: 420);

  /// A ring filling, a line drawing itself in, a bar growing.
  static const draw = Duration(milliseconds: 900);

  /// The session clock. A live workout counts REAL seconds, so this is the one
  /// duration that must NOT pass through [motion] — reduced motion silences
  /// animation, it does not stop time. It lives here because theme.dart is the
  /// only file allowed to write a `Duration(…)`, and a screen inventing its own
  /// tick is how thirteen ungated tickers happened last time.
  static const tick = Duration(seconds: 1);

  /// One full breath cycle for the paced-breathing ring — 5 s in, 5 s out is
  /// the pace the breathing session already uses. The PHASE is still owned by
  /// the screen (see `BreathRing.t`); this is only how long a cycle lasts, and
  /// the screen must not start it at all when [enabled] is false.
  static const breath = Duration(seconds: 5);

  /// One mochi cycle (blink, hop, melt); it plays once, never loops.
  static const mochi = Duration(milliseconds: 2200);

  /// One pulse of the ECG capture screen's contact rings. Phase is owned by
  /// the screen (like [breath]); nothing runs when [enabled] is false.
  static const ecgPulse = Duration(seconds: 2);

  /// The ECG live-preview repaint cadence: incoming packets only mark the
  /// ring dirty, and the screen's clock repaints at most this often.
  static const ecgPreviewTick = Duration(milliseconds: 100);
}

/// Collapse [d] to zero when the user has asked for reduced motion. Every
/// `AnimatedFoo`, `AnimationController` and implicit transition in lib/ui2
/// takes its duration from here.
Duration motion(BuildContext c, Duration d) =>
    Motion.enabled(c) ? d : Duration.zero;

/// The animated-progress form: returns `1` (finished) instead of `t` when
/// motion is off, so a chart that draws itself in still ends up fully drawn.
double animate(BuildContext c, double t) => Motion.enabled(c) ? t : 1;

/// The motion gate for `showModalBottomSheet`, which takes an [AnimationStyle]
/// rather than reading [ThemeData.pageTransitionsTheme] like a route does.
/// Null keeps the platform default; [AnimationStyle.noAnimation] cuts straight
/// to the open sheet.
AnimationStyle? sheetMotion(BuildContext c) =>
    Motion.enabled(c) ? null : AnimationStyle.noAnimation;

/// True once the user's text scale has passed the point where a card's header
/// can no longer be one line. The number is not a device class — it is where
/// `label · value · unit` stops fitting a phone's width — and it is shared so
/// that every card that has to restack does it at the same moment.
bool bigText(BuildContext c) => MediaQuery.textScalerOf(c).scale(1) > 1.3;

/// Reduced motion has to reach the NAVIGATOR, not only the widgets inside it.
/// `TransitionRoute` builds its controller straight from `transitionDuration`
/// and never asks whether animations are disabled, so before this every push
/// slid at full duration for exactly the people who turned the setting on —
/// and a full-screen slide is the most nauseogenic thing the app does.
///
/// Sheets and dialogs do not consult a theme at all; those pass
/// `AnimationStyle.noAnimation` at their call sites.
class _Gated extends PageTransitionsBuilder {
  /// Whatever the SDK ships for this platform — taken from the default theme
  /// rather than named here, so the app keeps the native transition and this
  /// gate does not quietly become a second opinion about what it should be.
  final PageTransitionsBuilder inner;
  const _Gated(this.inner);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext c,
      Animation<double> animation, Animation<double> secondary, Widget child) {
    if (!Motion.enabled(c)) return child;
    return inner.buildTransitions(route, c, animation, secondary, child);
  }
}

ThemeData buildTheme(Brightness b) {
  final p = P(b == Brightness.dark);
  // The scheme is SPELLED OUT from the tokens rather than seeded: a seeded
  // scheme hands every Material widget (TextButton, Switch, dialogs, snack
  // bars, spinners, text fields) M3 tonal greens that no contrast test ever
  // measured. `test/ui2_material_theme_test.dart` pins each of these.
  final scheme = ColorScheme(
    brightness: b,
    primary: p.fill(C.green),
    onPrimary: p.inkOnFill,
    secondary: p.fill(C.blue),
    onSecondary: p.inkOnFill,
    error: p.fill(C.red),
    onError: p.inkOnFill,
    surface: p.card,
    onSurface: p.ink,
    onSurfaceVariant: p.ink2,
    surfaceContainerHighest: p.card2,
    surfaceContainerHigh: p.card2,
    surfaceContainer: p.card,
    outline: p.field,
    outlineVariant: p.line,
  );
  // A snack bar is dark on both looks (the tab pill's tone), so its ink is
  // the pill's light disc, not the page ink.
  final toastInk = p.navOn;
  return ThemeData(
    brightness: b,
    scaffoldBackgroundColor: p.bg,
    colorScheme: scheme,
    fontFamily: 'DMSans',
    fontFamilyFallback: const ['Manrope'],
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x00000000),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.on(C.green),
        textStyle: F.body.copyWith(fontWeight: FontWeight.w600),
        minimumSize: const Size(S.tap, S.tap),
        padding: const EdgeInsets.symmetric(horizontal: S.x3),
        shape: const RoundedRectangleBorder(borderRadius: R.rPill),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.inkOnFill : p.field),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.fill(C.green) : p.card2),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.fill(C.green) : p.field),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: const Color(0x00000000),
      shape: const RoundedRectangleBorder(borderRadius: R.rXl),
      titleTextStyle: F.head.copyWith(color: p.ink),
      contentTextStyle: F.body.copyWith(color: p.ink2),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.navBg,
      contentTextStyle: F.cap.copyWith(color: toastInk),
      actionTextColor: toastInk,
      closeIconColor: toastInk,
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(borderRadius: R.rLg),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.ink3,
      linearTrackColor: p.track,
      circularTrackColor: const Color(0x00000000),
    ),
    inputDecorationTheme: InputDecorationTheme(
      labelStyle: F.cap.copyWith(color: p.ink3),
      hintStyle: F.body.copyWith(color: p.ink3),
      // 12 + a 16/24 line + 12 = 48: a field is a touch target too.
      contentPadding: const EdgeInsets.symmetric(vertical: S.x3),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: p.field)),
      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: p.ink, width: 2)),
      errorBorder: UnderlineInputBorder(borderSide: BorderSide(color: p.on(C.red))),
      focusedErrorBorder:
          UnderlineInputBorder(borderSide: BorderSide(color: p.on(C.red), width: 2)),
      errorStyle: F.cap.copyWith(color: p.on(C.red)),
    ),
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final e in const PageTransitionsTheme().builders.entries)
        e.key: _Gated(e.value),
    }),
  );
}
