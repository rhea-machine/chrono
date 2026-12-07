import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';

class AlarmTimeShiftDialog extends StatelessWidget {
  const AlarmTimeShiftDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    Widget shiftButton(int minutes) {
      final durationLabel = minutes.abs() == 30
          ? localizations.minutesString(30)
          : localizations.hoursString(minutes.abs() ~/ 60);
      return TextButton(
        onPressed: () => Navigator.pop(context, Duration(minutes: minutes)),
        child: Text('${minutes < 0 ? '−' : '+'} $durationLabel'),
      );
    }

    return AlertDialog(
      title: Text(localizations.shiftAlarmTimesAction),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(localizations.shiftAlarmTimesDescription),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: Text(localizations.shiftAlarmEarlier)),
                Expanded(child: Text(localizations.shiftAlarmLater)),
              ],
            ),
            for (final minutes in [30, 60, 120, 180])
              Row(
                children: [
                  Expanded(child: shiftButton(-minutes)),
                  Expanded(child: shiftButton(minutes)),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(localizations.cancelButton),
        ),
      ],
    );
  }
}
