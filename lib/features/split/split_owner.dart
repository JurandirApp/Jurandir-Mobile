// Token de quem abriu a conta dividida (permite editar os valores antes do 1º
// pagamento). Fica só neste aparelho; nunca logar.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/data/onboarding_controller.dart';

class SplitOwnerStore {
  SplitOwnerStore(this._prefs);
  final SharedPreferences _prefs;

  static const _key = 'split_owner';
  static const _max = 20;

  List<List<String>> _read() {
    try {
      final raw = _prefs.getString(_key);
      if (raw == null) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [
        for (final e in list)
          if (e is List && e.length == 2 && e[0] is String && e[1] is String) [e[0] as String, e[1] as String],
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> save(String orderId, String token) async {
    final list = _read().where((e) => e[0] != orderId).toList()..add([orderId, token]);
    final keep = list.length > _max ? list.sublist(list.length - _max) : list;
    await _prefs.setString(_key, jsonEncode(keep));
  }

  String? tokenFor(String orderId) {
    for (final e in _read()) {
      if (e[0] == orderId) return e[1];
    }
    return null;
  }
}

final splitOwnerProvider = Provider<SplitOwnerStore>((ref) => SplitOwnerStore(ref.watch(sharedPrefsProvider)));
