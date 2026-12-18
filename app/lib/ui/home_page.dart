import 'dart:io';

import 'package:flutter/material.dart';

import '../settings/settings_page.dart';
import '../signaling/server_devices_page.dart';
import '../signaling/user_session.dart';
import 'app_theme.dart';
import 'besiro_mark.dart';
import 'device_list_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.autoConnectSignaling = true});

  final bool autoConnectSignaling;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  var _index = 0;
  final _serverDevices = ServerDevicesController();

  @override
  void dispose() {
    _serverDevices.dispose();
    super.dispose();
  }

  void _selectPage(int value) {
    if (_index == value) return;
    setState(() => _index = value);
  }

  void _connectDevice(Map<String, dynamic> device) {
    final deviceId = device['device_id']?.toString();
    if (deviceId == null || deviceId.isEmpty) return;
    _serverDevices.selectDevice(deviceId, trusted: device['trusted'] == true);
    if (_index != 0) setState(() => _index = 0);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1050;
    final content = IndexedStack(
      index: _index,
      children: [
        ServerDevicesPage(
          autoConnect: widget.autoConnectSignaling,
          showInlineDevices: false,
          controller: _serverDevices,
        ),
        DeviceListPage(controller: _serverDevices, onConnect: _connectDevice),
        const SettingsPage(),
      ],
    );
    final mainContent = _TechBackdrop(child: content);

    if (wide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              _DesktopSidebar(
                index: _index,
                showBrand: !Platform.isWindows,
                serverDevices: _serverDevices,
                onDestinationSelected: _selectPage,
              ),
              Expanded(child: mainContent),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _MobileHeader(onOpenSettings: () => _selectPage(2)),
            Expanded(child: mainContent),
          ],
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppPalette.surface,
          border: Border(top: BorderSide(color: AppPalette.border)),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _selectPage,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.desktop_windows_outlined),
              selectedIcon: Icon(Icons.desktop_windows_rounded),
              label: '远程协助',
            ),
            NavigationDestination(
              icon: Icon(Icons.devices_other_outlined),
              selectedIcon: Icon(Icons.devices_other_rounded),
              label: '设备列表',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune_rounded),
              label: '设置',
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileHeader extends StatelessWidget {
  const _MobileHeader({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final user = UserSessionController.instance.session?.user;
    final name = user?.displayName.isNotEmpty == true
        ? user!.displayName
        : user?.username ?? '用户';
    final initial = name.isEmpty ? 'R' : name.substring(0, 1).toUpperCase();

    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: AppPalette.surface,
        border: Border(bottom: BorderSide(color: AppPalette.border)),
      ),
      child: Row(
        children: [
          const BesiroMark(size: 38),
          const SizedBox(width: 11),
          const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Besiro',
                style: TextStyle(
                  color: AppPalette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.1,
                ),
              ),
              Text(
                '安全远程协助',
                style: TextStyle(
                  color: AppPalette.textMuted,
                  fontSize: 10.5,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
          const Spacer(),
          Semantics(
            button: true,
            label: '打开设置',
            child: InkWell(
              onTap: onOpenSettings,
              customBorder: const CircleBorder(),
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initial,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.index,
    required this.onDestinationSelected,
    required this.serverDevices,
    this.showBrand = true,
  });

  final int index;
  final ValueChanged<int> onDestinationSelected;
  final ServerDevicesController serverDevices;
  final bool showBrand;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 252,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppPalette.sidebar, Color(0xFF0B141C)],
        ),
        border: Border(right: BorderSide(color: AppPalette.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showBrand)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: Row(
                children: [
                  BesiroMark(),
                  SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Besiro',
                        style: TextStyle(
                          color: AppPalette.textOnDark,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        '安全远程协助',
                        style: TextStyle(
                          color: AppPalette.textOnDarkMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 18),
          _SidebarItem(
            icon: Icons.desktop_windows_outlined,
            selectedIcon: Icons.desktop_windows_rounded,
            label: '远程协助',
            selected: index == 0,
            onTap: () => onDestinationSelected(0),
          ),
          const SizedBox(height: 4),
          ListenableBuilder(
            listenable: serverDevices,
            builder: (context, _) => _SidebarItem(
              key: const Key('nav-device-list'),
              icon: Icons.devices_other_outlined,
              selectedIcon: Icons.devices_other_rounded,
              label: '设备列表',
              badgeCount: serverDevices.devices.length,
              selected: index == 1,
              onTap: () => onDestinationSelected(1),
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: AppPalette.textOnDarkMuted,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '连接全程加密',
                    style: TextStyle(
                      color: AppPalette.textOnDarkMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: AppPalette.success,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
          const Divider(
            color: AppPalette.borderStrong,
            indent: 18,
            endIndent: 18,
          ),
          const SizedBox(height: 8),
          _SidebarItem(
            icon: Icons.tune_outlined,
            selectedIcon: Icons.tune_rounded,
            label: '设置',
            selected: index == 2,
            onTap: () => onDestinationSelected(2),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: selected ? AppPalette.sidebarSelected : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: 20,
                  color: selected
                      ? Theme.of(context).colorScheme.secondary
                      : AppPalette.textOnDarkMuted,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected
                          ? AppPalette.textOnDark
                          : AppPalette.textOnDarkMuted,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (badgeCount != null && badgeCount! > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: const TextStyle(
                        color: AppPalette.textOnDarkMuted,
                        fontSize: 10,
                      ),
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

class _TechBackdrop extends StatelessWidget {
  const _TechBackdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.78, -1.05),
              radius: 1.28,
              colors: [
                accent.withValues(alpha: 0.1),
                AppPalette.background.withValues(alpha: 0),
              ],
            ),
          ),
        ),
        IgnorePointer(
          child: CustomPaint(
            painter: _TechGridPainter(color: accent.withValues(alpha: 0.04)),
          ),
        ),
        child,
      ],
    );
  }
}

class _TechGridPainter extends CustomPainter {
  const _TechGridPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.7;
    const spacing = 56.0;
    for (var x = 0.0; x <= size.width; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y <= size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_TechGridPainter oldDelegate) =>
      oldDelegate.color != color;
}
