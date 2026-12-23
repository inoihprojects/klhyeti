// Finding a paired device that moved, over the loopback address: the
// device asked for answers, nobody else does, and the asker believes only
// a proper answer. The tags and proofs are pinned to values worked out
// separately (Python's hmac), as finder.dart describes them.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:klhyeti/data/peer_repository.dart';
import 'package:klhyeti/sync/finder.dart';

/// A pairing as one device holds it: the other's id, and the secret the
/// two share. Two records with the same [seed] are the two ends of one
/// pairing.
PairedDevice record(String id, int seed) => PairedDevice(
      deviceId: id,
      name: id,
      certDer: Uint8List(1),
      secret: Uint8List.fromList(
          List<int>.generate(32, (i) => (i + seed) % 256)),
    );

/// A port nothing listens on just now, for one test's finder.
Future<int> freePort() async {
  final socket =
      await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final int port = socket.port;
  socket.close();
  return port;
}

final List<InternetAddress> loopback = [InternetAddress.loopbackIPv4];
const Duration short = Duration(milliseconds: 400);

void main() {
  test('tags and proofs are the documented HMACs', () {
    final secret = Uint8List.fromList(List<int>.generate(32, (i) => i));
    const nonce = 'AAAAAAAAAAAAAAAAAAAAAA==';
    expect(findTag(secret, nonce, 1700000000), base64.decode('aYKeBiDYjBk='));
    expect(findProof(secret, nonce),
        base64.decode('1qOMQFWQ6Pt9UlcN+/olXQ=='));
  });

  test('the device asked for answers, from where it is', () async {
    final int port = await freePort();
    final laptop =
        DeviceFinder(paired: () async => [record('phone', 0)], port: port);
    await laptop.listen(host: InternetAddress.loopbackIPv4);
    addTearDown(laptop.close);

    final phone =
        DeviceFinder(paired: () async => [record('laptop', 0)], port: port);
    final found = await phone.find([record('laptop', 0)], to: loopback);
    expect(found.keys, ['laptop']);
    expect(found['laptop']!.address, '127.0.0.1');
  });

  test('a network that can\'t be reached doesn\'t end the asking', () async {
    final int port = await freePort();
    final laptop =
        DeviceFinder(paired: () async => [record('phone', 0)], port: port);
    await laptop.listen(host: InternetAddress.loopbackIPv4);
    addTearDown(laptop.close);

    final phone =
        DeviceFinder(paired: () async => [record('laptop', 0)], port: port);
    // 240.0.0.1 is in a range no network uses.
    final found = await phone.find([record('laptop', 0)],
        to: [InternetAddress('240.0.0.1'), ...loopback]);
    expect(found.keys, ['laptop']);
  });

  test('a device holding no matching secret stays silent', () async {
    final int port = await freePort();
    final stranger =
        DeviceFinder(paired: () async => [record('someone', 7)], port: port);
    await stranger.listen(host: InternetAddress.loopbackIPv4);
    addTearDown(stranger.close);

    final phone = DeviceFinder(paired: () async => [], port: port);
    final found =
        await phone.find([record('laptop', 0)], to: loopback, within: short);
    expect(found, isEmpty);
  });

  test('a device never answers its own question', () async {
    final int port = await freePort();
    // It holds the secret the question is made with, as the asker always
    // does, and hears its own broadcast.
    final me =
        DeviceFinder(paired: () async => [record('laptop', 0)], port: port);
    await me.listen(host: InternetAddress.loopbackIPv4);
    addTearDown(me.close);

    final found =
        await me.find([record('laptop', 0)], to: loopback, within: short);
    expect(found, isEmpty);
  });

  test('a question from too long ago goes unanswered', () async {
    final int port = await freePort();
    // The laptop's clock is ten minutes on: the phone's question looks
    // ten minutes old to it, like one kept and sent again later.
    final laptop = DeviceFinder(
      paired: () async => [record('phone', 0)],
      port: port,
      clock: () => DateTime.now().add(const Duration(minutes: 10)),
    );
    await laptop.listen(host: InternetAddress.loopbackIPv4);
    addTearDown(laptop.close);

    final phone =
        DeviceFinder(paired: () async => [record('laptop', 0)], port: port);
    final found =
        await phone.find([record('laptop', 0)], to: loopback, within: short);
    expect(found, isEmpty);
  });

  test('rubbish on the port is ignored, and answering carries on', () async {
    final int port = await freePort();
    final laptop =
        DeviceFinder(paired: () async => [record('phone', 0)], port: port);
    await laptop.listen(host: InternetAddress.loopbackIPv4);
    addTearDown(laptop.close);

    final noise =
        await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(noise.close);
    for (final junk in [
      [1, 2, 3],
      utf8.encode('{"t":"where","v":1}'),
      utf8.encode('{"t":"where","v":1,"n":"x","at":0,"k":["y"]}'),
      utf8.encode('[1,2,3]'),
    ]) {
      noise.send(junk, InternetAddress.loopbackIPv4, port);
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final phone =
        DeviceFinder(paired: () async => [record('laptop', 0)], port: port);
    final found = await phone.find([record('laptop', 0)], to: loopback);
    expect(found.keys, ['laptop']);
  });
}
