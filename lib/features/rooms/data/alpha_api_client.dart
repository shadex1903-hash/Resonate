import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';

/// Client for the Cloudflare-hosted ALPHA API. Configure ALPHA_API_BASE_URL
/// at build time after the Worker is deployed. Server secrets never ship in the app.
class AlphaApiClient {
  AlphaApiClient({required FirebaseAuth auth, String? baseUrl})
    : _auth = auth,
      _baseUrl = (baseUrl ?? const String.fromEnvironment('ALPHA_API_BASE_URL')).trim();

  final FirebaseAuth _auth;
  final String _baseUrl;

  bool get isConfigured => _baseUrl.isNotEmpty;

  Future<Map<String, dynamic>> joinRoom(String roomId) async {
    if (!isConfigured) throw StateError('ALPHA API adresi yapılandırılmamış.');
    final user = _auth.currentUser;
    if (user == null) throw StateError('Odaya katılmak için giriş yapmalısın.');
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Oturum doğrulanamadı. Tekrar giriş yap.');
    }
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse('$_baseUrl/v1/rooms/join'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'roomId': roomId}));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded is Map ? decoded['error'] : null;
        throw HttpException('ALPHA API (${response.statusCode}): ${error ?? 'İstek başarısız.'}');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('ALPHA API geçersiz yanıt döndürdü.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}