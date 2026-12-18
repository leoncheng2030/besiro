import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/settings/app_settings.dart';
import 'package:besiro/settings/local_store.dart';
import 'package:besiro/settings/settings_page.dart';
import 'package:besiro/signaling/user_session.dart';
import 'package:besiro/ui/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final store = MemoryKeyValueStore();
    AppStorage.overrideForTesting(store);
    await AppSettingsController.initialize();
    await UserSessionController.initialize(store: store);
  });

  test('settings are persisted and restored', () async {
    await AppSettingsController.instance.update(
      const RemoteSettings(
        accent: AppAccent.violet,
        quality: VideoQuality.high,
        maxBitrateKbps: 8000,
        maxFps: 24,
        adaptiveMedia: false,
        showSessionStats: false,
        autoAcceptSameAccount: true,
        launchAtStartup: true,
        trustedControllers: [
          TrustedController(deviceId: '123456789', displayName: 'Mate 60 Pro'),
        ],
        stunUrls: 'stun:example.test:3478',
      ),
    );

    await AppSettingsController.initialize();

    final restored = AppSettingsController.instance.value;
    expect(restored.accent, AppAccent.violet);
    expect(restored.quality, VideoQuality.high);
    expect(restored.maxBitrateKbps, 8000);
    expect(restored.maxFps, 24);
    expect(restored.adaptiveMedia, isFalse);
    expect(restored.showSessionStats, isFalse);
    expect(restored.autoAcceptSameAccount, isTrue);
    expect(restored.launchAtStartup, isTrue);
    expect(restored.trustedControllers.single.deviceId, '123456789');
    expect(restored.trustedControllers.single.displayName, 'Mate 60 Pro');
    expect(restored.stunUrls, 'stun:example.test:3478');
  });

  test('older default 30 FPS setting migrates to the 60 FPS target', () {
    final migrated = RemoteSettings.fromJson(const {'maxFps': 30});
    final explicit = RemoteSettings.fromJson(const {
      'schemaVersion': 2,
      'maxFps': 30,
    });

    expect(migrated.maxFps, 60);
    expect(explicit.maxFps, 30);
    expect(migrated.autoAcceptSameAccount, isFalse);
    expect(migrated.launchAtStartup, isFalse);
  });

  test('defaults to a local self-hosted signaling server', () {
    const settings = RemoteSettings();

    expect(settings.signalServerUrl, RemoteSettings.defaultSignalServerUrl);
    expect(settings.signalServerUrl, 'http://127.0.0.1:8000');
  });

  test('legacy settings and session keys migrate to Besiro keys', () async {
    final store = MemoryKeyValueStore();
    await store.setString(
      'rc_remote.settings.v1',
      jsonEncode(const RemoteSettings(accent: AppAccent.green).toJson()),
    );
    await store.setString(
      'rc.auth.user_session',
      jsonEncode({
        'access_token': 'legacy-token',
        'expires_at':
            DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            Duration.millisecondsPerSecond,
        'user': {
          'user_id': 'usr_legacy',
          'username': 'legacy',
          'display_name': 'Legacy User',
        },
      }),
    );

    await AppSettingsController.initialize(store: store);
    await UserSessionController.initialize(store: store);

    expect(AppSettingsController.instance.value.accent, AppAccent.green);
    expect(UserSessionController.instance.isAuthenticated, isTrue);
    expect(await store.getString('besiro.settings.v1'), isNotNull);
    expect(await store.getString('besiro.auth.user_session'), isNotNull);
    expect(await store.getString('rc_remote.settings.v1'), isNull);
    expect(await store.getString('rc.auth.user_session'), isNull);
  });

  testWidgets('settings page exposes working controls', (tester) async {
    const windowChannel = MethodChannel('besiro/window');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async => null);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(windowChannel, null),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SettingsPage())),
    );

    expect(find.text('视频画质'), findsOneWidget);
    expect(find.text('最大码率'), findsOneWidget);
    expect(find.text('最大帧率'), findsOneWidget);
    expect(find.text('自适应画面'), findsOneWidget);
    expect(find.text('显示实时遥测'), findsOneWidget);
    expect(find.text('主题颜色'), findsOneWidget);
    expect(find.text('连接与安全'), findsOneWidget);
    expect(find.text('允许同账号设备自动批准'), findsOneWidget);
    expect(find.text('启动与托盘'), findsOneWidget);
    expect(find.text('受信任设备'), findsOneWidget);
    expect(find.text(AppAccent.blue.label), findsOneWidget);
    expect(find.text(AppAccent.teal.label), findsOneWidget);
    expect(find.text(AppAccent.green.label), findsOneWidget);
    expect(find.text(AppAccent.violet.label), findsOneWidget);
    expect(find.text('STUN / TURN'), findsNothing);
    expect(find.text('保存网络配置'), findsNothing);

    await tester.tap(find.text(AppAccent.green.label));
    await tester.pumpAndSettle();
    expect(AppSettingsController.instance.value.accent, AppAccent.green);

    await tester.ensureVisible(find.text('流畅'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('流畅'));
    await tester.pumpAndSettle();
    expect(AppSettingsController.instance.value.quality, VideoQuality.smooth);

    final autoAccept = find.byKey(const Key('auto-accept-same-account'));
    await tester.ensureVisible(autoAccept);
    await tester.pumpAndSettle();
    await tester.tap(autoAccept);
    await tester.pumpAndSettle();
    expect(AppSettingsController.instance.value.autoAcceptSameAccount, isTrue);

    final launchAtStartup = find.byKey(const Key('launch-at-startup'));
    await tester.ensureVisible(launchAtStartup);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: launchAtStartup, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(AppSettingsController.instance.value.launchAtStartup, isTrue);
  });
}
