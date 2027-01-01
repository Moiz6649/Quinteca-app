import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quinteca_home/services/connection.dart';
import 'package:quinteca_home/services/css_color.dart';

void main() {
  group('normalizeUrl', () {
    test('local IP gets http', () {
      expect(Connection.normalizeUrl('192.168.1.10:8123'), 'http://192.168.1.10:8123');
    });
    test('.local host gets http', () {
      expect(Connection.normalizeUrl('homeassistant.local:8123/'),
          'http://homeassistant.local:8123');
    });
    test('public domain gets https and loses path', () {
      expect(Connection.normalizeUrl('abc.ui.nabu.casa/lovelace/0'),
          'https://abc.ui.nabu.casa');
    });
    test('explicit scheme is kept', () {
      expect(Connection.normalizeUrl(' http://example.com:8123/ '),
          'http://example.com:8123');
    });
  });

  group('validate', () {
    test('empty is rejected when required', () {
      expect(Connection.validate(''), isNotNull);
    });
    test('empty is fine when optional', () {
      expect(Connection.validate('', required: false), isNull);
    });
    test('normal address is accepted', () {
      expect(Connection.validate('192.168.1.10:8123'), isNull);
    });
  });

  group('parseCssColor', () {
    test('hex', () {
      expect(parseCssColor('#03a9f4'), const Color(0xFF03A9F4));
      expect(parseCssColor('#fff'), const Color(0xFFFFFFFF));
    });
    test('rgb', () {
      expect(parseCssColor('rgb(17, 17, 17)'), const Color(0xFF111111));
    });
    test('transparent is ignored', () {
      expect(parseCssColor('rgba(0, 0, 0, 0)'), isNull);
    });
  });
}
