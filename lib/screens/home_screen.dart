import 'package:flutter/material.dart';

import '../models/connection_settings.dart';
import '../services/streamlabs_client.dart';
import 'settings_screen.dart';

/// Main remote control screen with Start/Stop Recording button and elapsed duration.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final StreamlabsClient _client = StreamlabsClient();
  ConnectionSettings _settings = const ConnectionSettings(
    ip: '',
    port: ConnectionSettings.defaultPort,
    token: '',
  );
  bool _loadingSettings = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final loaded = await ConnectionSettings.load();
    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _loadingSettings = false;
    });
    if (loaded.isValid) {
      await _client.connect(loaded);
    }
  }

  @override
  void dispose() {
    _client.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    final updated = await Navigator.of(context).push<ConnectionSettings>(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(initialSettings: _settings),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _settings = updated;
      });
      await _client.connect(updated);
    }
  }

  String _formatClock(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  String _formatMinutesText(Duration d) {
    final totalMinutes = d.inMinutes;
    if (totalMinutes < 1) {
      return 'Recording for ${d.inSeconds} second${d.inSeconds == 1 ? '' : 's'}';
    }
    return 'Recording for $totalMinutes minute${totalMinutes == 1 ? '' : 's'}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: _client,
      builder: (context, _) {
        final isConnected = _client.isConnected;
        final isRecording = _client.isRecording;
        final isTransitioning = _client.isTransitioning;
        final isBusyConnecting =
            _client.connectionState == StreamlabsConnectionState.connecting ||
            _client.connectionState == StreamlabsConnectionState.authenticating;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Stream Remote'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _ConnectionBadge(state: _client.connectionState),
              ),
              IconButton(
                tooltip: 'Settings',
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: _loadingSettings
                ? const Center(child: CircularProgressIndicator())
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    child: Column(
                      children: [
                        _buildConnectionBanner(theme),
                        const Spacer(),
                        if (isRecording) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.red.withValues(alpha: 0.5)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: const BoxDecoration(
                                    color: Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'RECORDING',
                                  style: TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _formatClock(_client.recordingDuration),
                            style: theme.textTheme.displayLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatMinutesText(_client.recordingDuration),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 36),
                        ] else ...[
                          Text(
                            _statusSubtitle(isConnected, isTransitioning, isBusyConnecting),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 36),
                        ],
                        _RecordButton(
                          isConnected: isConnected,
                          isRecording: isRecording,
                          isTransitioning: isTransitioning || isBusyConnecting,
                          onPressed: (isConnected && !isTransitioning) ? _client.toggleRecording : null,
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }

  String _statusSubtitle(bool isConnected, bool isTransitioning, bool isBusyConnecting) {
    if (!_settings.isValid) {
      return 'Enter the IP, port and token to get started.';
    }
    if (isBusyConnecting) {
      return 'Connecting to Streamlabs Desktop...';
    }
    if (!isConnected) {
      return 'Waiting for a connection to Streamlabs Desktop.';
    }
    if (isTransitioning) {
      return _client.recordingState == RecordingState.starting
          ? 'Starting recording...'
          : 'Stopping recording...';
    }
    return 'Ready to record';
  }

  Widget _buildConnectionBanner(ThemeData theme) {
    if (!_settings.isValid) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.tune_rounded),
          title: const Text('Connection settings missing'),
          subtitle: const Text('Add the IP, port and token.'),
          trailing: FilledButton(
            onPressed: _openSettings,
            child: const Text('Settings'),
          ),
        ),
      );
    }

    final state = _client.connectionState;
    final hasError = state == StreamlabsConnectionState.error || state == StreamlabsConnectionState.disconnected;

    return Card(
      child: ListTile(
        leading: Icon(
          _client.isConnected ? Icons.check_circle_rounded : Icons.wifi_tethering_off_rounded,
          color: _client.isConnected ? Colors.greenAccent : theme.colorScheme.error,
        ),
        title: Text('${_settings.ip}:${_settings.port}'),
        subtitle: Text(
          _client.errorMessage ??
              (_client.isConnected ? 'Connected to Streamlabs Desktop' : 'Not connected'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: hasError
            ? TextButton.icon(
                onPressed: () => _client.connect(_settings),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Connect'),
              )
            : null,
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.state});

  final StreamlabsConnectionState state;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      StreamlabsConnectionState.connected => ('Connected', Colors.greenAccent),
      StreamlabsConnectionState.connecting ||
      StreamlabsConnectionState.authenticating => ('Connecting', Colors.amberAccent),
      StreamlabsConnectionState.error => ('Error', Colors.redAccent),
      StreamlabsConnectionState.disconnected => ('Disconnected', Colors.grey),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.isConnected,
    required this.isRecording,
    required this.isTransitioning,
    required this.onPressed,
  });

  final bool isConnected;
  final bool isRecording;
  final bool isTransitioning;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bgColor = !isConnected
        ? theme.colorScheme.surfaceContainerHighest
        : (isRecording ? const Color(0xFF27272A) : const Color(0xFFDC2626));
    final borderColor = !isConnected
        ? theme.colorScheme.outlineVariant
        : (isRecording ? const Color(0xFFEF4444) : const Color(0xFFF87171));

    return SizedBox(
      width: 210,
      height: 210,
      child: Material(
        color: bgColor,
        shape: CircleBorder(
          side: BorderSide(color: borderColor, width: 3),
        ),
        elevation: isConnected ? 8 : 0,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Center(
            child: isTransitioning
                ? const SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(strokeWidth: 3.5),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isRecording ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
                        size: 56,
                        color: !isConnected
                            ? theme.colorScheme.onSurfaceVariant
                            : (isRecording ? const Color(0xFFEF4444) : Colors.white),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isRecording ? 'Stop Recording' : 'Start Recording',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: !isConnected
                              ? theme.colorScheme.onSurfaceVariant
                              : Colors.white,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
