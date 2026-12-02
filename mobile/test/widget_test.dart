import 'package:flutter_test/flutter_test.dart';
import 'package:tiriko/format.dart';

void main() {
  test('money and volume formatting', () {
    expect(kes(1234.6), 'KES 1,235');
    expect(litres(950), '950 L');
    expect(litres(25000), '25.0 m³');
    expect(pct(12.345), '12.3%');
    expect(humanize('no_borehole_flow'), 'No borehole flow');
  });
}
