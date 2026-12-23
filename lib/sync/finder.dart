/// Finding a paired device that has moved to another address on the
/// local network, without either device announcing itself.
///
/// Only when a sync can't reach a paired device where it was last seen,
/// or when the user presses "Find devices", this device asks the
/// local network once: "where are you?". The question is one small UDP
/// broadcast holding a fresh random number, the time, and for each device
/// being looked for a short tag. A tag is an HMAC: a keyed hash of the
/// number and the time, made with the secret the two devices have shared
/// since pairing. Nothing in it is encrypted, because nothing in it is
/// secret: the secret itself never travels, and without it a tag can be
/// neither recognised nor made.
///
/// Every open Klhyeti checks each tag against the secrets of its own
/// pairings. The one device that recognises a tag answers, to the asker
/// alone, with a proof made the same way from the asker's number. The
/// asker checks the proof and takes the address the answer came from.
/// The sync that follows is the usual one, over TLS with the pinned
/// certificate, so a wrong address can't lead to the wrong device.
///
/// Nothing on the network names a device, and no two questions look
/// alike, so nobody else there can tell which devices these are or follow
/// one from network to network. Old questions, sent again later by
/// someone who kept them, are refused: they carry their time.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

import '../data/peer_repository.dart';
import '../models/revision.dart' show randomBytes;
import 'lan_address.dart';
import 'wire.dart' show sameBytes;

/// The finder's UDP port: the sync port's number (UDP and TCP ports are
/// separate, so the two don't clash).
const int finderPort = defaultSyncPort;

/// How long the asker waits for answers.
const Duration finderWait = Duration(milliseconds: 1500);

/// How far apart two devices' clocks may be for a question to count.
const Duration finderClockSlack = Duration(minutes: 5);

/// Broadcast over Wi-Fi goes out once, unacknowledged, and is often lost:
/// the question goes out again after each of these.
const List<Duration> _repeats = [
  Duration(milliseconds: 300),
  Duration(milliseconds: 700),
];

const String _askLabel = 'klhyeti find ask 1';
const String _answerLabel = 'klhyeti find answer 1';
const int _nonceBytes = 16;
const int _tagBytes = 8;
const int _proofBytes = 16;
const int _maxTags = 16;
const int _maxPacket = 1024;

/// At most this many answers in any [_answerWindow]: a question copied
/// and sent again under another sender's address can't turn a device
/// into a source of noise.
const int _answerBudget = 20;
const Duration _answerWindow = Duration(seconds: 10);

Uint8List _hmac(Uint8List key, String message) {
  final mac = pc.HMac(pc.SHA256Digest(), 64)..init(pc.KeyParameter(key));
  return mac.process(Uint8List.fromList(utf8.encode(message)));
}

/// The tag that asks for the device sharing [secret], in a question with
/// [nonce] (as sent: base64) asked at [at] (seconds since 1970, UTC).
Uint8List findTag(Uint8List secret, String nonce, int at) =>
    _hmac(secret, '$_askLabel|$nonce|$at').sublist(0, _tagBytes);

/// The proof in an answer to a question with [nonce], from the device
/// sharing [secret].
Uint8List findProof(Uint8List secret, String nonce) =>
    _hmac(secret, '$_answerLabel|$nonce').sublist(0, _proofBytes);

/// Where a question goes: every local network this device is on, by that
/// network's broadcast address, and the broadcast address of whichever
/// network the system sends to by default. Dart doesn't give the network
/// mask, so each network is taken to be the usual home size, its first
/// three numbers shared; on a larger one the default broadcast still
/// reaches it.
Future<List<InternetAddress>> broadcastTargets() async {
  final targets = <String>{'255.255.255.255'};
  for (final address in await localLanAddresses()) {
    final parts = address.split('.');
    if (parts.length == 4) {
      targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    }
  }
  return [for (final target in targets) InternetAddress(target)];
}

/// Asks where paired devices are, and answers when they ask.
class DeviceFinder {
  /// This device's paired devices, read afresh for each question.
  final Future<List<PairedDevice>> Function() paired;

  /// The port questions are answered on, and sent to.
  final int port;
  final DateTime Function() _clock;

  DeviceFinder({
    required this.paired,
    this.port = finderPort,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  RawDatagramSocket? _socket;
  Timer? _reopening;

  /// Counts closings, so that a [listen] still waiting for its socket when
  /// [close] is called lets the socket go instead of answering after all.
  int _closings = 0;

  /// This device's own questions, still waiting: when one comes back to
  /// it from the network, it is not answered.
  final Set<String> _asking = {};
  final List<DateTime> _answered = [];

  /// The port this device answers on, once answering; null before.
  int? get listeningPort => _socket?.port;

  /// Starts answering questions. If the port is taken, this device goes
  /// unanswered, and can still ask.
  ///
  /// Dart closes a socket at its first error, and one answer that can't be
  /// delivered is enough (on Windows, one to a device that has just stopped
  /// waiting). So a socket lost that way is opened again a moment later.
  Future<void> listen({InternetAddress? host}) async {
    if (_socket != null) return;
    final int closings = _closings;
    try {
      final socket =
          await RawDatagramSocket.bind(host ?? InternetAddress.anyIPv4, port);
      if (closings != _closings || _socket != null) {
        socket.close();
        return;
      }
      _socket = socket;
      void lost() {
        if (!identical(_socket, socket)) return;
        _socket = null;
        _reopening = Timer(
            const Duration(seconds: 1), () => unawaited(listen(host: host)));
      }

      _hear(socket, (datagram) => unawaited(_answer(socket, datagram)),
          lost: lost);
    } on SocketException {
      // Another program has the port.
    }
  }

  void close() {
    _closings++;
    _reopening?.cancel();
    final socket = _socket;
    _socket = null;
    socket?.close();
  }

  /// Hands [heard] every packet [socket] receives, until it closes, by an
  /// error or otherwise; then calls [lost].
  static void _hear(RawDatagramSocket socket, void Function(Datagram) heard,
      {void Function()? lost}) {
    socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        for (var datagram = socket.receive();
            datagram != null;
            datagram = socket.receive()) {
          heard(datagram);
        }
      },
      onError: (Object _) => lost?.call(),
      onDone: lost,
    );
  }

  Future<void> _answer(RawDatagramSocket socket, Datagram datagram) async {
    final question = _Question.parse(datagram.data);
    if (question == null || _asking.contains(question.nonce)) return;
    if (!isPrivateLanAddress(datagram.address)) return;
    final DateTime now = _clock();
    // In seconds, as sent: any number a packet holds compares safely.
    final int age = now.millisecondsSinceEpoch ~/ 1000 - question.at;
    final int slack = finderClockSlack.inSeconds;
    if (age > slack || age < -slack) return;

    final List<PairedDevice> devices;
    try {
      devices = await paired();
    } catch (_) {
      // The pairings can't be read just now (the app is closing, say).
      return;
    }
    for (final peer in devices) {
      final tag = findTag(peer.secret, question.nonce, question.at);
      if (!question.tags.any((t) => sameBytes(t, tag))) continue;
      if (!_spend(now) || !identical(_socket, socket)) return;
      try {
        socket.send(
          _encode({
            't': 'here',
            'v': 1,
            'n': question.nonce,
            'p': base64.encode(findProof(peer.secret, question.nonce)),
          }),
          datagram.address,
          datagram.port,
        );
      } on SocketException {
        // The asker can't be sent to from here; it will hear from no one.
      }
      return;
    }
  }

  bool _spend(DateTime now) {
    _answered.removeWhere((t) => now.difference(t) > _answerWindow);
    if (_answered.length >= _answerBudget) return false;
    _answered.add(now);
    return true;
  }

  /// Asks where [devices] are. Returns, by device id, the address of each
  /// one that answered within [within], and returns early once all have.
  /// [to] replaces the broadcast addresses, for tests.
  Future<Map<String, InternetAddress>> find(
    List<PairedDevice> devices, {
    Duration within = finderWait,
    List<InternetAddress>? to,
  }) async {
    if (devices.isEmpty) return const {};
    final String nonce = base64.encode(randomBytes(_nonceBytes));
    final int at = _clock().millisecondsSinceEpoch ~/ 1000;
    final Uint8List question = _encode({
      't': 'where',
      'v': 1,
      'n': nonce,
      'at': at,
      'k': [
        for (final device in devices.take(_maxTags))
          base64.encode(findTag(device.secret, nonce, at)),
      ],
    });

    final found = <String, InternetAddress>{};
    final allFound = Completer<void>();
    void heard(Datagram datagram) {
      final answer = _Answer.parse(datagram.data);
      if (answer == null || answer.nonce != nonce) return;
      if (!isPrivateLanAddress(datagram.address)) return;
      for (final device in devices) {
        if (found.containsKey(device.deviceId)) continue;
        if (sameBytes(answer.proof, findProof(device.secret, nonce))) {
          found[device.deviceId] = datagram.address;
        }
      }
      if (found.length == devices.length && !allFound.isCompleted) {
        allFound.complete();
      }
    }

    // A socket for each network asked: Dart closes one that fails to send,
    // and a network that can't be reached (the default one, on a phone
    // that is itself the hotspot) must not end the asking on the others.
    final askers = <(RawDatagramSocket, InternetAddress)>[];
    void ask() {
      for (final (socket, target) in askers) {
        try {
          socket.send(question, target, port);
        } on SocketException {
          // That network can't be reached from here just now.
        }
      }
    }

    final timers = <Timer>[];
    _asking.add(nonce);
    try {
      for (final target in to ?? await broadcastTargets()) {
        final socket =
            await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        askers.add((socket, target));
        socket.broadcastEnabled = true;
        _hear(socket, heard);
      }
      ask();
      for (final delay in _repeats) {
        timers.add(Timer(delay, ask));
      }
      await allFound.future.timeout(within, onTimeout: () {});
    } on SocketException {
      // No socket to ask with: nothing found.
    } finally {
      for (final timer in timers) {
        timer.cancel();
      }
      for (final (socket, _) in askers) {
        socket.close();
      }
      _asking.remove(nonce);
    }
    return found;
  }
}

Uint8List _encode(Map<String, Object?> message) =>
    Uint8List.fromList(utf8.encode(jsonEncode(message)));

Map<String, Object?>? _decode(Uint8List data) {
  if (data.length > _maxPacket) return null;
  try {
    final Object? value = jsonDecode(utf8.decode(data));
    return value is Map<String, Object?> ? value : null;
  } on FormatException {
    return null;
  }
}

Uint8List? _bytes(Object? text, int length) {
  if (text is! String) return null;
  try {
    final Uint8List bytes = base64.decode(text);
    return bytes.length == length ? bytes : null;
  } on FormatException {
    return null;
  }
}

class _Question {
  final String nonce;
  final int at;
  final List<Uint8List> tags;

  const _Question(this.nonce, this.at, this.tags);

  static _Question? parse(Uint8List data) {
    final message = _decode(data);
    if (message == null || message['t'] != 'where' || message['v'] != 1) {
      return null;
    }
    final Object? nonce = message['n'];
    final Object? at = message['at'];
    final Object? list = message['k'];
    if (nonce is! String || _bytes(nonce, _nonceBytes) == null) return null;
    if (at is! int || list is! List || list.length > _maxTags) return null;
    final tags = <Uint8List>[];
    for (final Object? item in list) {
      final Uint8List? tag = _bytes(item, _tagBytes);
      if (tag == null) return null;
      tags.add(tag);
    }
    return _Question(nonce, at, tags);
  }
}

class _Answer {
  final String nonce;
  final Uint8List proof;

  const _Answer(this.nonce, this.proof);

  static _Answer? parse(Uint8List data) {
    final message = _decode(data);
    if (message == null || message['t'] != 'here' || message['v'] != 1) {
      return null;
    }
    final Object? nonce = message['n'];
    final Uint8List? proof = _bytes(message['p'], _proofBytes);
    if (nonce is! String || proof == null) return null;
    return _Answer(nonce, proof);
  }
}
