import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/event_repository.dart';
import '../data/peer_repository.dart';
import '../data/settings_repository.dart';
import 'direct_sync.dart';
import 'finder.dart';
import 'lan_address.dart';
import 'sync_reconciler.dart';

/// What one press of Sync, or one automatic sync, came to.
class SyncReport {
  final List<DirectSyncOutcome> synced;
  final List<String> unreachable;
  final List<String> failed;
  final bool alreadyRunning;

  const SyncReport({
    this.synced = const [],
    this.unreachable = const [],
    this.failed = const [],
    this.alreadyRunning = false,
  });

  /// One or two sentences for a snackbar.
  String describe() {
    if (alreadyRunning) return 'A sync is already running.';
    final parts = <String>[];
    if (synced.isNotEmpty) {
      parts.add('Synced with ${quotedNames(synced.map((o) => o.peerName))}.');
    }
    final left = [
      for (final o in synced)
        if (o.unsettled != null) o.peerName,
    ];
    if (left.isNotEmpty) {
      parts.add('Conflicts with ${quotedNames(left)} left for later.');
    }
    if (unreachable.isNotEmpty) {
      parts.add('Couldn\'t reach ${quotedNames(unreachable)}: Klhyeti has to '
          'be open there, on the same network.');
    }
    parts.addAll(failed);
    return parts.isEmpty ? 'Nothing to sync with.' : parts.join(' ');
  }
}

/// '"Phone"', '"Phone" and "Laptop"', '"A", "B" and "C"'.
String quotedNames(Iterable<String> names) {
  final list = [for (final name in names) '"$name"'];
  if (list.length < 2) return list.join();
  return '${list.sublist(0, list.length - 1).join(', ')} and ${list.last}';
}

/// Direct sync for the whole app, for as long as it runs.
///
/// While Klhyeti is open (on Android: in the foreground) and at least one
/// device is paired, it listens for syncs from paired devices. Nothing
/// else can sync with it: a caller must show the shared secret, and only
/// local network addresses are accepted.
///
/// [syncAll] syncs with every paired device it can reach, at the address
/// each was last seen at, or, for one not there, wherever it answers from
/// when the local network is asked ([find], lib/sync/finder.dart). While
/// listening, this device answers such questions from its own paired
/// devices. With automatic sync on, syncing also happens when
/// the app opens and a few seconds after each change made on this device.
/// Automatic syncs never interrupt with the conflict screen: conflicts
/// are kept in [unsettledWith] for the calendar to point out. One that
/// can't reach a device tries again a little later, twice more, since a
/// phone just unlocked is often still finding its Wi-Fi.
///
/// One sync runs at a time. A device that is busy answers "busy", and the
/// caller lets go, waits a random moment and tries again, so two devices
/// that start at the same instant don't keep refusing each other.
class SyncService extends ChangeNotifier {
  final EventRepository repo;
  final SettingsRepository settings;
  final PeerRepository peers;

  SyncService({
    required this.repo,
    required this.settings,
    required this.peers,
  });

  SecureServerSocket? _server;
  StreamSubscription<SecureSocket>? _incoming;
  List<String> _addresses = const [];
  bool _starting = false;
  bool _active = false;
  bool _pausedForPairing = false;
  bool _busy = false;
  bool _autoSyncWasOn = false;
  Timer? _afterEdit;
  Timer? _retry;
  int _retriesDone = 0;
  final Map<String, ReconcileResult> _unsettled = {};
  final Random _random = Random();
  late final DeviceFinder _finder = DeviceFinder(paired: peers.all);

  static const Duration _editDelay = Duration(seconds: 4);
  static const Duration _connectTimeout = Duration(seconds: 4);

  /// After an automatic sync that couldn't reach a paired device (or found
  /// another sync running): wait this long and try again, then the next,
  /// then wait for the next reason to sync.
  static const List<Duration> _retryDelays = [
    Duration(seconds: 15),
    Duration(minutes: 1),
  ];

  bool get listening => _server != null;
  List<String> get addresses => _addresses;
  bool get busy => _busy;

  /// Devices with conflicts an automatic sync found and left, by name.
  List<String> get unsettledWith => [
        for (final result in _unsettled.values)
          result.peerDeviceName ?? 'another device',
      ];

  Future<void> start() async {
    _active = true;
    _autoSyncWasOn = settings.autoSync;
    repo.edits.addListener(_onLocalEdit);
    settings.addListener(_onSettingsChanged);
    await refresh();
    unawaited(_autoSync());
  }

  @override
  void dispose() {
    _afterEdit?.cancel();
    _retry?.cancel();
    repo.edits.removeListener(_onLocalEdit);
    settings.removeListener(_onSettingsChanged);
    _incoming?.cancel();
    _server?.close();
    _finder.close();
    unawaited(_hearBroadcasts(false));
    super.dispose();
  }

  /// Android only: the app went to the background, or came back. A
  /// background app can't be relied on to keep a socket open, so it
  /// stops listening until it is back.
  Future<void> setActive(bool active) async {
    if (active == _active) return;
    _active = active;
    if (active) {
      await refresh();
      unawaited(_autoSync());
    } else {
      _afterEdit?.cancel();
      _retry?.cancel();
      await _stopListening();
      notifyListeners();
    }
  }

  /// Listens, or stops, to match the paired devices, and reads this
  /// device's addresses afresh: a change of network gives it new ones,
  /// while the listening socket, open on all of them, carries on. Call
  /// after pairing or removing a device, and when showing the addresses.
  Future<void> refresh() async {
    final paired = await peers.all();
    _forgetUnpaired(paired);
    if (paired.isEmpty || !_active || _pausedForPairing) {
      await _stopListening();
    } else {
      await _startListening();
      _addresses = await localLanAddresses();
    }
    notifyListeners();
  }

  /// The pairing screen listens on the same port while it is open.
  Future<void> pauseForPairing() async {
    _pausedForPairing = true;
    await _stopListening();
    notifyListeners();
  }

  Future<void> resumeAfterPairing() async {
    _pausedForPairing = false;
    await refresh();
  }

  /// Syncs with every paired device that answers. [settle], when given,
  /// is shown each device's conflicts in turn (the user pressed Sync and
  /// is there to answer); left out, conflicts wait.
  ///
  /// A device not at the address it was last seen at is looked for on the
  /// local network ([find]) and, if it answers, synced with there.
  Future<SyncReport> syncAll({
    Future<bool> Function(ReconcileResult result)? settle,
  }) async {
    if (_busy) return const SyncReport(alreadyRunning: true);
    _setBusy(true);
    final synced = <DirectSyncOutcome>[];
    final unreachable = <String>[];
    final failed = <String>[];

    // False when nothing that is [peer] answered at [endpoint]: nothing at
    // all, or something else (its certificate was not the pinned one).
    Future<bool> reached(PairedDevice peer, LanEndpoint endpoint) async {
      try {
        synced.add(await _syncOne(peer, endpoint, settle));
      } on DirectSyncBusy {
        unreachable.add(peer.name);
      } on DirectSyncFailure catch (e) {
        failed.add('"${peer.name}": ${e.message}');
      } on IOException {
        return false;
      } on TimeoutException {
        return false;
      } on Exception {
        // Nothing expected; said, rather than left to end the other
        // devices' syncs along with this one.
        failed.add('"${peer.name}": the sync broke off.');
      }
      return true;
    }

    try {
      final paired = await peers.all();
      _forgetUnpaired(paired);
      final missing = <PairedDevice>[];
      for (final peer in paired) {
        final String? address = peer.address;
        final endpoint = address == null ? null : parseLanEndpoint(address);
        if (endpoint == null || !await reached(peer, endpoint)) {
          missing.add(peer);
        }
      }
      if (missing.isNotEmpty) {
        final found = await find(missing);
        for (final peer in missing) {
          final String? address = found[peer.deviceId];
          final endpoint = address == null ? null : parseLanEndpoint(address);
          if (endpoint == null || !await reached(peer, endpoint)) {
            unreachable.add(peer.name);
          }
        }
      }
    } finally {
      _setBusy(false);
    }
    return SyncReport(
      synced: synced,
      unreachable: unreachable,
      failed: failed,
    );
  }

  /// Asks the local network where [devices] are (every paired device when
  /// left out), and remembers the address each that answers is at now.
  /// Returns those addresses, by device id. Takes about a second and a
  /// half when some don't answer.
  Future<Map<String, String>> find([List<PairedDevice>? devices]) async {
    final List<PairedDevice> looking = devices ?? await peers.all();
    final found = await _finder.find(looking);
    final addresses = <String, String>{};
    for (final entry in found.entries) {
      final String address = entry.value.address;
      await peers.setAddress(entry.key, address);
      addresses[entry.key] = address;
    }
    return addresses;
  }

  /// Syncs with one device at an address the user gave. Throws as
  /// [syncWithPeer] does, and [DirectSyncBusy] if a sync is already
  /// running here.
  Future<DirectSyncOutcome> syncWith(
    PairedDevice peer,
    LanEndpoint endpoint, {
    Future<bool> Function(ReconcileResult result)? settle,
  }) async {
    if (_busy) throw const DirectSyncBusy();
    _setBusy(true);
    try {
      final outcome = await _syncOne(peer, endpoint, settle);
      await peers.setAddress(peer.deviceId, _format(endpoint));
      return outcome;
    } finally {
      _setBusy(false);
    }
  }

  // --- Internals ----------------------------------------------------------

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }

  /// Drops the conflicts left with devices that are no longer paired. A
  /// removed device can't be synced with again, so its conflicts could
  /// never be settled, and the calendar would point them out for ever.
  void _forgetUnpaired(List<PairedDevice> paired) {
    final ids = {for (final peer in paired) peer.deviceId};
    final int before = _unsettled.length;
    _unsettled.removeWhere((id, _) => !ids.contains(id));
    if (_unsettled.length != before) notifyListeners();
  }

  String _format(LanEndpoint endpoint) => endpoint.port == defaultSyncPort
      ? endpoint.address.address
      : '${endpoint.address.address}:${endpoint.port}';

  /// One device, with the busy-retry dance. Call with [_busy] set.
  Future<DirectSyncOutcome> _syncOne(
    PairedDevice peer,
    LanEndpoint endpoint,
    Future<bool> Function(ReconcileResult result)? settle,
  ) async {
    for (var attempt = 0;; attempt++) {
      try {
        final outcome = await syncWithPeer(
          repo: repo,
          deviceName: settings.deviceName,
          peer: peer,
          endpoint: endpoint,
          settle: settle,
          connectTimeout: _connectTimeout,
        );
        final unsettled = outcome.unsettled;
        if (unsettled == null) {
          _unsettled.remove(peer.deviceId);
        } else {
          _unsettled[peer.deviceId] = unsettled;
        }
        return outcome;
      } on DirectSyncBusy {
        if (attempt == 2) rethrow;
        // Both devices may have started at the same instant. Let go, so
        // the other's sync can come in, and try again a moment later.
        _setBusy(false);
        await Future<void>.delayed(
            Duration(milliseconds: 800 + _random.nextInt(2400)));
        while (_busy) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        _setBusy(true);
      }
    }
  }

  void _onLocalEdit() {
    if (!settings.autoSync || !_active) return;
    _afterEdit?.cancel();
    _afterEdit = Timer(_editDelay, _autoSync);
  }

  void _onSettingsChanged() {
    final on = settings.autoSync;
    if (on && !_autoSyncWasOn) unawaited(_autoSync());
    _autoSyncWasOn = on;
  }

  /// An automatic sync, for any of its reasons: opening, coming back to
  /// the foreground, being turned on, a change made here. Never asks
  /// anything. If a paired device couldn't be reached, or another sync
  /// was already running (which may have started before the change), it
  /// tries again after each of [_retryDelays]; a new reason to sync
  /// starts that count again.
  Future<void> _autoSync({bool retrying = false}) async {
    if (!settings.autoSync || !_active) return;
    _retry?.cancel();
    if (!retrying) _retriesDone = 0;
    final report = await syncAll();
    final bool missed = report.alreadyRunning || report.unreachable.isNotEmpty;
    if (!missed || !_active || _retriesDone >= _retryDelays.length) return;
    _retry = Timer(_retryDelays[_retriesDone++],
        () => unawaited(_autoSync(retrying: true)));
  }

  Future<void> _startListening() async {
    if (_server != null || _starting) return;
    _starting = true;
    try {
      final identity = await peers.identity();
      // The pairing screen lets go of the port a moment after it closes,
      // so the first tries can find it still taken.
      for (var attempt = 0;
          attempt < 6 && _server == null && _active && !_pausedForPairing;
          attempt++) {
        try {
          final server = await SecureServerSocket.bind(
            InternetAddress.anyIPv4,
            defaultSyncPort,
            identity.serverContext(),
          );
          if (!_active || _pausedForPairing) {
            await server.close();
            return;
          }
          _server = server;
          // A connection that fails its TLS handshake arrives as an error
          // on this stream; listening carries on.
          _incoming = server.listen(_onIncoming, onError: (Object _) {});
          // And, as long as it listens, it answers paired devices asking
          // where it is.
          await _finder.listen();
          if (_finder.listeningPort != null) {
            unawaited(_hearBroadcasts(true));
          }
        } on SocketException {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    } catch (_) {
      // Not listening is not fatal: this device can still start a sync.
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<void> _stopListening() async {
    final incoming = _incoming;
    final server = _server;
    _incoming = null;
    _server = null;
    _addresses = const [];
    _finder.close();
    unawaited(_hearBroadcasts(false));
    await incoming?.cancel();
    await server?.close();
  }

  /// Android's Wi-Fi drops broadcasts, paired devices' questions among
  /// them, unless some app holds a "multicast lock" (tool/MainActivity.kt).
  /// It is held while this device answers, and only then.
  static const MethodChannel _wifi = MethodChannel('klhyeti/wifi');

  Future<void> _hearBroadcasts(bool hear) async {
    if (!Platform.isAndroid) return;
    try {
      await _wifi.invokeMethod<void>(hear ? 'hold' : 'release');
    } on PlatformException {
      // No Wi-Fi, or not allowed: questions go unheard, syncing still works.
    } on MissingPluginException {
      // Built without tool/MainActivity.kt.
    }
  }

  Future<void> _onIncoming(SecureSocket socket) async {
    bool local;
    try {
      local = isPrivateLanAddress(socket.remoteAddress);
    } catch (_) {
      local = false;
    }
    if (!local) {
      socket.destroy();
      return;
    }
    var serving = false;
    try {
      final outcome = await serveSync(
        socket: socket,
        repo: repo,
        deviceName: settings.deviceName,
        peers: peers,
        begin: () {
          if (_busy) return false;
          serving = true;
          _setBusy(true);
          return true;
        },
      );
      if (outcome != null) await _forgetSettled(outcome.peerId);
    } catch (_) {
      // Whatever a failed incoming sync had taken in is whole and stays,
      // and the device that started it says to its user that it failed.
    } finally {
      if (serving) _setBusy(false);
    }
  }

  /// Drops the conflicts kept for [peerId] once its user has settled them
  /// over there and the result has arrived here: each event now is, or was
  /// made on top of, the version that was in the way.
  Future<void> _forgetSettled(String peerId) async {
    final kept = _unsettled[peerId];
    if (kept == null) return;
    for (final conflict in kept.conflicts) {
      final now = await repo.getById(conflict.local.id);
      if (now != null &&
          now.rev != conflict.incoming.rev &&
          !now.descendsFrom(conflict.incoming)) {
        return; // still to be settled
      }
    }
    if (_unsettled.remove(peerId) != null) notifyListeners();
  }
}
