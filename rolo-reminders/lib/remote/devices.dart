import 'package:flutter/foundation.dart';

import '../data/json_file.dart';
import '../util/ids.dart';

/// A phone allowed to control this PC.
class PairedPhone {
  const PairedPhone({
    required this.id,
    required this.name,
    required this.key,
    required this.pairedAt,
    this.lastSeen,
  });

  final String id;
  final String name;

  /// The shared key, base64url.
  final String key;
  final DateTime pairedAt;
  final DateTime? lastSeen;

  PairedPhone seen(DateTime at) => PairedPhone(
    id: id,
    name: name,
    key: key,
    pairedAt: pairedAt,
    lastSeen: at,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'key': key,
    'pairedAt': pairedAt.toUtc().toIso8601String(),
    if (lastSeen != null) 'lastSeen': lastSeen!.toUtc().toIso8601String(),
  };

  static PairedPhone? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final key = json['key'];
    if (id is! String || key is! String) return null;
    return PairedPhone(
      id: id,
      name: (json['name'] as String?) ?? 'Phone',
      key: key,
      pairedAt:
          DateTime.tryParse(json['pairedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      lastSeen: DateTime.tryParse(json['lastSeen'] as String? ?? '')?.toLocal(),
    );
  }
}

/// A computer this phone can control.
class PairedComputer {
  const PairedComputer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.key,
    required this.pairedAt,
    this.otherHosts = const [],
  });

  final String id;
  final String name;

  /// The address that last worked.
  final String host;
  final int port;
  final String key;
  final DateTime pairedAt;
  final List<String> otherHosts;

  PairedComputer copyWith({String? host, int? port, String? name}) =>
      PairedComputer(
        id: id,
        name: name ?? this.name,
        host: host ?? this.host,
        port: port ?? this.port,
        key: key,
        pairedAt: pairedAt,
        otherHosts: otherHosts,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'port': port,
    'key': key,
    'pairedAt': pairedAt.toUtc().toIso8601String(),
    if (otherHosts.isNotEmpty) 'otherHosts': otherHosts,
  };

  static PairedComputer? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final host = json['host'];
    final port = json['port'];
    final key = json['key'];
    if (id is! String || host is! String || port is! int || key is! String) {
      return null;
    }
    return PairedComputer(
      id: id,
      name: (json['name'] as String?) ?? 'Computer',
      host: host,
      port: port,
      key: key,
      pairedAt:
          DateTime.tryParse(json['pairedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      otherHosts: ((json['otherHosts'] as List?) ?? const [])
          .whereType<String>()
          .toList(),
    );
  }
}

/// This device's identity and the devices it is paired with.
class DeviceRegistry extends ChangeNotifier {
  DeviceRegistry({JsonFile? file, required String defaultName})
    : _file = file, // ignore: prefer_initializing_formals
      _name = defaultName;

  final JsonFile? _file;
  String _id = newId();
  String _name;
  final List<PairedPhone> _phones = [];
  final List<PairedComputer> _computers = [];
  DateTime? _lastSeenSave;

  /// This device's id, stable across restarts.
  String get id => _id;

  /// This device's name, as other devices show it.
  String get name => _name;
  set name(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == _name) return;
    _name = trimmed;
    _changed();
  }

  List<PairedPhone> get phones => List.unmodifiable(_phones);
  List<PairedComputer> get computers => List.unmodifiable(_computers);

  Future<void> load() async {
    final json = await _file?.read();
    if (json is Map) {
      if (json['id'] is String) _id = json['id'] as String;
      if (json['name'] is String) _name = json['name'] as String;
      _phones
        ..clear()
        ..addAll(
          ((json['phones'] as List?) ?? const [])
              .map(PairedPhone.fromJson)
              .whereType<PairedPhone>(),
        );
      _computers
        ..clear()
        ..addAll(
          ((json['computers'] as List?) ?? const [])
              .map(PairedComputer.fromJson)
              .whereType<PairedComputer>(),
        );
    } else {
      // First start: save the new identity.
      _save();
    }
    notifyListeners();
  }

  Future<void> flush() async => _file?.flush();

  void _save() => _file?.write({
    'id': _id,
    'name': _name,
    'phones': [for (final p in _phones) p.toJson()],
    'computers': [for (final c in _computers) c.toJson()],
  });

  void _changed() {
    _save();
    notifyListeners();
  }

  PairedPhone? phone(String id) {
    for (final p in _phones) {
      if (p.id == id) return p;
    }
    return null;
  }

  void addPhone(PairedPhone phone) {
    _phones
      ..removeWhere((p) => p.id == phone.id)
      ..add(phone);
    _changed();
  }

  void removePhone(String id) {
    _phones.removeWhere((p) => p.id == id);
    _changed();
  }

  /// Notes that [id] made a request. Saved at most once a minute.
  void touchPhone(String id, DateTime at) {
    final index = _phones.indexWhere((p) => p.id == id);
    if (index < 0) return;
    _phones[index] = _phones[index].seen(at);
    final last = _lastSeenSave;
    if (last == null || at.difference(last) > const Duration(minutes: 1)) {
      _lastSeenSave = at;
      _save();
    }
    notifyListeners();
  }

  PairedComputer? computer(String id) {
    for (final c in _computers) {
      if (c.id == id) return c;
    }
    return null;
  }

  void addComputer(PairedComputer computer) {
    final index = _computers.indexWhere((c) => c.id == computer.id);
    if (index >= 0) {
      _computers[index] = computer;
    } else {
      _computers.add(computer);
    }
    _changed();
  }

  void updateComputer(PairedComputer computer) {
    final index = _computers.indexWhere((c) => c.id == computer.id);
    if (index < 0) return;
    _computers[index] = computer;
    _changed();
  }

  void removeComputer(String id) {
    _computers.removeWhere((c) => c.id == id);
    _changed();
  }
}
