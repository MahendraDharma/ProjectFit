// The small label beside a day value that the owner's primary-source choice
// (WHOOP / Garmin / average, `data/source_choice.dart`) re-valued: where the
// number came from, and when one side was missing, that it is the other
// side's alone rather than an average. Values the choice did not touch carry
// no `source`, so nothing is drawn: WHOOP mode looks exactly as before.
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'theme.dart';

/// The localized label for a `source` map, or null when there is none.
String? sourceTagLabel(Map<String, Object?>? source, AppLocalizations? l) {
  if (source == null) return null;
  final fallback = source['fallback'] == true;
  if (source['not_averaged'] == true) {
    return l?.sourceTagNotAveraged ?? 'WHOOP · not averaged';
  }
  if (source['no_counterpart'] == true) {
    return l?.sourceTagNoCounterpart ?? 'WHOOP · no Garmin equivalent';
  }
  return switch (source['origin']) {
    'average' => l?.sourceTagAverage ?? 'Avg WHOOP + Garmin',
    'band' => fallback
        ? (l?.sourceTagWhoopNoGarmin ?? 'WHOOP · no Garmin value')
        : (l?.sourceTagWhoop ?? 'WHOOP'),
    'garminOurs' => fallback
        ? (l?.sourceTagGarminNoWhoop ?? 'Garmin · no WHOOP value')
        : (l?.sourceTagGarmin ?? 'Garmin'),
    'garminDevice' => fallback
        ? (l?.sourceTagWatchNoWhoop ?? 'Garmin watch · no WHOOP value')
        : (l?.sourceTagWatch ?? 'Garmin watch'),
    _ => null,
  };
}

/// [sourceTagLabel] as a small caption, or nothing.
class SourceTag extends StatelessWidget {
  final Map<String, Object?>? source;
  final TextAlign align;
  const SourceTag(this.source, {super.key, this.align = TextAlign.start});

  @override
  Widget build(BuildContext c) {
    final t = sourceTagLabel(source, AppLocalizations.of(c));
    if (t == null) return const SizedBox.shrink();
    final p = P.of(c);
    return Text(t,
        key: const ValueKey('source-tag'),
        textAlign: align,
        maxLines: 2,
        style: F.cap.copyWith(color: p.ink3));
  }
}
