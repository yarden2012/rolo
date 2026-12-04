import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../remote/client.dart';
import '../remote/devices.dart';
import '../remote/protocol.dart';
import 'common.dart';

/// On a phone: pair with a computer by scanning its QR code, or by picking
/// it from the network and typing its code.
class AddComputerPage extends StatefulWidget {
  const AddComputerPage({super.key});

  @override
  State<AddComputerPage> createState() => _AddComputerPageState();
}

class _AddComputerPageState extends State<AddComputerPage> {
  bool _busy = false;
  String? _error;

  Future<void> _pair(Future<PairedComputer> Function() pair) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pc = await pair();
      if (!mounted) return;
      context.toast('Paired with ${pc.name}');
      Navigator.pop(context, pc);
    } on RemoteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canScan = Platform.isAndroid || Platform.isIOS;
    return DefaultTabController(
      length: canScan ? 2 : 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Add a computer'),
          bottom: canScan
              ? const TabBar(
                  tabs: [
                    Tab(icon: Icon(Icons.qr_code_scanner), text: 'Scan code'),
                    Tab(icon: Icon(Icons.keyboard), text: 'Type code'),
                  ],
                )
              : null,
        ),
        body: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              MaterialBanner(
                content: Text(_error!),
                leading: Icon(Icons.error_outline, color: context.colors.error),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => _error = null),
                    child: const Text('OK'),
                  ),
                ],
              ),
            Expanded(
              child: TabBarView(
                children: [
                  if (canScan) _ScanTab(onInvite: _pairInvite, busy: _busy),
                  _TypeTab(
                    busy: _busy,
                    onPair: (host, port, code) => _pair(
                      () => context.rolo.client.pair(
                        host: host,
                        port: port,
                        secret: code,
                        viaQr: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pairInvite(PairingInvite invite) => _pair(
    () => context.rolo.client.pair(
      host: invite.host,
      port: invite.port,
      secret: invite.key,
      viaQr: true,
      otherHosts: invite.otherHosts,
    ),
  );
}

class _ScanTab extends StatefulWidget {
  const _ScanTab({required this.onInvite, required this.busy});

  final void Function(PairingInvite invite) onInvite;
  final bool busy;

  @override
  State<_ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends State<_ScanTab> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  String? _last;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (widget.busy) return;
    for (final code in capture.barcodes) {
      final raw = code.rawValue;
      if (raw == null || raw == _last) continue;
      final invite = PairingInvite.parse(raw);
      if (invite == null) {
        context.toast("That isn't a pairing code from Rolo Reminders.");
        _last = raw;
        continue;
      }
      _last = raw;
      widget.onInvite(invite);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'The camera is not available (${error.errorCode.name}). Use '
                '"Type code" instead.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'On your PC, open the app, go to Phones > Pair a phone, then point '
              'the camera at the code.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _TypeTab extends StatefulWidget {
  const _TypeTab({required this.onPair, required this.busy});

  final void Function(String host, int port, String code) onPair;
  final bool busy;

  @override
  State<_TypeTab> createState() => _TypeTabState();
}

class _TypeTabState extends State<_TypeTab> {
  final TextEditingController _code = TextEditingController();
  final TextEditingController _host = TextEditingController();
  List<DiscoveredComputer> _found = const [];
  DiscoveredComputer? _selected;
  bool _searching = false;
  bool _manual = false;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    _host.addListener(() => setState(() {}));
    _search();
  }

  @override
  void dispose() {
    _code.dispose();
    _host.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    final found = await RemoteClient.discover();
    if (!mounted) return;
    setState(() {
      _searching = false;
      _found = found;
      if (_selected == null && found.length == 1) _selected = found.first;
    });
  }

  (String, int)? get _target {
    if (_manual) {
      final text = _host.text.trim();
      if (text.isEmpty) return null;
      final parts = text.split(':');
      final port = parts.length == 2
          ? int.tryParse(parts[1])
          : RoloProtocol.port;
      if (port == null) return null;
      return (parts.first, port);
    }
    final s = _selected;
    return s == null ? null : (s.host, s.port);
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final code = normalizePairingCode(_code.text);
    final ready = target != null && code.length >= 10 && !widget.busy;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Computers on this Wi-Fi',
                style: context.text.titleSmall,
              ),
            ),
            if (_searching)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                tooltip: 'Search again',
                onPressed: _search,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        if (!_searching && _found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'None found. Make sure the app is running on the PC with phone '
              'control on, or enter its address below.',
              style: context.text.bodySmall,
            ),
          ),
        RadioGroup<String>(
          groupValue: _manual ? null : _selected?.id,
          onChanged: (id) => setState(() {
            _selected = _found.where((c) => c.id == id).firstOrNull;
            _manual = false;
          }),
          child: Column(
            children: [
              for (final c in _found)
                RadioListTile<String>(
                  value: c.id,
                  title: Text(c.name),
                  subtitle: Text('${c.host}:${c.port}'),
                  secondary: const Icon(Icons.computer),
                ),
            ],
          ),
        ),
        CheckboxListTile(
          value: _manual,
          onChanged: (v) => setState(() => _manual = v ?? false),
          title: const Text('Enter the address myself'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        if (_manual)
          TextField(
            controller: _host,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Address',
              hintText: '192.168.1.20',
              helperText: 'Shown on the PC under "Pair a phone"',
              border: OutlineInputBorder(),
            ),
          ),
        const SizedBox(height: 20),
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontFamily: 'monospace', letterSpacing: 2),
          decoration: const InputDecoration(
            labelText: 'Code shown on the PC',
            hintText: 'XXXXX-XXXXX',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) {
            if (ready) widget.onPair(target.$1, target.$2, _code.text);
          },
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: ready
              ? () => widget.onPair(target.$1, target.$2, _code.text)
              : null,
          icon: const Icon(Icons.link),
          label: const Text('Pair'),
        ),
      ],
    );
  }
}
