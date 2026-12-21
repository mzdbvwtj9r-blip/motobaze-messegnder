import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// Who is logged in, plus the live connection that delivers new messages.
class Session extends ChangeNotifier {
  final api = Api(null);
  String? phone;
  bool online = false;
  bool get loggedIn => phone != null;

  final _messages = StreamController<Message>.broadcast();
  final _reconnected = StreamController<void>.broadcast();

  /// Every new message sent to or by this account, as it happens.
  Stream<Message> get messages => _messages.stream;

  /// Fires after the connection comes back, so screens can fetch anything missed.
  Stream<void> get reconnected => _reconnected.stream;

  WebSocketChannel? _channel;
  Timer? _retry;
  int _attempt = 0;
  bool _wasOnline = false;

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final saved = prefs.getString('phone');
    if (token == null || saved == null) return;
    api.token = token;
    phone = saved;
    _connect();
  }

  Future<void> signUp(String phoneNumber, String password) async => _start(await api.signUp(phoneNumber, password));

  Future<void> logIn(String phoneNumber, String password) async => _start(await api.logIn(phoneNumber, password));

  Future<void> _start((String, String) result) async {
    final (token, number) = result;
    api.token = token;
    phone = number;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', token);
    await prefs.setString('phone', number);
    notifyListeners();
    _connect();
  }

  Future<void> logOut() async {
    try {
      await api.logOut();
    } catch (_) {
      // Log out on this device even if the server can't be reached.
    }
    await _clear();
  }

  /// Permanently deletes this account and its messages from the server.
  Future<void> deleteAccount(String password) async {
    await api.deleteAccount(password);
    await _clear();
  }

  Future<void> _clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('phone');
    api.token = null;
    phone = null;
    _wasOnline = false;
    _disconnect();
    notifyListeners();
  }

  void _connect() {
    _disconnect();
    final token = api.token;
    if (token == null) return;
    final wsUrl = serverUrl.replaceFirst(RegExp('^http'), 'ws');
    final channel = WebSocketChannel.connect(Uri.parse('$wsUrl/ws?token=${Uri.encodeComponent(token)}'));
    _channel = channel;
    channel.ready
        .then((_) {
          if (_channel != channel) return;
          _attempt = 0;
          _setOnline(true);
          if (_wasOnline) _reconnected.add(null);
          _wasOnline = true;
        })
        .catchError((Object _) {
          _onDropped(channel);
        });
    channel.stream.listen(
      (data) {
        final json = jsonDecode(data as String) as Map<String, dynamic>;
        if (json['type'] == 'message') {
          _messages.add(Message.fromJson(json['message'] as Map<String, dynamic>));
        }
      },
      onDone: () => _onDropped(channel),
      onError: (Object _) => _onDropped(channel),
      cancelOnError: true,
    );
  }

  Future<void> _onDropped(WebSocketChannel channel) async {
    if (_channel != channel) return;
    _channel = null;
    _setOnline(false);
    // A rejected token means this account was logged out elsewhere.
    try {
      await api.me();
    } on ApiException catch (e) {
      if (e.status == 401) {
        await _clear();
        return;
      }
    }
    if (!loggedIn) return;
    final seconds = [1, 2, 5, 10, 30][_attempt.clamp(0, 4)];
    _attempt++;
    _retry = Timer(Duration(seconds: seconds), _connect);
  }

  void _disconnect() {
    _retry?.cancel();
    _retry = null;
    final c = _channel;
    _channel = null;
    c?.sink.close();
    _setOnline(false);
  }

  void _setOnline(bool value) {
    if (online == value) return;
    online = value;
    notifyListeners();
  }
}
