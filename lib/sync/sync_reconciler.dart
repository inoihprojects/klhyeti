import '../data/event_repository.dart';
import '../models/calendar_event.dart';
import '../models/revision.dart';
import 'sync_payload.dart';

/// A same-id event edited independently on this device and on the peer:
/// neither copy was made on top of the other, so the user has to pick
/// (see ARCHITECTURE.md; this app never silently auto-merges).
class SyncConflict {
  final CalendarEvent local;
  final CalendarEvent incoming;
  const SyncConflict({required this.local, required this.incoming});

  /// Whether this device's version was edited last, by the two devices'
  /// clocks. Only ever a suggestion: the conflict screen starts each pair
  /// on its newest version, and nothing is written until the person
  /// settles. A tie goes to this device.
  bool get localIsNewest => !incoming.updatedAt.isAfter(local.updatedAt);
}

class ReconcileResult {
  /// Who the payload came from.
  final String peerDeviceId;
  final String? peerDeviceName;

  final int inserted;
  final int fastForwarded;
  final int unchanged;
  final List<SyncConflict> conflicts;

  const ReconcileResult({
    required this.peerDeviceId,
    this.peerDeviceName,
    required this.inserted,
    required this.fastForwarded,
    required this.unchanged,
    required this.conflicts,
  });

  int get totalApplied => inserted + fastForwarded;
}

/// What an incoming version of an event is to the one held here, judged by
/// revisions (see revision.dart), never by clocks.
enum _Verdict {
  /// Not known here.
  unknown,

  /// The same revision, or one ours was made on top of: ours stays, and
  /// reaches the other device on its next sync with this one.
  notNewer,

  /// Made on top of ours: it replaces ours.
  newer,

  /// Neither was made on top of the other, but the content agrees: both
  /// made the same edit.
  same,

  /// Neither was made on top of the other: a person has to choose.
  conflict,
}

_Verdict _judge(CalendarEvent? local, CalendarEvent incoming) {
  if (local == null) return _Verdict.unknown;
  if (local.rev == incoming.rev || local.descendsFrom(incoming)) {
    return _Verdict.notNewer;
  }
  if (incoming.descendsFrom(local)) return _Verdict.newer;
  if (local.sameContentAs(incoming)) return _Verdict.same;
  return _Verdict.conflict;
}

/// One version for two that say the same: the content they share, under a
/// revision both devices work out alike ([sharedRevision]), with both of
/// theirs in its history. Whichever of the two a device holds, it takes
/// this one as newer, and later edits on either are recognised as newer.
CalendarEvent _shared(CalendarEvent a, CalendarEvent b) {
  final bool inOrder = a.rev.compareTo(b.rev) <= 0;
  final CalendarEvent first = inOrder ? a : b;
  final CalendarEvent second = inOrder ? b : a;
  return first.copyWith(
    rev: sharedRevision(first.rev, second.rev),
    history: mergeHistories([
      [first.rev, second.rev],
      first.history,
      second.history,
    ]),
  );
}

/// Applies an incoming [SyncPayload] to [repo]: takes what is new here or
/// newer than here, and returns what the user has to settle.
///
/// Unsettled conflicts change nothing, so the next sync finds them again.
Future<ReconcileResult> reconcile(
    EventRepository repo, SyncPayload payload) async {
  var inserted = 0;
  var fastForwarded = 0;
  var unchanged = 0;
  final conflicts = <SyncConflict>[];

  await repo.applySync((held) {
    final versions = <CalendarEvent>[];
    void store(CalendarEvent event) {
      versions.add(event);
      held[event.id] = event;
    }

    for (final incoming in payload.events) {
      final CalendarEvent? local = held[incoming.id];
      switch (_judge(local, incoming)) {
        case _Verdict.unknown:
          store(incoming);
          // An event deleted before this device ever saw it is kept, so
          // the deletion travels on, but nothing here changed.
          if (incoming.deleted) {
            unchanged++;
          } else {
            inserted++;
          }
        case _Verdict.newer:
          store(incoming);
          // Newer without saying anything new (the same edit made twice,
          // already joined on the other device) is no change either.
          if (incoming.sameContentAs(local!)) {
            unchanged++;
          } else {
            fastForwarded++;
          }
        case _Verdict.same:
          store(_shared(local!, incoming));
          unchanged++;
        case _Verdict.notNewer:
          unchanged++;
        case _Verdict.conflict:
          conflicts.add(SyncConflict(local: local!, incoming: incoming));
      }
    }
    return versions;
  });

  return ReconcileResult(
    peerDeviceId: payload.deviceId,
    peerDeviceName: payload.deviceName,
    inserted: inserted,
    fastForwarded: fastForwarded,
    unchanged: unchanged,
    conflicts: conflicts,
  );
}

/// The listening half of a direct sync: [reconcile] again, with everything
/// the connecting device had once it had reconciled what this device sent.
///
/// Nothing is asked here. Versions older than this device's own, conflicts
/// still unsettled, and events edited here while the sync was running are
/// left as they are, and take part in the next sync.
///
/// Returns how many events changed here.
Future<int> acceptMerged(EventRepository repo, SyncPayload merged) async =>
    (await reconcile(repo, merged)).totalApplied;
