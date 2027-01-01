import 'package:flutter_test/flutter_test.dart';
import 'package:quinteca_home/screens/dashboard_screen.dart';

void main() {
  test('dashboard address follows the installed version', () {
    expect(panelPathForVersion('{"running":"1.139.0"}'), '/intellect');
    expect(panelPathForVersion('{"running":"1.138.0"}'), '/intellect');
    expect(panelPathForVersion('{"running":"2.0.0"}'), '/intellect');
    expect(panelPathForVersion('{"running":"1.137.0"}'), '/quint');
    expect(panelPathForVersion('{"running":"1.102.1"}'), '/quint');
    expect(panelPathForVersion('not json'), '/intellect');
  });
}
