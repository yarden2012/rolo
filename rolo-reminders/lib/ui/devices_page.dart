import 'package:material_ui/material_ui.dart';

import '../remote/devices.dart';
import '../remote/protocol.dart';
import '../remote/server.dart';
import '../util/format.dart';
import 'add_computer_page.dart';
import 'common.dart';
import 'computer_page.dart';
import 'pair_phone_dialog.dart';

/// Devices: on a PC, the phones allowed to control it; on a phone, the
/// computers it controls.
class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        PageBody(
          child: rolo.isDesktop
              ? const _PhoneControlSection()
              : const _ComputersSection(),
        ),
      ],
    );
  }
}

class _PhoneControlSection extends StatelessWidget {
  const _PhoneControlSection();

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final server = rolo.server!;
    return ListenableBuilder(
      listenable: Listenable.merge([server, rolo.devices, rolo.settings]),
      builder: (context, _) {
        final phones = rolo.devices.phones;
        final on = rolo.settings.phoneControl;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Card.filled(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.phonelink, color: context.colors.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Control this PC from your phone',
                              style: context.text.titleMedium,
                            ),
                          ),
                          Switch(
                            value: on,
                            onChanged: (v) => rolo.settings.phoneControl = v,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Install Rolo Reminders on your Android phone and pair it. Then '
                        'you can set timers, alarms and reminders on this PC '
                        'from the phone, see what is running and stop it.',
                        style: context.text.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      _ServerStatus(server: server, on: on),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: on
                            ? () => showPairPhoneDialog(context)
                            : null,
                        icon: const Icon(Icons.qr_code_2),
                        label: const Text('Pair a phone'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SectionHeader('Paired phones (${phones.length})'),
            if (phones.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text('No phones yet.'),
              ),
            for (final phone in phones) _PhoneTile(phone: phone),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Text(
                'Phones talk to this PC directly over your local network on '
                'port ${RoloProtocol.port} (TCP and UDP). Nothing goes '
                'through the internet. If your phone cannot find this PC and '
                'you use a firewall, allow that port, for example with '
                '"sudo ufw allow ${RoloProtocol.port}".',
                style: context.text.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ServerStatus extends StatelessWidget {
  const _ServerStatus({required this.server, required this.on});

  final RemoteServer server;
  final bool on;

  @override
  Widget build(BuildContext context) {
    if (!on) {
      return Text(
        'Off',
        style: TextStyle(color: context.colors.onSurfaceVariant),
      );
    }
    if (server.state == ServerState.failed) {
      return Text(
        server.error ?? 'Could not start.',
        style: TextStyle(color: context.colors.error),
      );
    }
    if (server.state != ServerState.running) return const Text('Starting…');
    return FutureBuilder<List<String>>(
      future: RemoteServer.localAddresses(),
      builder: (context, snapshot) {
        final addresses = snapshot.data ?? const [];
        return Row(
          children: [
            Icon(Icons.circle, size: 10, color: Colors.green.shade600),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                addresses.isEmpty
                    ? 'Ready, waiting for a network'
                    : 'Ready at ${addresses.first}:${server.boundPort}',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PhoneTile extends StatelessWidget {
  const _PhoneTile({required this.phone});

  final PairedPhone phone;

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    final now = DateTime.now();
    final seen = phone.lastSeen;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: const CircleAvatar(child: Icon(Icons.smartphone)),
      title: Text(phone.name),
      subtitle: Text(
        seen == null
            ? 'Paired ${formatDay(phone.pairedAt, now)}'
            : 'Last used ${formatWhen(seen, now, use24h: context.use24h)}',
      ),
      trailing: IconButton(
        tooltip: 'Remove',
        icon: const Icon(Icons.link_off),
        onPressed: () async {
          final ok = await confirm(
            context,
            title: 'Remove ${phone.name}?',
            message:
                'It will no longer be able to control this PC. You can pair '
                'it again later.',
            action: 'Remove',
          );
          if (ok) rolo.devices.removePhone(phone.id);
        },
      ),
    );
  }
}

class _ComputersSection extends StatelessWidget {
  const _ComputersSection();

  @override
  Widget build(BuildContext context) {
    final rolo = context.rolo;
    return ListenableBuilder(
      listenable: rolo.devices,
      builder: (context, _) {
        final computers = rolo.devices.computers;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Card.filled(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.computer, color: context.colors.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Control your PC from here',
                              style: context.text.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Pair with the app on your Linux PC to set timers, alarms '
                        'and reminders there. Use the "Set on" buttons on '
                        'each page, or open the PC below.',
                        style: context.text.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const AddComputerPage(),
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Add a computer'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SectionHeader('Your computers (${computers.length})'),
            if (computers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text('No computers yet.'),
              ),
            for (final pc in computers)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: const CircleAvatar(child: Icon(Icons.computer)),
                title: Text(pc.name),
                subtitle: Text('${pc.host}:${pc.port}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ComputerPage(computerId: pc.id),
                  ),
                ),
              ),
            const SectionHeader('This phone'),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const CircleAvatar(child: Icon(Icons.badge_outlined)),
              title: Text(rolo.devices.name),
              subtitle: const Text('The name your computers show'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _rename(context),
            ),
          ],
        );
      },
    );
  }

  Future<void> _rename(BuildContext context) async {
    final rolo = context.rolo;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(initial: rolo.devices.name),
    );
    if (name != null) rolo.devices.name = name;
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Phone name'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(border: OutlineInputBorder()),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
