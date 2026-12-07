import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_remote/main.dart';
import 'package:stream_remote/models/connection_settings.dart';
import 'package:stream_remote/services/streamlabs_client.dart';

void main() {
  group('StreamlabsClient helpers', () {
    test('parseSockJsArrayFrame decodes JSON-RPC messages', () {
      const frame = 'a["{\\"jsonrpc\\":\\"2.0\\",\\"id\\":1,\\"result\\":true}"]';
      final parsed = StreamlabsClient.parseSockJsArrayFrame(frame);
      expect(parsed, hasLength(1));
      expect(parsed.first['id'], 1);
      expect(parsed.first['result'], true);
    });

    test('parseRecordingStatus maps statuses correctly', () {
      expect(StreamlabsClient.parseRecordingStatus('recording'), RecordingState.recording);
      expect(StreamlabsClient.parseRecordingStatus('starting'), RecordingState.starting);
      expect(StreamlabsClient.parseRecordingStatus('stopping'), RecordingState.stopping);
      expect(StreamlabsClient.parseRecordingStatus('writing'), RecordingState.writing);
      expect(StreamlabsClient.parseRecordingStatus('offline'), RecordingState.offline);
    });

    test('parseRecordingStartTime parses ISO string and epoch ms', () {
      final iso = StreamlabsClient.parseRecordingStartTime('2026-12-08T00:00:00.000Z');
      expect(iso, isNotNull);

      final epochMs = StreamlabsClient.parseRecordingStartTime(1700000000000);
      expect(epochMs, DateTime.fromMillisecondsSinceEpoch(1700000000000));
    });
  });

  test('ConnectionSettings saves and loads persisted values', () async {
    SharedPreferences.setMockInitialValues({});
    const settings = ConnectionSettings(
      ip: '192.168.1.42',
      port: 59650,
      token: 'secret-token',
    );
    await settings.save();

    final loaded = await ConnectionSettings.load();
    expect(loaded.ip, '192.168.1.42');
    expect(loaded.port, 59650);
    expect(loaded.token, 'secret-token');
    expect(loaded.isValid, isTrue);
  });

  testWidgets('StreamRemoteApp renders main remote UI', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const StreamRemoteApp());
    await tester.pumpAndSettle();

    expect(find.text('Stream Remote'), findsOneWidget);
    expect(find.text('Start Recording'), findsOneWidget);
    expect(find.text('Connection settings missing'), findsOneWidget);
  });
}
