/// The rows Settings and the screens under it are built from, and the
/// dialog for picking one of a few choices.
///
/// Every row is one target, all the way across: a tap on its words does
/// what a tap on its control does. A row that holds a value changes it
/// in place; only a row that opens something has a chevron.
library;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'tap_fade.dart';

/// A section's label: small and quiet, in sentence case, and marked as a
/// heading for screen readers. Without [inset], for a list that already
/// has its own side margins.
Widget sectionLabel(KlhyetiColors c, String title, {bool inset = true}) {
  final side = inset ? Insets.md : 0.0;
  return Padding(
    padding: EdgeInsets.fromLTRB(side, Insets.lg, side, Insets.sm),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: c.ink2,
        ),
      ),
    ),
  );
}

/// A row that opens something: its title, its current value, a chevron.
Widget tapRow(
  KlhyetiColors c, {
  required String title,
  required String value,
  required VoidCallback onTap,
}) {
  return TapFade(
    onTap: onTap,
    child: Container(
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: TextStyle(fontSize: 15, color: c.ink)),
          ),
          Text(value, style: TextStyle(fontSize: 14, color: c.ink2)),
          const SizedBox(width: Insets.sm),
          Icon(Icons.chevron_right, size: 18, color: c.ink3),
        ],
      ),
    ),
  );
}

/// A row with a switch. A tap anywhere on the row flips it, and a screen
/// reader hears the title with it.
Widget switchRow(
  KlhyetiColors c, {
  required String title,
  required bool value,
  required ValueChanged<bool> onChanged,
}) {
  return MergeSemantics(
    child: TapFade(
      onTap: () => onChanged(!value),
      // The switch itself takes keyboard focus; one stop per row.
      focusable: false,
      child: _rowLayout(
        c,
        title: title,
        control: Switch(value: value, onChanged: onChanged),
      ),
    ),
  );
}

/// A setting with two values, both shown at once, so the choice is seen
/// without opening anything: an outlined pair with the chosen side solid.
/// A tap anywhere on the row flips it, the side already chosen included,
/// so it works like a switch.
Widget pairRow<T>(
  KlhyetiColors c, {
  required String title,
  String? subtitle,
  required T value,
  required Map<T, String> options,
  required ValueChanged<T> onChanged,
}) {
  final List<T> keys = options.keys.toList();
  final T other = keys.firstWhere((key) => key != value);
  return TapFade(
    onTap: () => onChanged(other),
    // Said once, as "Week starts on: Sunday", not word by word.
    semanticLabel: '$title: ${options[value]}',
    child: ExcludeSemantics(
      child: _rowLayout(
        c,
        title: title,
        subtitle: subtitle,
        control: Container(
          height: 40,
          decoration: BoxDecoration(
            border: Border.all(color: c.ink, width: 1.5),
          ),
          // Both halves as wide as the longer label.
          child: IntrinsicWidth(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final key in keys)
                  Expanded(
                    child: Container(
                      color: key == value ? c.ink : Colors.transparent,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        options[key]!,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: key == value ? c.bg : c.ink2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A setting with a few values, written in an outlined box: each tap on
/// the row moves on to the next value, round and round. The value is on
/// show, so there is nothing to open and nothing to find.
Widget cycleRow<T>(
  KlhyetiColors c, {
  required String title,
  required T value,
  required Map<T, String> options,
  required ValueChanged<T> onChanged,
}) {
  final List<T> keys = options.keys.toList();
  final T next = keys[(keys.indexOf(value) + 1) % keys.length];
  return TapFade(
    onTap: () => onChanged(next),
    semanticLabel: '$title: ${options[value]}',
    child: ExcludeSemantics(
      child: _rowLayout(
        c,
        title: title,
        control: Container(
          height: 40,
          // Wide enough for every value, so the box doesn't change size
          // under the finger between taps.
          constraints: const BoxConstraints(minWidth: 104),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: c.ink, width: 1.5),
          ),
          child: Text(
            options[value]!,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
        ),
      ),
    ),
  );
}

/// What every row with a control looks like: title (and a quieter line
/// under it) on the left, the control on the right.
Widget _rowLayout(
  KlhyetiColors c, {
  required String title,
  String? subtitle,
  required Widget control,
}) {
  return Container(
    color: Colors.transparent,
    padding:
        const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.sm),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 15, color: c.ink)),
              if (subtitle != null)
                Text(subtitle, style: TextStyle(fontSize: 13, color: c.ink2)),
            ],
          ),
        ),
        const SizedBox(width: Insets.sm),
        control,
      ],
    ),
  );
}

/// A dialog listing [options], with [current] ticked. Returns the choice
/// wrapped in a record, so that choosing an option whose value is null
/// ("None", "Never") differs from closing the dialog, which returns null.
Future<(T,)?> chooseOne<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> options,
  T? current,
}) {
  return showDialog<(T,)>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(title),
      children: [
        for (final entry in options.entries)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop((entry.key,)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Insets.sm),
              child: Row(
                children: [
                  Icon(
                    Icons.check,
                    size: 18,
                    color: entry.key == current
                        ? context.c.ink
                        : Colors.transparent,
                  ),
                  const SizedBox(width: Insets.md),
                  Expanded(child: Text(entry.value)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
