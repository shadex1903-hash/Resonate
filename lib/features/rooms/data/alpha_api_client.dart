import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';

/// Accept only HTTPS API origins so Firebase ID tokens cannot be sent over
/// an unencrypted connection. A trailing slash is removed for safe joining.
String normalizeAlphaApiBaseUrl(String? value) {
  final candidate =
      (value ?? const String.fromEnvironment('ALPHA_API_BASE_URL')).trim();
  if (candidate.isEmpty) return '';
  final uri = Uri.tryParse(candidate);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return '';
  }
  var normalized = candidate;
  while (normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

class AlphaApiClient {
  AlphaApiClient({
    FirebaseAuth? auth,
    String? baseUrl,
    Duration requestTimeout = const Duration(seconds: 20),
  }) : _auth = auth,
       _baseUrl = normalizeAlphaApiBaseUrl(baseUrl),
       _requestTimeout = requestTimeout;

  final FirebaseAuth? _auth;
  final String _baseUrl;
  final Duration _requestTimeout;

  bool get isConfigured => _baseUrl.isNotEmpty;

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    if (!isConfigured) throw StateError('ALPHA API adresi yapılandırılmamış.');
    final auth = _auth;
    if (auth == null) throw StateError('Firebase oturumu yapılandırılmamış.');
    final user = auth.currentUser;
    if (user == null) throw StateError('Devam etmek için giriş yapmalısın.');
    final idToken = await user.getIdToken().timeout(_requestTimeout);
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Oturum doğrulanamadı. Tekrar giriş yap.');
    }
    final client = HttpClient()
      ..connectionTimeout = _requestTimeout
      ..idleTimeout = _requestTimeout;
    try {
      final request = await client
          .postUrl(Uri.parse('$_baseUrl$path'))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close().timeout(_requestTimeout);
      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);
      final decoded = responseBody.isEmpty ? <String, dynamic>{} : jsonDecode(responseBody);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded is Map ? decoded['error'] : null;
        final stage = decoded is Map ? decoded['stage'] : null;
        final cause = decoded is Map ? decoded['cause'] : null;
        final diagnostic = [
          if (error != null) error,
          if (stage != null) 'aşama=$stage',
          if (cause != null) 'neden=$cause',
        ].join(' | ');
        throw HttpException(
          'ALPHA API (${response.statusCode}): ${diagnostic.isEmpty ? 'İstek başarısız.' : diagnostic}',
        );
      }
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('ALPHA API geçersiz yanıt döndürdü.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> grantAdminBenefits({
    required String targetUsername,
    required int gold,
    required int crystal,
    required int plusDays,
    String reason = '',
  }) => _post('/v1/admin/grant', {
    'targetUsername': targetUsername,
    'gold': gold,
    'crystal': crystal,
    'plusDays': plusDays,
    'reason': reason,
  });

  Future<Map<String, dynamic>> createRoom({
    required String name,
    required String description,
    required List<String> tags,
    required int capacity,
    required String roomType,
    required String category,
    required bool videoChat,
    required String roomColor,
  }) => _post('/v1/rooms/create', {
    'name': name,
    'description': description,
    'tags': tags,
    'capacity': capacity,
    'roomType': roomType,
    'category': category,
    'videoChat': videoChat,
    'roomColor': roomColor,
  });

  Future<Map<String, dynamic>> updateRoomCapacity({
    required String roomId,
    required int capacity,
  }) => _post('/v1/rooms/capacity', {
    'roomId': roomId,
    'capacity': capacity,
  });

  Future<Map<String, dynamic>> setCameraPermission({
    required String roomId,
    required String targetUid,
    required bool allowed,
  }) => _post('/v1/rooms/camera-permission', {
    'roomId': roomId,
    'targetUid': targetUid,
    'allowed': allowed,
  });

  Future<Map<String, dynamic>> updatePrivateRoomSettings({
    required String roomId,
    required String name,
    required String description,
    required String roomColor,
    required bool videoChat,
  }) => _post('/v1/rooms/settings', {
    'roomId': roomId,
    'name': name,
    'description': description,
    'roomColor': roomColor,
    'videoChat': videoChat,
  });

  Future<Map<String, dynamic>> boostPrivateRoom(String roomId) =>
      _post('/v1/rooms/boost', {'roomId': roomId});

  Future<Map<String, dynamic>> setRoomLock({
    required String roomId,
    required bool locked,
  }) => _post('/v1/rooms/lock', {'roomId': roomId, 'locked': locked});

  Future<Map<String, dynamic>> moderateParticipant({
    required String roomId,
    required String targetUid,
    required String action,
  }) => _post('/v1/rooms/moderate', {
    'roomId': roomId,
    'targetUid': targetUid,
    'action': action,
  });

  Future<Map<String, dynamic>> setParticipantMute({
    required String roomId,
    required String targetUid,
    required bool muted,
  }) => _post('/v1/rooms/mute', {
    'roomId': roomId,
    'targetUid': targetUid,
    'muted': muted,
  });



  Future<Map<String, dynamic>> leaveRoom(String roomId) =>
      _post('/v1/rooms/leave', {'roomId': roomId});

  Future<Map<String, dynamic>> joinRoom(String roomId) =>
      _post('/v1/rooms/join', {'roomId': roomId});

  Future<Map<String, dynamic>> acceptFriendRequest(String requestId) =>
      _post('/v1/friends/accept', {'requestId': requestId});

  Future<Map<String, dynamic>> deleteFriendRequest(String requestId) =>
      _post('/v1/friends/delete', {'requestId': requestId});

  Future<Map<String, dynamic>> createFriendRequest(String receiverUid) =>
      _post('/v1/friends/request', {'receiverUid': receiverUid});

  Future<Map<String, dynamic>> extendRoomParticipantTime({
    required String roomId,
    String? targetUid,
  }) => _post('/v1/rooms/extend', {
    'roomId': roomId,
    if (targetUid != null) 'targetUid': targetUid,
  });

  Future<Map<String, dynamic>> consumeDailyAction(
    String action, {String? roomId}
  ) => _post('/v1/users/daily-action', {
    'action': action,
    if (roomId != null) 'roomId': roomId,
  });

  Future<Map<String, dynamic>> playGoldWheel() =>
      _post('/v1/games/wheel/play', const {});

  Future<Map<String, dynamic>> spinSharedRoomWheel(String roomId) =>
      _post('/v1/room-games/wheel/spin', {'roomId': roomId});

  Future<Map<String, dynamic>> placeSharedRoomWheelBet({
    required String roomId, required String color, required int chip, required String requestId,
  }) => _post('/v1/room-games/wheel/bet', {
    'roomId': roomId, 'color': color, 'chip': chip, 'requestId': requestId,
  });

  Future<Map<String, dynamic>> startSharedRoomMines(String roomId) =>
      _post('/v1/room-games/mines/start', {'roomId': roomId});

  Future<Map<String, dynamic>> voteSharedRoomMine({
    required String roomId,
    required int index,
  }) => _post('/v1/room-games/mines/vote', {'roomId': roomId, 'index': index});

  Future<Map<String, dynamic>> resolveSharedRoomMines(String roomId) =>
      _post('/v1/room-games/mines/resolve', {'roomId': roomId});

  Future<Map<String, dynamic>> cashOutSharedRoomMines(String roomId) =>
      _post('/v1/room-games/mines/cashout', {'roomId': roomId});

  Future<Map<String, dynamic>> startGoldMinesGame() =>
      _post('/v1/games/mines/start', const {});

  Future<Map<String, dynamic>> revealGoldMinesCell({
    required String sessionId,
    required int index,
  }) => _post('/v1/games/mines/reveal', {
    'sessionId': sessionId,
    'index': index,
  });

  Future<Map<String, dynamic>> cashOutGoldMinesGame(String sessionId) =>
      _post('/v1/games/mines/cashout', {'sessionId': sessionId});

  Future<Map<String, dynamic>> joinVampireGame(String roomId) =>
      _post('/v1/vampire/join', {'roomId': roomId});

  Future<Map<String, dynamic>> startVampireGame(String roomId) =>
      _post('/v1/vampire/start', {'roomId': roomId});

  Future<Map<String, dynamic>> submitVampireNightAction({required String roomId, required String targetUid}) =>
      _post('/v1/vampire/night-action', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> submitVampireVote({required String roomId, required String targetUid}) =>
      _post('/v1/vampire/vote', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> getMyVampireRole(String roomId) =>
      _post('/v1/vampire/my-role', {'roomId': roomId});

  Future<Map<String, dynamic>> resetVampireGame(String roomId) =>
      _post('/v1/vampire/reset', {'roomId': roomId});

  Future<Map<String, dynamic>> joinSpaceGame(String roomId) =>
      _post('/v1/space-game/join', {'roomId': roomId});

  Future<Map<String, dynamic>> startSpaceGame(String roomId) =>
      _post('/v1/space-game/start', {'roomId': roomId});

  Future<Map<String, dynamic>> getSpaceGameRole(String roomId) =>
      _post('/v1/space-game/role', {'roomId': roomId});

  Future<Map<String, dynamic>> getSpaceGameState(String roomId) =>
      _post('/v1/space-game/state', {'roomId': roomId});

  Future<Map<String, dynamic>> completeSpaceTask({required String roomId, required String taskId}) =>
      _post('/v1/space-game/task', {'roomId': roomId, 'taskId': taskId});

  Future<Map<String, dynamic>> sabotageSpaceSystem({required String roomId, required String system}) =>
      _post('/v1/space-game/sabotage', {'roomId': roomId, 'system': system});

  Future<Map<String, dynamic>> repairSpaceSabotage(String roomId) =>
      _post('/v1/space-game/repair', {'roomId': roomId});

  Future<Map<String, dynamic>> eliminateSpacePlayer({required String roomId, required String targetUid}) =>
      _post('/v1/space-game/kill', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> reportSpaceBody({required String roomId, required String targetUid}) =>
      _post('/v1/space-game/report', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> callSpaceMeeting(String roomId) =>
      _post('/v1/space-game/meeting', {'roomId': roomId});

  Future<Map<String, dynamic>> voteSpacePlayer({required String roomId, required String targetUid}) =>
      _post('/v1/space-game/vote', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> resetSpaceGame(String roomId) =>
      _post('/v1/space-game/reset', {'roomId': roomId});

  Future<List<Map<String, dynamic>>> ensureAlphaRooms() async {
    final result = await _post('/v1/rooms/ensure-alpha', const {});
    final rooms = result['rooms'];
    if (rooms is! List) throw const FormatException('ALPHA oda listesi geçersiz.');
    return rooms.whereType<Map>().map((room) => Map<String, dynamic>.from(room)).toList();
  }
}), '');

class AlphaApiClient {
  AlphaApiClient({
    FirebaseAuth? auth,
    String? baseUrl,
    Duration requestTimeout = const Duration(seconds: 20),
  }) : _auth = auth,
       _baseUrl = normalizeAlphaApiBaseUrl(baseUrl),
       _requestTimeout = requestTimeout;

  final FirebaseAuth? _auth;
  final String _baseUrl;
  final Duration _requestTimeout;

  bool get isConfigured => _baseUrl.isNotEmpty;

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    if (!isConfigured) throw StateError('ALPHA API adresi yapılandırılmamış.');
    final auth = _auth;
    if (auth == null) throw StateError('Firebase oturumu yapılandırılmamış.');
    final user = auth.currentUser;
    if (user == null) throw StateError('Devam etmek için giriş yapmalısın.');
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Oturum doğrulanamadı. Tekrar giriş yap.');
    }
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse('$_baseUrl$path'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close();
      final responseBody = await response.transform(utf8.decoder).join();
      final decoded = responseBody.isEmpty ? <String, dynamic>{} : jsonDecode(responseBody);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded is Map ? decoded['error'] : null;
        final stage = decoded is Map ? decoded['stage'] : null;
        final cause = decoded is Map ? decoded['cause'] : null;
        final diagnostic = [
          if (error != null) error,
          if (stage != null) 'aşama=$stage',
          if (cause != null) 'neden=$cause',
        ].join(' | ');
        throw HttpException(
          'ALPHA API (${response.statusCode}): ${diagnostic.isEmpty ? 'İstek başarısız.' : diagnostic}',
        );
      }
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('ALPHA API geçersiz yanıt döndürdü.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> grantAdminBenefits({
    required String targetUsername,
    required int gold,
    required int crystal,
    required int plusDays,
    String reason = '',
  }) => _post('/v1/admin/grant', {
    'targetUsername': targetUsername,
    'gold': gold,
    'crystal': crystal,
    'plusDays': plusDays,
    'reason': reason,
  });

  Future<Map<String, dynamic>> createRoom({
    required String name,
    required String description,
    required List<String> tags,
    required int capacity,
    required String roomType,
    required String category,
    required bool videoChat,
    required String roomColor,
  }) => _post('/v1/rooms/create', {
    'name': name,
    'description': description,
    'tags': tags,
    'capacity': capacity,
    'roomType': roomType,
    'category': category,
    'videoChat': videoChat,
    'roomColor': roomColor,
  });

  Future<Map<String, dynamic>> updateRoomCapacity({
    required String roomId,
    required int capacity,
  }) => _post('/v1/rooms/capacity', {
    'roomId': roomId,
    'capacity': capacity,
  });

  Future<Map<String, dynamic>> setCameraPermission({
    required String roomId,
    required String targetUid,
    required bool allowed,
  }) => _post('/v1/rooms/camera-permission', {
    'roomId': roomId,
    'targetUid': targetUid,
    'allowed': allowed,
  });

  Future<Map<String, dynamic>> updatePrivateRoomSettings({
    required String roomId,
    required String name,
    required String description,
    required String roomColor,
    required bool videoChat,
  }) => _post('/v1/rooms/settings', {
    'roomId': roomId,
    'name': name,
    'description': description,
    'roomColor': roomColor,
    'videoChat': videoChat,
  });

  Future<Map<String, dynamic>> boostPrivateRoom(String roomId) =>
      _post('/v1/rooms/boost', {'roomId': roomId});

  Future<Map<String, dynamic>> setRoomLock({
    required String roomId,
    required bool locked,
  }) => _post('/v1/rooms/lock', {'roomId': roomId, 'locked': locked});

  Future<Map<String, dynamic>> moderateParticipant({
    required String roomId,
    required String targetUid,
    required String action,
  }) => _post('/v1/rooms/moderate', {
    'roomId': roomId,
    'targetUid': targetUid,
    'action': action,
  });

  Future<Map<String, dynamic>> setParticipantMute({
    required String roomId,
    required String targetUid,
    required bool muted,
  }) => _post('/v1/rooms/mute', {
    'roomId': roomId,
    'targetUid': targetUid,
    'muted': muted,
  });



  Future<Map<String, dynamic>> leaveRoom(String roomId) =>
      _post('/v1/rooms/leave', {'roomId': roomId});

  Future<Map<String, dynamic>> joinRoom(String roomId) =>
      _post('/v1/rooms/join', {'roomId': roomId});

  Future<Map<String, dynamic>> acceptFriendRequest(String requestId) =>
      _post('/v1/friends/accept', {'requestId': requestId});

  Future<Map<String, dynamic>> deleteFriendRequest(String requestId) =>
      _post('/v1/friends/delete', {'requestId': requestId});

  Future<Map<String, dynamic>> createFriendRequest(String receiverUid) =>
      _post('/v1/friends/request', {'receiverUid': receiverUid});

  Future<Map<String, dynamic>> extendRoomParticipantTime({
    required String roomId,
    String? targetUid,
  }) => _post('/v1/rooms/extend', {
    'roomId': roomId,
    if (targetUid != null) 'targetUid': targetUid,
  });

  Future<Map<String, dynamic>> consumeDailyAction(
    String action, {String? roomId}
  ) => _post('/v1/users/daily-action', {
    'action': action,
    if (roomId != null) 'roomId': roomId,
  });

  Future<Map<String, dynamic>> playGoldWheel() =>
      _post('/v1/games/wheel/play', const {});

  Future<Map<String, dynamic>> spinSharedRoomWheel(String roomId) =>
      _post('/v1/room-games/wheel/spin', {'roomId': roomId});

  Future<Map<String, dynamic>> placeSharedRoomWheelBet({
    required String roomId, required String color, required int chip, required String requestId,
  }) => _post('/v1/room-games/wheel/bet', {
    'roomId': roomId, 'color': color, 'chip': chip, 'requestId': requestId,
  });

  Future<Map<String, dynamic>> startSharedRoomMines(String roomId) =>
      _post('/v1/room-games/mines/start', {'roomId': roomId});

  Future<Map<String, dynamic>> voteSharedRoomMine({
    required String roomId,
    required int index,
  }) => _post('/v1/room-games/mines/vote', {'roomId': roomId, 'index': index});

  Future<Map<String, dynamic>> resolveSharedRoomMines(String roomId) =>
      _post('/v1/room-games/mines/resolve', {'roomId': roomId});

  Future<Map<String, dynamic>> cashOutSharedRoomMines(String roomId) =>
      _post('/v1/room-games/mines/cashout', {'roomId': roomId});

  Future<Map<String, dynamic>> startGoldMinesGame() =>
      _post('/v1/games/mines/start', const {});

  Future<Map<String, dynamic>> revealGoldMinesCell({
    required String sessionId,
    required int index,
  }) => _post('/v1/games/mines/reveal', {
    'sessionId': sessionId,
    'index': index,
  });

  Future<Map<String, dynamic>> cashOutGoldMinesGame(String sessionId) =>
      _post('/v1/games/mines/cashout', {'sessionId': sessionId});

  Future<Map<String, dynamic>> joinVampireGame(String roomId) =>
      _post('/v1/vampire/join', {'roomId': roomId});

  Future<Map<String, dynamic>> startVampireGame(String roomId) =>
      _post('/v1/vampire/start', {'roomId': roomId});

  Future<Map<String, dynamic>> submitVampireNightAction({required String roomId, required String targetUid}) =>
      _post('/v1/vampire/night-action', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> submitVampireVote({required String roomId, required String targetUid}) =>
      _post('/v1/vampire/vote', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> getMyVampireRole(String roomId) =>
      _post('/v1/vampire/my-role', {'roomId': roomId});

  Future<Map<String, dynamic>> resetVampireGame(String roomId) =>
      _post('/v1/vampire/reset', {'roomId': roomId});

  Future<Map<String, dynamic>> joinSpaceGame(String roomId) =>
      _post('/v1/space-game/join', {'roomId': roomId});

  Future<Map<String, dynamic>> startSpaceGame(String roomId) =>
      _post('/v1/space-game/start', {'roomId': roomId});

  Future<Map<String, dynamic>> getSpaceGameRole(String roomId) =>
      _post('/v1/space-game/role', {'roomId': roomId});

  Future<Map<String, dynamic>> getSpaceGameState(String roomId) =>
      _post('/v1/space-game/state', {'roomId': roomId});

  Future<Map<String, dynamic>> completeSpaceTask({required String roomId, required String taskId}) =>
      _post('/v1/space-game/task', {'roomId': roomId, 'taskId': taskId});

  Future<Map<String, dynamic>> sabotageSpaceSystem({required String roomId, required String system}) =>
      _post('/v1/space-game/sabotage', {'roomId': roomId, 'system': system});

  Future<Map<String, dynamic>> repairSpaceSabotage(String roomId) =>
      _post('/v1/space-game/repair', {'roomId': roomId});

  Future<Map<String, dynamic>> eliminateSpacePlayer({required String roomId, required String targetUid}) =>
      _post('/v1/space-game/kill', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> reportSpaceBody({required String roomId, required String targetUid}) =>
      _post('/v1/space-game/report', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> callSpaceMeeting(String roomId) =>
      _post('/v1/space-game/meeting', {'roomId': roomId});

  Future<Map<String, dynamic>> voteSpacePlayer({required String roomId, required String targetUid}) =>
      _post('/v1/space-game/vote', {'roomId': roomId, 'targetUid': targetUid});

  Future<Map<String, dynamic>> resetSpaceGame(String roomId) =>
      _post('/v1/space-game/reset', {'roomId': roomId});

  Future<List<Map<String, dynamic>>> ensureAlphaRooms() async {
    final result = await _post('/v1/rooms/ensure-alpha', const {});
    final rooms = result['rooms'];
    if (rooms is! List) throw const FormatException('ALPHA oda listesi geçersiz.');
    return rooms.whereType<Map>().map((room) => Map<String, dynamic>.from(room)).toList();
  }
}