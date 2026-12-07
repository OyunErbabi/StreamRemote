import 'package:shared_preferences/shared_preferences.dart';

/// Persisted connection settings for Streamlabs Desktop Remote Control.
class ConnectionSettings {
  const ConnectionSettings({
    required this.ip,
    required this.port,
    required this.token,
  });

  static const int defaultPort = 59650;

  static const String _keyIp = 'streamlabs_ip';
  static const String _keyPort = 'streamlabs_port';
  static const String _keyToken = 'streamlabs_token';

  final String ip;
  final int port;
  final String token;

  bool get isValid => ip.trim().isNotEmpty && port > 0 && port <= 65535 && token.trim().isNotEmpty;

  static Future<ConnectionSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return ConnectionSettings(
      ip: prefs.getString(_keyIp) ?? '',
      port: prefs.getInt(_keyPort) ?? defaultPort,
      token: prefs.getString(_keyToken) ?? '',
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyIp, ip.trim());
    await prefs.setInt(_keyPort, port);
    await prefs.setString(_keyToken, token.trim());
  }
}
