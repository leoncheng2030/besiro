import 'package:flutter/material.dart';

import 'settings/app_settings.dart';
import 'signaling/user_session.dart';
import 'ui/account_page.dart';
import 'ui/app_theme.dart';
import 'ui/app_window_header.dart';
import 'ui/home_page.dart';

class BesiroApp extends StatelessWidget {
  const BesiroApp({super.key, this.autoConnectSignaling = true});

  final bool autoConnectSignaling;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppSettingsController.instance,
        UserSessionController.instance,
      ]),
      builder: (context, _) => MaterialApp(
        title: 'Besiro',
        debugShowCheckedModeBanner: false,
        scrollBehavior: const _AppScrollBehavior(),
        theme: buildAppTheme(AppSettingsController.instance.value.accent),
        builder: (context, child) => Material(
          color: AppPalette.background,
          child: Column(
            children: [
              const AppWindowHeader(),
              Expanded(child: child ?? const SizedBox.shrink()),
            ],
          ),
        ),
        home: UserSessionController.instance.isAuthenticated
            ? HomePage(autoConnectSignaling: autoConnectSignaling)
            : const AccountPage(),
      ),
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
