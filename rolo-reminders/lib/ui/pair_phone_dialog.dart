import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../remote/protocol.dart';
import '../remote/server.dart';
import '../util/format.dart';
import 'common.dart';

/// On the PC: shows a QR code and a code for a phone to pair with.
Future<void> showPairPhoneDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _PairPhoneDialog(),
);

class _PairPhoneDialog extends StatefulWidget {
  const _PairPhoneDialog();

  @override
  State<_PairPhoneDialog> createState() => _PairPhoneDialogState();
}

class _PairPhoneDialogState extends State<_PairPhoneDialog> {
  RemoteServer? _server;
  PairingSession? _session;
  List<String> _addresses = const [];
  int _phonesBefore = 0;
  String? _pairedWith;

  @override
  void initState() {
    super.initState();
    final rolo = context.rolo;
    _server = rolo.server;
    _phonesBefore = rolo.devices.phones.length;
    _server?.addListener(_onServer);
    _start();
  }

  Future<void> _start() async {
    final server = _server;
    if (server == null || server.state != ServerState.running) return;
    final addresses = await RemoteServer.localAddresses();
    if (!mounted) return;
    setState(() {
      _addresses = addresses;
      _session = server.startPairing();
      _pairedWith = null;
    });
  }

  void _onServer() {
    if (!mounted) return;
    final rolo = context.rolo;
    final phones = rolo.devices.phones;
    if (_session != null &&
        _server?.pairing == null &&
        phones.length > _phonesBefore) {
      setState(() {
        _pairedWith = phones.last.name;
        _session = null;
      });
      Timer(const Duration(milliseconds: 1600), () {
        if (mounted) Navigator.of(context).pop();
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _server?.removeListener(_onServer);
    if (_pairedWith == null) _server?.cancelPairing();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final server = _server;
    final session = _session;

    Widget body;
    if (server == null || server.state != ServerState.running) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            server?.error ?? 'Phone control is turned off.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              rolo.settings.phoneControl = true;
              await server?.start();
              await _start();
            },
            child: const Text('Turn on phone control'),
          ),
        ],
      );
    } else if (_pairedWith != null) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle, size: 64, color: context.colors.primary),
          const SizedBox(height: 12),
          Text('Paired with $_pairedWith', style: context.text.titleMedium),
        ],
      );
    } else if (session == null || _addresses.isEmpty) {
      body = _addresses.isEmpty && session != null
          ? const Text(
              "This PC doesn't seem to be on a network. Connect it to the same "
              'Wi-Fi as your phone and try again.',
            )
          : const Center(child: CircularProgressIndicator());
    } else {
      final invite = PairingInvite(
        host: _addresses.first,
        port: server.boundPort,
        pcId: rolo.devices.id,
        pcName: rolo.devices.name,
        key: session.qrKey,
        otherHosts: _addresses.skip(1).take(4).toList(),
      );
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'On your phone, open the app, go to Computers, tap "Add a computer" and '
            'scan this code. Both need to be on the same Wi-Fi.',
            textAlign: TextAlign.center,
            style: context.text.bodyMedium,
          ),
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: QrImageView(
              data: invite.toUri().toString(),
              size: 220,
              padding: const EdgeInsets.all(14),
              backgroundColor: Colors.white,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No camera? Pick this PC on the phone and type',
            style: context.text.bodySmall,
          ),
          const SizedBox(height: 4),
          SelectableText(
            formatPairingCode(session.code),
            style: context.text.headlineSmall?.copyWith(
              fontFamily: 'monospace',
              letterSpacing: 2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${rolo.devices.name} · ${_addresses.first}:${server.boundPort}',
            style: context.text.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          Ticking(
            builder: (context, now) {
              final left = session.expiresAt.difference(now);
              return Text(
                left.isNegative
                    ? 'This code has expired.'
                    : 'Code works for ${formatCountdown(left)}',
                style: context.text.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              );
            },
          ),
        ],
      );
    }

    return AlertDialog(
      icon: const Icon(Icons.phonelink_lock),
      title: const Text('Pair a phone'),
      content: SizedBox(width: 380, child: SingleChildScrollView(child: body)),
      actions: [
        if (session != null)
          TextButton(onPressed: _start, child: const Text('New code')),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_pairedWith == null ? 'Close' : 'Done'),
        ),
      ],
    );
  }
}
