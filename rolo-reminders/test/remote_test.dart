import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rolo_reminders/data/item_store.dart';
import 'package:rolo_reminders/models/item.dart';
import 'package:rolo_reminders/remote/client.dart';
import 'package:rolo_reminders/remote/devices.dart';
import 'package:rolo_reminders/remote/protocol.dart';
import 'package:rolo_reminders/remote/server.dart';

void main() {
  group('protocol helpers', () {
    test('pairing codes', () {
      final code = newPairingCode(10);
      expect(code, hasLength(10));
      expect(RegExp(r'^[0-9A-HJKMNP-TV-Z]+$').hasMatch(code), isTrue);
      expect(formatPairingCode('ABCDE12345'), 'ABCDE-12345');
      expect(normalizePairingCode('abcde-1o2il 45'), 'ABCDE1021145');
    });

    test('signatures cover method, path, time, nonce and body', () {
      final key = utf8.encode('k');
      String sign({
        String method = 'POST',
        String path = '/v1/timers',
        int time = 1,
        String nonce = 'n',
        String body = '{}',
      }) => signRequest(
        key,
        method: method,
        path: path,
        timeMs: time,
        nonce: nonce,
        body: utf8.encode(body),
      );
      final base = sign();
      expect(sign(), base);
      expect(sign(method: 'GET'), isNot(base));
      expect(sign(path: '/v1/alarms'), isNot(base));
      expect(sign(time: 2), isNot(base));
      expect(sign(nonce: 'm'), isNot(base));
      expect(sign(body: '{"a":1}'), isNot(base));
    });

    test('invite uri round trip', () {
      const invite = PairingInvite(
        host: '192.168.1.5',
        port: 47823,
        pcId: 'abc',
        pcName: 'Arch box',
        key: 'KEY123',
        otherHosts: ['10.0.0.2'],
      );
      final parsed = PairingInvite.parse(invite.toUri().toString())!;
      expect(parsed.host, '192.168.1.5');
      expect(parsed.port, 47823);
      expect(parsed.pcId, 'abc');
      expect(parsed.pcName, 'Arch box');
      expect(parsed.key, 'KEY123');
      expect(parsed.otherHosts, ['10.0.0.2']);
      expect(PairingInvite.parse('https://example.com'), isNull);
      expect(PairingInvite.parse('rolo://pair?h=x'), isNull);
    });

    test('nonce cache', () {
      final cache = NonceCache(lifetime: const Duration(minutes: 1));
      final t = DateTime(2026);
      expect(cache.use('a', t), isTrue);
      expect(cache.use('a', t), isFalse);
      expect(cache.use('a', t.add(const Duration(minutes: 2))), isTrue);
    });
  });

  group('phone controls PC', () {
    late ItemStore pcStore;
    late DeviceRegistry pcDevices;
    late RemoteServer server;
    late DeviceRegistry phoneDevices;
    late RemoteClient client;
    final changes = <RemoteChange>[];
    final stopped = <String>[];

    setUp(() async {
      changes.clear();
      stopped.clear();
      pcStore = ItemStore();
      pcDevices = DeviceRegistry(defaultName: 'Arch box');
      server = RemoteServer(store: pcStore, devices: pcDevices, port: 0)
        ..onChange = changes.add
        ..onStop = stopped.add;
      await server.start();
      expect(server.state, ServerState.running);
      phoneDevices = DeviceRegistry(defaultName: 'Pixel');
      client = RemoteClient(devices: phoneDevices);
    });

    tearDown(() => server.stop());

    Future<PairedComputer> pairByCode() {
      final session = server.startPairing();
      return client.pair(
        host: '127.0.0.1',
        port: server.boundPort,
        secret: formatPairingCode(session.code).toLowerCase(),
        viaQr: false,
      );
    }

    test('info is open, everything else needs pairing', () async {
      final info = await client.info('127.0.0.1', server.boundPort);
      expect(info['app'], RoloProtocol.app);
      expect(info['name'], 'Arch box');

      final fake = PairedComputer(
        id: pcDevices.id,
        name: 'Arch box',
        host: '127.0.0.1',
        port: server.boundPort,
        key: base64UrlNoPad(utf8.encode('not the key')),
        pairedAt: DateTime.now(),
      );
      await expectLater(
        client.items(fake),
        throwsA(
          isA<RemoteException>().having((e) => e.needsPairing, 'pairing', true),
        ),
      );
    });

    test('pairs with the typed code and controls the PC', () async {
      final pc = await pairByCode();
      expect(pc.name, 'Arch box');
      expect(pcDevices.phones.single.name, 'Pixel');
      expect(server.pairing, isNull, reason: 'pairing closes after use');
      expect(phoneDevices.computers.single.id, pcDevices.id);

      final timer = await client.startTimer(
        pc,
        const Duration(minutes: 10),
        title: 'Pasta',
      );
      expect(timer!.item, isA<TimerItem>());
      expect(
        (timer.item as TimerItem).remainingAt(DateTime.now()).inSeconds,
        closeTo(600, 2),
      );
      expect(pcStore.timers.single.title, 'Pasta');
      expect(pcStore.timers.single.origin, 'Pixel');

      final alarm = await client.addAlarm(
        pc,
        hour: 7,
        minute: 30,
        days: {1, 2, 3, 4, 5},
      );
      expect((alarm!.item as Alarm).days, {1, 2, 3, 4, 5});

      final due = DateTime.now().add(const Duration(hours: 3));
      final reminder = await client.addReminder(
        pc,
        title: 'Call mom',
        due: due,
        repeat: const Repeat.daily(),
      );
      final r = reminder!.item as Reminder;
      expect(r.repeat, const Repeat.daily());
      expect(r.due.difference(due).inSeconds.abs(), lessThan(1));

      final items = await client.items(pc);
      expect(items, hasLength(3));

      await client.action(pc, timer.item.id, 'pause');
      expect(pcStore.timers.single.state, TimerState.paused);
      await client.action(pc, timer.item.id, 'resume');
      await client.action(pc, timer.item.id, 'extend', {'seconds': 60});
      expect(pcStore.timers.single.total, const Duration(minutes: 11));
      await client.action(pc, alarm.item.id, 'enable', {'enabled': false});
      expect(pcStore.alarms.single.enabled, isFalse);
      await client.action(pc, timer.item.id, 'stop');
      expect(stopped, [timer.item.id]);

      await client.delete(pc, reminder.item.id);
      expect(pcStore.reminders, isEmpty);
      await expectLater(
        client.delete(pc, reminder.item.id),
        throwsA(
          isA<RemoteException>().having((e) => e.code, 'code', 'not_found'),
        ),
      );

      expect(changes.map((c) => c.phoneName).toSet(), {'Pixel'});
      expect(changes.first.description, 'set a 10 min timer');

      await client.unpair(pc);
      expect(pcDevices.phones, isEmpty);
      expect(phoneDevices.computers, isEmpty);
    });

    test('pairs with the QR key', () async {
      final session = server.startPairing();
      final invite = PairingInvite(
        host: '127.0.0.1',
        port: server.boundPort,
        pcId: pcDevices.id,
        pcName: pcDevices.name,
        key: session.qrKey,
      );
      final parsed = PairingInvite.parse(invite.toUri().toString())!;
      final pc = await client.pair(
        host: parsed.host,
        port: parsed.port,
        secret: parsed.key,
        viaQr: true,
      );
      expect(pc.id, pcDevices.id);
      expect(await client.items(pc), isEmpty);
    });

    test('wrong codes are refused and limited', () async {
      final session = server.startPairing();
      for (var i = 0; i < PairingSession.maxFailures; i++) {
        await expectLater(
          client.pair(
            host: '127.0.0.1',
            port: server.boundPort,
            secret: 'ZZZZZZZZZZ',
            viaQr: false,
          ),
          throwsA(
            isA<RemoteException>().having((e) => e.code, 'code', 'wrong_code'),
          ),
        );
      }
      await expectLater(
        client.pair(
          host: '127.0.0.1',
          port: server.boundPort,
          secret: session.code,
          viaQr: false,
        ),
        throwsA(
          isA<RemoteException>().having(
            (e) => e.code,
            'code',
            'too_many_attempts',
          ),
        ),
      );
      expect(pcDevices.phones, isEmpty);
    });

    test('pairing needs an open window', () async {
      await expectLater(
        client.pair(
          host: '127.0.0.1',
          port: server.boundPort,
          secret: 'ABCDEFGHJK',
          viaQr: false,
        ),
        throwsA(
          isA<RemoteException>().having((e) => e.code, 'code', 'not_pairing'),
        ),
      );
    });

    test('a phone with a wrong clock recovers', () async {
      final pc = await pairByCode();
      final skewed = RemoteClient(
        devices: phoneDevices,
        clock: () => DateTime.now().add(const Duration(hours: 2)),
      );
      expect(await skewed.items(pc), isEmpty);
    });

    test('replayed requests are refused', () async {
      final pc = await pairByCode();
      // Build one signed request and send it twice.
      final time = DateTime.now().millisecondsSinceEpoch;
      const nonce = 'fixed-nonce-123456';
      final sig = signRequest(
        base64UrlDecodeLoose(pc.key),
        method: 'GET',
        path: '/v1/items',
        timeMs: time,
        nonce: nonce,
        body: const [],
      );
      Future<int> send() async {
        final http = HttpClient();
        final request = await http.getUrl(
          Uri.parse('http://127.0.0.1:${server.boundPort}/v1/items'),
        );
        request.headers
          ..set(RoloProtocol.headerDevice, phoneDevices.id)
          ..set(RoloProtocol.headerTime, '$time')
          ..set(RoloProtocol.headerNonce, nonce)
          ..set(RoloProtocol.headerSignature, sig);
        final response = await request.close();
        await response.drain<void>();
        http.close();
        return response.statusCode;
      }

      expect(await send(), 200);
      expect(await send(), 401);
    });

    test('bad input is rejected', () async {
      final pc = await pairByCode();
      await expectLater(
        client.startTimer(pc, Duration.zero),
        throwsA(
          isA<RemoteException>().having((e) => e.code, 'code', 'bad_request'),
        ),
      );
      await expectLater(
        client.addAlarm(pc, hour: 25, minute: 0),
        throwsA(isA<RemoteException>()),
      );
      expect(pcStore.items, isEmpty);
    });

    test('an unreachable computer is reported as offline', () async {
      final pc = await pairByCode();
      await server.stop();
      final quick = RemoteClient(
        devices: phoneDevices,
        timeout: const Duration(seconds: 1),
      );
      await expectLater(
        quick.items(pc),
        throwsA(
          isA<RemoteException>().having((e) => e.offline, 'offline', true),
        ),
      );
    });

    test('discovery answers on UDP', () async {
      final found = await RemoteClient.discover(
        port: server.boundPort,
        targets: [InternetAddress.loopbackIPv4],
        wait: const Duration(milliseconds: 600),
      );
      expect(found.single.id, pcDevices.id);
      expect(found.single.name, 'Arch box');
      expect(found.single.port, server.boundPort);
    });
  });
}
