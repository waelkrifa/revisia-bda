import 'package:flutter_test/flutter_test.dart';
import 'package:revisia/widgets/communs.dart';

void main() {
  test('couleurHex lit une couleur #RRGGBB de la base', () {
    expect(couleurHex('#4F46E5').toARGB32(), 0xFF4F46E5);
  });
}
