import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

/// Address of the Motobaze server. Set it when building:
///   flutter build apk --dart-define=SERVER_URL=https://api.example.com
const _configuredServer = String.fromEnvironment('SERVER_URL');

String get serverUrl {
  if (_configuredServer.isNotEmpty) return _configuredServer;
  // The Android emulator reaches the computer it runs on at 10.0.2.2.
  if (!kIsWeb && Platform.isAndroid) return 'http://10.0.2.2:8080';
  return 'http://localhost:8080';
}

class ApiException implements Exception {
  ApiException(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class Message {
  Message({required this.id, required this.from, required this.to, required this.text, required this.createdAt});

  factory Message.fromJson(Map<String, dynamic> j) => Message(
    id: j['id'] as int,
    from: j['from'] as String,
    to: j['to'] as String,
    text: j['text'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
  );

  final int id;
  final String from;
  final String to;
  final String text;
  final DateTime createdAt;
}

class ChatSummary {
  ChatSummary({required this.phone, required this.lastText, required this.lastFrom, required this.lastAt});

  factory ChatSummary.fromJson(Map<String, dynamic> j) {
    final last = j['lastMessage'] as Map<String, dynamic>;
    return ChatSummary(
      phone: j['phone'] as String,
      lastText: last['text'] as String,
      lastFrom: last['from'] as String,
      lastAt: DateTime.fromMillisecondsSinceEpoch(last['createdAt'] as int),
    );
  }

  final String phone;
  final String lastText;
  final String lastFrom;
  final DateTime lastAt;
}

class Api {
  Api(this.token);
  String? token;

  Future<Map<String, dynamic>> _send(String method, String path, [Object? body]) async {
    final uri = Uri.parse('$serverUrl$path');
    final headers = {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'};
    http.Response res;
    try {
      res = method == 'GET'
          ? await http.get(uri, headers: headers).timeout(const Duration(seconds: 15))
          : await http.post(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(const Duration(seconds: 15));
    } catch (_) {
      throw ApiException('Can\'t reach the Motobaze server. Check your internet connection.');
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException('The server sent an unexpected answer (${res.statusCode}).', res.statusCode);
    }
    if (res.statusCode != 200) {
      throw ApiException(json['error'] as String? ?? 'Something went wrong', res.statusCode);
    }
    return json;
  }

  Future<(String token, String phone)> signUp(String phone, String password) async {
    final j = await _send('POST', '/api/signup', {'phone': phone, 'password': password});
    return (j['token'] as String, (j['user'] as Map)['phone'] as String);
  }

  Future<(String token, String phone)> logIn(String phone, String password) async {
    final j = await _send('POST', '/api/login', {'phone': phone, 'password': password});
    return (j['token'] as String, (j['user'] as Map)['phone'] as String);
  }

  Future<void> logOut() => _send('POST', '/api/logout');

  Future<String> me() async => ((await _send('GET', '/api/me'))['user'] as Map)['phone'] as String;

  /// Returns the number as the server stores it, or throws if nobody uses it.
  Future<String> findUser(String phone) async =>
      ((await _send('GET', '/api/users/${Uri.encodeComponent(phone)}'))['user'] as Map)['phone'] as String;

  /// Whether I have blocked this number.
  Future<bool> isBlocked(String phone) async =>
      (await _send('GET', '/api/users/${Uri.encodeComponent(phone)}'))['blocked'] as bool;

  Future<void> block(String phone) => _send('POST', '/api/block', {'phone': phone});

  Future<void> unblock(String phone) => _send('POST', '/api/unblock', {'phone': phone});

  Future<void> report(String phone, String reason) => _send('POST', '/api/report', {'phone': phone, 'reason': reason});

  Future<void> deleteAccount(String password) => _send('POST', '/api/account/delete', {'password': password});

  Future<List<ChatSummary>> chats() async => ((await _send('GET', '/api/chats'))['chats'] as List)
      .map((c) => ChatSummary.fromJson(c as Map<String, dynamic>))
      .toList();

  Future<List<Message>> messages(String phone, {int? before}) async {
    final q = before == null ? '' : '?before=$before';
    final j = await _send('GET', '/api/messages/${Uri.encodeComponent(phone)}$q');
    return (j['messages'] as List).map((m) => Message.fromJson(m as Map<String, dynamic>)).toList();
  }

  Future<Message> send(String to, String text) async => Message.fromJson(
    (await _send('POST', '/api/messages', {'to': to, 'text': text}))['message'] as Map<String, dynamic>,
  );
}
