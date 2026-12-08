// Which source the day's numbers are shown from: WHOOP, Garmin, or the
// average of the two (Garmin phase C, `data/source_choice.dart`). On the
// sources screen, under the Garmin watch card, and ONLY when a Garmin watch
// is registered (the Garmin lane's gate): with no Garmin side there is
// nothing to choose between, the card is absent and every number is WHOOP's.
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../compute/garmin_lane.dart' show garminLaneEnabled;
import '../../data/source_choice.dart';
import '../../l10n/app_localizations.dart';
import '../screens/log_workout.dart' show bumpInsights;
import '../ui2.dart';
import 'profile.dart' show SetRow;

class PrimarySourceCard extends StatefulWidget {
  /// Whether a Garmin source exists. Null reads it (the watch's `device`
  /// row); a test or the gallery passes it.
  final bool? garminPresent;
  const PrimarySourceCard({super.key, this.garminPresent});

  @override
  State<PrimarySourceCard> createState() => _PrimarySourceCardState();
}

class _PrimarySourceCardState extends State<PrimarySourceCard> {
  bool _garmin = false;
  PrimarySource _mode = PrimarySourceSetting.current;

  @override
  void initState() {
    super.initState();
    final given = widget.garminPresent;
    if (given != null) {
      _garmin = given;
    } else {
      _check();
    }
  }

  Future<void> _check() async {
    bool on;
    try {
      on = await garminLaneEnabled();
    } catch (_) {
      on = false;
    }
    if (mounted) setState(() => _garmin = on);
  }

  void _pick(PrimarySource s) {
    if (s == _mode) return;
    PrimarySourceSetting.set(s);
    setState(() => _mode = s);
    // Every screen on the revision path re-reads with the new choice. Nothing
    // is derived again: the choice is applied on read.
    bumpInsights(context);
  }

  @override
  Widget build(BuildContext c) {
    if (!_garmin) return const SizedBox.shrink();
    final l = AppLocalizations.of(c);
    final p = P.of(c);
    Widget row(PrimarySource s, IconData icon, String title, String sub) =>
        SetRow(icon, C.blue, title,
            key: ValueKey('primary-source-${s.name}'),
            sub: sub,
            chevron: false,
            // A radio group: each row says whether it is the current choice.
            selected: s == _mode,
            trailing: s == _mode
                ? Icon(LucideIcons.check, size: I.sm, color: p.on(C.blue))
                : const SizedBox(width: I.sm),
            onTap: () => _pick(s));
    return Column(
      key: const ValueKey('primary-source-card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: S.x5),
        Text(l?.primarySourceTitle ?? 'Show numbers from',
            style: F.over.copyWith(color: p.ink3)),
        const SizedBox(height: S.x1),
        Text(
            l?.primarySourceIntro ??
                'For days both WHOOP and the Garmin watch saw. Each number '
                    'shows where it came from. Switching changes nothing that '
                    'is stored.',
            style: F.cap.copyWith(color: p.ink3)),
        const SizedBox(height: S.x3),
        Surface(
          pad: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Column(children: [
            row(PrimarySource.whoop, LucideIcons.activity,
                l?.primarySourceWhoop ?? 'WHOOP',
                l?.primarySourceWhoopSub ?? 'The band\'s numbers, as before'),
            row(
                PrimarySource.garmin,
                LucideIcons.watch,
                l?.primarySourceGarmin ?? 'Garmin',
                l?.primarySourceGarminSub ??
                    'Worked out from the watch\'s heart rate, or the watch\'s '
                        'own number where we have none. WHOOP\'s where Garmin '
                        'has nothing, and labelled so'),
            row(
                PrimarySource.average,
                LucideIcons.scale,
                l?.primarySourceAverage ?? 'Average',
                l?.primarySourceAverageSub ??
                    'The mean of WHOOP and Garmin, scores included. One side '
                        'alone where the other has nothing, and labelled so'),
          ]),
        ),
      ],
    );
  }
}
