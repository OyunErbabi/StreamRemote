import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/connection_settings.dart';

enum StreamlabsConnectionState {
  disconnected,
  connecting,
  authenticating,
  connected,
  error,
}

enum RecordingState {
  offline,
  starting,
  recording,
  stopping,
  writing,
}

/// Client for Streamlabs Desktop Remote Control API (JSON-RPC 2.0 over SockJS WebSocket).
class StreamlabsClient extends ChangeNotifier {
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _elapsedTimer;
  Timer? _pollTimer;

  int _nextRequestId = 1;
  int? _authRequestId;
  int? _getModelRequestId;
  int? _toggleRequestId;

  StreamlabsConnectionState _connectionState = StreamlabsConnectionState.disconnected;
  RecordingState _recordingState = RecordingState.offline;
  DateTime? _recordingStartTime;
  Duration _recordingDuration = Duration.zero;
  String? _errorMessage;
  ConnectionSettings? _activeSettings;

  StreamlabsConnectionState get connectionState => _connectionState;
  RecordingState get recordingState => _recordingState;
  Duration get recordingDuration => _recordingDuration;
  String? get errorMessage => _errorMessage;
  ConnectionSettings? get activeSettings => _activeSettings;

  bool get isConnected => _connectionState == StreamlabsConnectionState.connected;
  bool get isRecording => _recordingState == RecordingState.recording;
  bool get isTransitioning =>
      _recordingState == RecordingState.starting ||
      _recordingState == RecordingState.stopping ||
      _recordingState == RecordingState.writing;

  /// Connects to Streamlabs Desktop SockJS WebSocket endpoint and authenticates.
  Future<void> connect(ConnectionSettings settings) async {
    await disconnect(notify: false);

    _activeSettings = settings;
    if (!settings.isValid) {
      _connectionState = StreamlabsConnectionState.error;
      _errorMessage = 'Please enter a valid IP, port and token.';
      notifyListeners();
      return;
    }

    _connectionState = StreamlabsConnectionState.connecting;
    _errorMessage = null;
    notifyListeners();

    final serverId = Random().nextInt(900) + 100;
    final sessionId = _randomSessionId(8);
    final uri = 'ws://${settings.ip.trim()}:${settings.port}/api/$serverId/$sessionId/websocket';

    try {
      final socket = await WebSocket.connect(uri).timeout(const Duration(seconds: 6));
      _socket = socket;
      _socketSub = socket.listen(
        _onRawMessage,
        onError: (Object err) {
          _handleDisconnect('Connection error: $err', isError: true);
        },
        onDone: () {
          if (_connectionState != StreamlabsConnectionState.disconnected) {
            _handleDisconnect('Connection closed.', isError: _connectionState != StreamlabsConnectionState.connected);
          }
        },
      );
    } on TimeoutException {
      _handleDisconnect('Connection timed out. Check the IP and port.', isError: true);
    } catch (e) {
      _handleDisconnect('Could not connect: $e', isError: true);
    }
  }

  /// Disconnects from Streamlabs Desktop.
  Future<void> disconnect({bool notify = true}) async {
    _stopTimers();
    await _socketSub?.cancel();
    _socketSub = null;
    await _socket?.close();
    _socket = null;

    _authRequestId = null;
    _getModelRequestId = null;
    _toggleRequestId = null;

    _connectionState = StreamlabsConnectionState.disconnected;
    _recordingState = RecordingState.offline;
    _recordingStartTime = null;
    _recordingDuration = Duration.zero;
    _errorMessage = null;

    if (notify) {
      notifyListeners();
    }
  }

  /// Toggles recording in Streamlabs Desktop.
  void toggleRecording() {
    if (!isConnected || _socket == null) return;
    _toggleRequestId = _sendRpc(
      method: 'toggleRecording',
      resource: 'StreamingService',
    );
  }

  void _onRawMessage(dynamic raw) {
    if (raw is! String || raw.isEmpty) return;

    final frameType = raw[0];
    if (frameType == 'o') {
      // SockJS open frame -> send authentication request.
      final token = _activeSettings?.token.trim() ?? '';
      _connectionState = StreamlabsConnectionState.authenticating;
      _authRequestId = _sendRpc(
        method: 'auth',
        resource: 'TcpServerService',
        args: [token],
      );
      notifyListeners();
      return;
    }

    if (frameType == 'h') {
      // SockJS heartbeat frame.
      return;
    }

    if (frameType == 'c') {
      // SockJS close frame: c[code,"reason"]
      _handleDisconnect('The server closed the connection.', isError: true);
      return;
    }

    if (frameType == 'a') {
      final messages = parseSockJsArrayFrame(raw);
      for (final msg in messages) {
        _handleRpcMessage(msg);
      }
    }
  }

  void _handleRpcMessage(Map<String, dynamic> msg) {
    final id = msg['id'];
    final error = msg['error'];

    if (error != null) {
      final message = error is Map ? (error['message']?.toString() ?? error.toString()) : error.toString();
      if (id == _authRequestId) {
        _handleDisconnect('Authentication failed: the token may be wrong.', isError: true);
      } else {
        _errorMessage = 'API error: $message';
        notifyListeners();
      }
      return;
    }

    final result = msg['result'];

    if (id == _authRequestId) {
      _connectionState = StreamlabsConnectionState.connected;
      _errorMessage = null;
      _requestModel();
      _subscribeRecordingChanges();
      _startPollTimer();
      notifyListeners();
      return;
    }

    if (id == _getModelRequestId && result is Map<String, dynamic>) {
      _applyStreamingModel(result);
      return;
    }

    // Streamlabs pushes subscribed events as result with _type == 'EVENT'.
    if (result is Map<String, dynamic> && result['_type'] == 'EVENT') {
      final resourceId = result['resourceId']?.toString() ?? '';
      if (resourceId.contains('recordingStatusChange')) {
        final statusStr = result['data']?.toString() ?? '';
        _updateRecordingState(parseRecordingStatus(statusStr), startTime: null);
      }
      return;
    }

    if (id == _toggleRequestId) {
      // Refresh model shortly after toggle to ensure state and timestamp stay in sync.
      _requestModel();
    }
  }

  void _requestModel() {
    _getModelRequestId = _sendRpc(
      method: 'getModel',
      resource: 'StreamingService',
    );
  }

  void _subscribeRecordingChanges() {
    _sendRpc(
      method: 'recordingStatusChange',
      resource: 'StreamingService',
    );
  }

  int _sendRpc({
    required String method,
    required String resource,
    List<dynamic> args = const [],
  }) {
    final id = _nextRequestId++;
    final payload = {
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': {
        'resource': resource,
        'args': args,
      },
    };
    // SockJS WebSocket transport expects a JSON-encoded array of JSON strings.
    _socket?.add(jsonEncode([jsonEncode(payload)]));
    return id;
  }

  void _applyStreamingModel(Map<String, dynamic> model) {
    final statusStr = model['recordingStatus']?.toString() ?? 'offline';
    final parsedState = parseRecordingStatus(statusStr);
    final parsedTime = parseRecordingStartTime(model['recordingStatusTime']);
    _updateRecordingState(parsedState, startTime: parsedTime);
  }

  void _updateRecordingState(RecordingState newState, {DateTime? startTime}) {
    final changed = _recordingState != newState;
    _recordingState = newState;

    if (newState == RecordingState.recording) {
      if (startTime != null) {
        _recordingStartTime = startTime;
      } else {
        _recordingStartTime ??= DateTime.now();
      }
      _syncElapsedDuration();
      _ensureElapsedTimer();
    } else {
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
      _recordingStartTime = null;
      _recordingDuration = Duration.zero;
    }

    if (changed || newState == RecordingState.recording) {
      notifyListeners();
    }
  }

  void _ensureElapsedTimer() {
    _elapsedTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _syncElapsedDuration();
      notifyListeners();
    });
  }

  void _syncElapsedDuration() {
    final start = _recordingStartTime;
    if (start == null) {
      _recordingDuration = Duration.zero;
      return;
    }
    final diff = DateTime.now().difference(start);
    _recordingDuration = diff.isNegative ? Duration.zero : diff;
  }

  void _startPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (isConnected) {
        _requestModel();
      }
    });
  }

  void _stopTimers() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _handleDisconnect(String message, {required bool isError}) {
    _stopTimers();
    _socketSub?.cancel();
    _socketSub = null;
    _socket?.close();
    _socket = null;

    _connectionState = isError ? StreamlabsConnectionState.error : StreamlabsConnectionState.disconnected;
    _recordingState = RecordingState.offline;
    _recordingStartTime = null;
    _recordingDuration = Duration.zero;
    _errorMessage = isError ? message : null;
    notifyListeners();
  }

  static String _randomSessionId(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  /// Parses a SockJS `a[...]` frame into a list of decoded JSON-RPC maps.
  static List<Map<String, dynamic>> parseSockJsArrayFrame(String frame) {
    if (!frame.startsWith('a')) return const [];
    try {
      final decoded = jsonDecode(frame.substring(1));
      if (decoded is! List) return const [];
      final results = <Map<String, dynamic>>[];
      for (final item in decoded) {
        if (item is String) {
          final inner = jsonDecode(item);
          if (inner is Map<String, dynamic>) {
            results.add(inner);
          }
        } else if (item is Map<String, dynamic>) {
          results.add(item);
        }
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  /// Parses Streamlabs `recordingStatus` string into [RecordingState].
  static RecordingState parseRecordingStatus(String status) {
    switch (status.toLowerCase()) {
      case 'recording':
        return RecordingState.recording;
      case 'starting':
        return RecordingState.starting;
      case 'stopping':
        return RecordingState.stopping;
      case 'writing':
        return RecordingState.writing;
      case 'offline':
      default:
        return RecordingState.offline;
    }
  }

  /// Parses Streamlabs `recordingStatusTime` (ISO-8601 string or epoch ms/s).
  static DateTime? parseRecordingStartTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) {
      // Treat values > 1e12 as milliseconds, otherwise seconds.
      return raw > 1000000000000
          ? DateTime.fromMillisecondsSinceEpoch(raw)
          : DateTime.fromMillisecondsSinceEpoch(raw * 1000);
    }
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw)?.toLocal();
    }
    return null;
  }

  @override
  void dispose() {
    _stopTimers();
    _socketSub?.cancel();
    _socket?.close();
    super.dispose();
  }
}
