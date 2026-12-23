import 'package:flutter/material.dart';

import '../data/event_repository.dart';
import '../data/settings_repository.dart';
import '../models/calendar_event.dart';
import '../models/dates.dart' show daysTouched;
import '../models/wording.dart';
import '../sync/sync_reconciler.dart';
import '../theme/tokens.dart';
import '../widgets/event_list.dart' show formatTimeOfDay;
import '../widgets/tap_fade.dart';

/// Shown when a sync finds events that two devices changed independently.
/// Nothing is merged or guessed (ARCHITECTURE.md): the two devices'
/// versions sit side by side, and the user picks one of each pair.
///
/// Each pair starts on its newest version, which says "Newest" inside its
/// box, so it is plain why that one is chosen. A tap on the other version
/// chooses it instead; a tap on a device's name chooses all of that
/// device's versions. Settle writes the choices, the same word as on the
/// calendar's conflict bar.
///
/// Pops with `true` once the choices are written. Leaving any other way
/// changes nothing, and the same conflicts come back on the next sync.
class ConflictResolutionScreen extends StatefulWidget {
  final EventRepository repo;
  final SettingsRepository settings;
  final ReconcileResult result;

  const ConflictResolutionScreen({
    super.key,
    required this.repo,
    required this.settings,
    required this.result,
  });

  /// Opens the screen; true once the user has settled the conflicts.
  static Future<bool> show(
    BuildContext context, {
    required EventRepository repo,
    required SettingsRepository settings,
    required ReconcileResult result,
  }) async {
    final settled = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ConflictResolutionScreen(
          repo: repo,
          settings: settings,
          result: result,
        ),
      ),
    );
    return settled == true;
  }

  @override
  State<ConflictResolutionScreen> createState() =>
      _ConflictResolutionScreenState();
}

class _ConflictResolutionScreenState extends State<ConflictResolutionScreen> {
  late final List<SyncConflict> _conflicts = widget.result.conflicts;

  /// One entry per conflict: true keeps this device's version. Each pair
  /// starts on its newest.
  late final List<bool> _keepLocal = [
    for (final conflict in _conflicts) conflict.localIsNewest,
  ];

  bool _busy = false;

  String get _localName => widget.settings.deviceName;

  /// Sync files from before 0.3 carry no name, and two devices left on
  /// the default would both read "My phone".
  String get _peerName {
    final name = widget.result.peerDeviceName;
    if (name == null || name.isEmpty || name == _localName) {
      return 'Other device';
    }
    return name;
  }

  void _choose(int index, bool keepLocal) {
    setState(() => _keepLocal[index] = keepLocal);
  }

  void _chooseAll(bool keepLocal) {
    setState(() => _keepLocal.fillRange(0, _keepLocal.length, keepLocal));
  }

  Future<void> _settle() async {
    setState(() => _busy = true);
    try {
      for (var i = 0; i < _conflicts.length; i++) {
        final conflict = _conflicts[i];
        await widget.repo.resolveConflict(
          keep: _keepLocal[i] ? conflict.local : conflict.incoming,
          other: _keepLocal[i] ? conflict.incoming : conflict.local,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not settle: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _conflicts.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(count == 1 ? '1 conflict' : '$count conflicts'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Insets.md, Insets.md, Insets.md, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _ColumnHeader(
                      name: _localName,
                      caption: 'This device',
                      onTap: _busy ? null : () => _chooseAll(true),
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  Expanded(
                    child: _ColumnHeader(
                      name: _peerName,
                      onTap: _busy ? null : () => _chooseAll(false),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Insets.sm),
            const Divider(),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(Insets.md),
                itemCount: count,
                separatorBuilder: (_, __) => const SizedBox(height: Insets.sm),
                itemBuilder: (context, index) => _row(index),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(Insets.md),
              child: FilledButton(
                onPressed: _busy ? null : _settle,
                child: const Text('Settle'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(int index) {
    final conflict = _conflicts[index];
    final keepLocal = _keepLocal[index];
    final bool localIsNewest = conflict.localIsNewest;
    // A tie (the same minute on both clocks) names neither newest.
    final bool tie =
        conflict.local.updatedAt.isAtSameMomentAs(conflict.incoming.updatedAt);
    // IntrinsicHeight so the two versions of one event are equally tall
    // however differently their text wraps.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _VersionCell(
              event: conflict.local,
              kept: keepLocal,
              newest: !tie && localIsNewest,
              use24HourTime: widget.settings.use24HourTime,
              onTap: _busy ? null : () => _choose(index, true),
            ),
          ),
          const SizedBox(width: Insets.sm),
          Expanded(
            child: _VersionCell(
              event: conflict.incoming,
              kept: !keepLocal,
              newest: !tie && !localIsNewest,
              use24HourTime: widget.settings.use24HourTime,
              onTap: _busy ? null : () => _choose(index, false),
            ),
          ),
        ],
      ),
    );
  }
}

/// A device's name over its column of versions; a tap chooses all of
/// them.
class _ColumnHeader extends StatelessWidget {
  final String name;
  final String? caption;
  final VoidCallback? onTap;

  const _ColumnHeader({required this.name, this.caption, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final String? caption = this.caption;
    return TapFade(
      onTap: onTap,
      semanticLabel: 'Keep every version from $name',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Insets.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
            ),
            if (caption != null)
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.ink2),
              ),
          ],
        ),
      ),
    );
  }
}

/// One device's version of a conflicting event. The kept one is a plate
/// with a heavy outline and a tick; the newest says so at its top.
class _VersionCell extends StatelessWidget {
  final CalendarEvent event;
  final bool kept;
  final bool newest;
  final bool? use24HourTime;
  final VoidCallback? onTap;

  const _VersionCell({
    required this.event,
    required this.kept,
    required this.newest,
    required this.use24HourTime,
    required this.onTap,
  });

  String get _title {
    if (event.deleted) return 'Deleted';
    return event.title.isEmpty ? 'Untitled' : event.title;
  }

  /// Everything the two versions can differ in, so that two different ones
  /// never look the same.
  List<String> _details(BuildContext context) {
    if (event.deleted) return const [];
    final start = event.startAt.toLocal();
    final end = event.endAt.toLocal();
    final (DateTime first, DateTime last) =
        daysTouched(event.startAt, event.endAt);
    final bool multiDay = last.isAfter(first);
    final String when;
    if (event.allDay) {
      when = multiDay ? dateRange(first, last) : longDate(first);
    } else {
      final from = formatTimeOfDay(context, start, use24HourTime);
      final to = formatTimeOfDay(context, end, use24HourTime);
      when = multiDay
          ? '${longDate(start)}, $from – ${longDate(end)}, $to'
          : '${longDate(start)}, $from–$to';
    }
    final location = event.location;
    final description = event.description;
    final rule = event.recurrence;
    final skipped = event.exdates.length;
    return [
      when,
      if (rule != null) describeRepeat(rule, start),
      if (skipped > 0) skipped == 1 ? '1 date skipped' : '$skipped dates skipped',
      if (location != null && location.isNotEmpty) location,
      if (description != null && description.isNotEmpty) description,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final edited = event.updatedAt.toLocal();
    final editedText = 'Edited ${edited.day} ${monthNames[edited.month - 1]}, '
        '${formatTimeOfDay(context, edited, use24HourTime)}';

    return TapFade(
      onTap: onTap,
      selected: kept,
      child: Container(
        padding: const EdgeInsets.all(12),
        // The kept version is a plate with a heavy outline and a tick. The
        // other stays fully readable: it is what you are judging.
        decoration: BoxDecoration(
          color: kept ? c.surface : Colors.transparent,
          border: kept
              ? Border.all(color: c.ink, width: 2)
              : Border.all(color: c.ink3),
        ),
        child: Padding(
          // Both outlines take the same room, so the text doesn't shift
          // when the choice does.
          padding: EdgeInsets.all(kept ? 0 : 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Always this line, empty in the older version, so the two
              // titles sit level.
              SizedBox(
                height: 20,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        newest ? 'Newest' : '',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    if (kept) Icon(Icons.check, size: 18, color: c.ink),
                  ],
                ),
              ),
              const SizedBox(height: Insets.xs),
              Text(
                _title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
              ),
              for (final line in _details(context))
                Text(
                  line,
                  style: TextStyle(fontSize: 13, color: c.ink2, height: 1.4),
                ),
              const SizedBox(height: Insets.xs),
              Text(
                editedText,
                style: TextStyle(
                  fontSize: 12,
                  color: c.ink2,
                  fontFeatures: tabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
