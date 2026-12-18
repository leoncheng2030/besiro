import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/app.dart';
import 'package:besiro/settings/app_settings.dart';
import 'package:besiro/settings/local_store.dart';
import 'package:besiro/signaling/server_devices_page.dart';
import 'package:besiro/signaling/user_session.dart';
import 'package:besiro/ui/app_theme.dart';
import 'package:besiro/ui/besiro_mark.dart';
import 'package:besiro/ui/home_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryKeyValueStore store;

  setUp(() async {
    store = MemoryKeyValueStore();
    AppStorage.overrideForTesting(store);
    await AppSettingsController.initialize();
    await store.setString(
      'besiro.auth.user_session',
      jsonEncode({
        'access_token': 'test-user-token',
        'expires_at':
            DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            Duration.millisecondsPerSecond,
        'user': {
          'user_id': 'usr_test',
          'username': 'tester',
          'display_name': 'Tester',
        },
      }),
    );
    await UserSessionController.initialize(store: store);
  });

  testWidgets('shows the primary connection workflow', (tester) async {
    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));

    expect(find.text('远程协助'), findsWidgets);
    expect(find.text('本机设备'), findsOneWidget);
    expect(find.text('本机识别码'), findsOneWidget);
    expect(find.text('链接密钥'), findsWidgets);
    expect(find.text('被控端 ID'), findsOneWidget);
    expect(find.text('发起远程连接'), findsOneWidget);
    expect(find.text('一键复制'), findsOneWidget);
    expect(find.byTooltip('一键复制设备 ID 和链接密钥'), findsOneWidget);
  });

  testWidgets('uses the Besiro mark in the application chrome', (tester) async {
    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));

    expect(find.byType(BesiroMark), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop navigation opens the device list page', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));

    expect(find.byKey(const Key('nav-device-list')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-device-list')));
    await tester.pumpAndSettle();

    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 1);
    expect(find.text('设备列表'), findsWidgets);
    expect(find.text('本机上线后可查看其他在线设备'), findsOneWidget);
  });

  testWidgets('remote assistance blocks stack with two-column fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));

    final localTitle = tester.getTopLeft(find.text('本机设备')).dy;
    final connectTitle = tester.getTopLeft(find.text('连接远程设备')).dy;
    expect(connectTitle, greaterThan(localTitle + 100));

    final inputs = find.descendant(
      of: find.byType(ServerDevicesPage),
      matching: find.byType(TextField),
    );
    expect(inputs, findsNWidgets(2));
    expect(
      tester.getTopLeft(inputs.at(0)).dy,
      closeTo(tester.getTopLeft(inputs.at(1)).dy, 1),
    );
    expect(find.byType(Scrollbar), findsNothing);
  });

  testWidgets('accent setting updates the app theme immediately', (
    tester,
  ) async {
    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));

    var context = tester.element(find.byType(HomePage));
    expect(Theme.of(context).colorScheme.primary, AppAccent.blue.color);

    await AppSettingsController.instance.update(
      AppSettingsController.instance.value.copyWith(accent: AppAccent.violet),
    );
    await tester.pumpAndSettle();

    context = tester.element(find.byType(HomePage));
    expect(Theme.of(context).colorScheme.primary, AppAccent.violet.color);
  });

  testWidgets('phone layout renders without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('远程协助'), findsWidgets);
    expect(find.text('发起远程连接'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('login and registration remain available on phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await UserSessionController.instance.logout();

    await tester.pumpWidget(const BesiroApp(autoConnectSignaling: false));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('注册'), findsOneWidget);
    expect(find.byKey(const Key('signal-server-url')), findsOneWidget);
    expect(find.text('信令服务器地址'), findsOneWidget);

    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('显示名称'), findsOneWidget);
    expect(find.text('注册并继续'), findsOneWidget);
  });
}
