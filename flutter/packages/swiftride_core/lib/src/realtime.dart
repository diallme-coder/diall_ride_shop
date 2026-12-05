import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'config.dart';
import 'models.dart';

class RealtimeEvent {
  RealtimeEvent(this.name, this.data);
  final String name;
  final Map<String, dynamic> data;
}

/// Socket.IO connection to the API. Events arrive on [events]; use [on] to filter one kind.
class RealtimeClient {
  static const eventNames = [
    'job:updated', 'job:offer', 'job:offer_closed', 'job:released',
    'driver:location', 'merchant:order', 'account:updated',
  ];

  io.Socket? _socket;
  Future<String?> Function()? _tokenProvider;
  bool _reauthing = false;
  int _failures = 0;
  final _events = StreamController<RealtimeEvent>.broadcast();
  final connected = ValueNotifier<bool>(false);

  Stream<RealtimeEvent> get events => _events.stream;
  Stream<Map<String, dynamic>> on(String name) => events.where((e) => e.name == name).map((e) => e.data);

  /// [tokenProvider] returns a fresh access token (refreshing it if needed).
  Future<void> connect(Future<String?> Function() tokenProvider) async {
    _tokenProvider = tokenProvider;
    final token = await tokenProvider();
    if (token == null) return;
    disconnect();
    final socket = io.io(
      AppConfig.apiUrl,
      io.OptionBuilder().setTransports(['websocket']).setAuth({'token': token}).disableAutoConnect().enableReconnection().build(),
    );
    for (final name in eventNames) {
      socket.on(name, (data) => _events.add(RealtimeEvent(name, asMap(data))));
    }
    socket.onConnect((_) {
      connected.value = true;
      _failures = 0;
    });
    socket.onDisconnect((_) => connected.value = false);
    socket.onConnectError((_) => _reauthenticate());
    socket.connect();
    _socket = socket;
  }

  /// Access tokens are short-lived: when the socket is refused, reconnect with a fresh one.
  Future<void> _reauthenticate() async {
    if (_reauthing || _tokenProvider == null) return;
    _reauthing = true;
    _failures++;
    try {
      // Back off 2s, 4s, 6s … up to 30s while the server is unreachable.
      await Future<void>.delayed(Duration(seconds: (_failures * 2).clamp(2, 30).toInt()));
      await connect(_tokenProvider!);
    } finally {
      _reauthing = false;
    }
  }

  Future<Map<String, dynamic>?> request(String event, Map<String, dynamic> payload) {
    final socket = _socket;
    if (socket == null || !socket.connected) return Future.value(null);
    final completer = Completer<Map<String, dynamic>?>();
    socket.emitWithAck(event, payload, ack: (dynamic response) {
      if (!completer.isCompleted) completer.complete(asMap(response));
    });
    return completer.future.timeout(const Duration(seconds: 8), onTimeout: () => null);
  }

  Future<Map<String, dynamic>?> subscribeJob(String jobId) => request('job:subscribe', {'jobId': jobId});
  void unsubscribeJob(String jobId) => _socket?.emit('job:unsubscribe', {'jobId': jobId});
  Future<Map<String, dynamic>?> subscribeOps() => request('ops:subscribe', {});

  /// Returns false when the socket is down so the caller can fall back to HTTP.
  bool sendLocation({required double lat, required double lng, double? heading, double? speedKmh}) {
    final socket = _socket;
    if (socket == null || !socket.connected) return false;
    socket.emit('driver:location', {'lat': lat, 'lng': lng, 'heading': heading, 'speedKmh': speedKmh});
    return true;
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    connected.value = false;
  }
}
