/// Conta de recebimento do bar na Tuna, como o servidor devolve: mascarada
/// (banco, agência e só o final da conta/Pix).
class TunaBank {
  final String bankCode;
  final String agency;
  final String account;
  final bool savings;
  final String pixKeyType;
  final String pixKey;

  const TunaBank({
    required this.bankCode,
    required this.agency,
    required this.account,
    required this.savings,
    required this.pixKeyType,
    required this.pixKey,
  });

  static TunaBank? fromJson(Object? raw) {
    if (raw is! Map) return null;
    String s(String k) => (raw[k] ?? '').toString();
    if (s('bankCode').isEmpty) return null;
    return TunaBank(
      bankCode: s('bankCode'),
      agency: s('agency'),
      account: s('account'),
      savings: s('accountType') == 'S',
      pixKeyType: s('pixKeyType'),
      pixKey: s('pixKey'),
    );
  }
}

/// Corpo do POST /establishment/tuna/bank (troca de conta no mesmo cadastro).
Map<String, dynamic> tunaBankChangeBody({
  required String bankCode,
  required String agency,
  required String account,
  required String digit,
  required bool savings,
  required String password,
  String? pixKeyType,
  String? pixKey,
}) {
  return {
    'bank': {
      'bankCode': bankCode,
      'agency': agency,
      'account': '$account-${digit.toUpperCase()}',
      'accountType': savings ? 'S' : 'C',
    },
    if (pixKeyType != null && pixKey != null) 'pix': {'pixKeyType': pixKeyType, 'pixKey': pixKey.trim()},
    'password': password,
  };
}
