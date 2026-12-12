import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';

void main() {
  group('normalizeAlphaApiBaseUrl', () {
    test('trims whitespace and removes trailing slashes', () {
      expect(
        normalizeAlphaApiBaseUrl('  https://alpha-api.example.workers.dev///  '),
        'https://alpha-api.example.workers.dev',
      );
    });

    test('keeps an empty base URL unconfigured', () {
      expect(normalizeAlphaApiBaseUrl('   '), isEmpty);
      expect(AlphaApiClient(baseUrl: '   ').isConfigured, isFalse);
    });

    test('marks a valid base URL as configured', () {
      expect(
        AlphaApiClient(baseUrl: 'https://alpha-api.example.workers.dev/').isConfigured,
        isTrue,
      );
    });
  });
}
