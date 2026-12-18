import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/core/protocol.dart';
import 'package:besiro/signaling/server_devices_page.dart';
import 'package:besiro/ui/app_theme.dart';

void main() {
  testWidgets('remote view uses floating controls and supports zoom controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final status = ValueNotifier('正在建立视频连接…');
    final ready = ValueNotifier(false);
    final screens = ValueNotifier(
      const HostScreenState(screens: [], selectedIndex: 0),
    );
    final inputFocus = ValueNotifier(false);
    addTearDown(status.dispose);
    addTearDown(ready.dispose);
    addTearDown(screens.dispose);
    addTearDown(inputFocus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ServerRemoteView(
          renderer: null,
          status: status,
          ready: ready,
          screens: screens,
          inputFocus: inputFocus,
          sendControl: (_) async {},
          onClose: () async {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('关闭远程会话'), findsOneWidget);
    expect(find.byTooltip('进入缩放浏览'), findsOneWidget);

    await tester.tap(find.byTooltip('进入缩放浏览'));
    await tester.pump();

    expect(find.text('缩放浏览'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.byTooltip('放大'));
    await tester.pump();
    expect(find.text('150%'), findsOneWidget);

    await tester.tap(find.byTooltip('恢复 100%'));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
