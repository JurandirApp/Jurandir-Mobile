import 'package:flutter_test/flutter_test.dart';
import 'package:jurandir/features/estab/tuna/tuna_bank.dart';

void main() {
  test('TunaBank.fromJson lê a conta mascarada; null/sem banco → null', () {
    final b = TunaBank.fromJson({
      'bankCode': '260', 'agency': '0001', 'account': '•••567-8', 'accountType': 'S', 'pixKeyType': '2', 'pixKey': '•••0190',
    });
    expect(b!.bankCode, '260');
    expect(b.savings, isTrue);
    expect(b.pixKey, '•••0190');
    expect(TunaBank.fromJson(null), isNull);
    expect(TunaBank.fromJson({'bankCode': ''}), isNull);
  });

  test('tunaBankChangeBody monta conta-dígito e só manda Pix quando pedido', () {
    final body = tunaBankChangeBody(
      bankCode: '341', agency: '0733', account: '12345', digit: 'x', savings: false, password: 'p',
    );
    expect(body, {
      'bank': {'bankCode': '341', 'agency': '0733', 'account': '12345-X', 'accountType': 'C'},
      'password': 'p',
    });
    final withPix = tunaBankChangeBody(
      bankCode: '341', agency: '1', account: '2', digit: '3', savings: true, password: 'p', pixKeyType: '4', pixKey: ' a@b.co ',
    );
    expect(withPix['pix'], {'pixKeyType': '4', 'pixKey': 'a@b.co'});
    expect((withPix['bank'] as Map)['accountType'], 'S');
  });
}
