import 'package:flutter/material.dart';

import '../signaling/server_devices_page.dart';
import 'app_theme.dart';

class DeviceListPage extends StatelessWidget {
  const DeviceListPage({
    super.key,
    required this.controller,
    required this.onConnect,
  });

  final ServerDevicesController controller;
  final ValueChanged<Map<String, dynamic>> onConnect;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final compact = MediaQuery.sizeOf(context).width < 700;
        final devices = controller.devices;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            compact ? 18 : 40,
            compact ? 24 : 38,
            compact ? 18 : 40,
            48,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '设备目录',
                              style: TextStyle(
                                color: AppPalette.textMuted,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                            SizedBox(height: 5),
                            Text(
                              '设备列表',
                              style: TextStyle(
                                color: AppPalette.textPrimary,
                                fontSize: 30,
                                height: 1.15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.7,
                              ),
                            ),
                            SizedBox(height: 7),
                            Text(
                              '查看当前账号下已上线的设备，并选择要连接的目标。',
                              style: TextStyle(
                                color: AppPalette.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${devices.length} 台设备',
                            style: const TextStyle(
                              color: AppPalette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: '刷新在线设备',
                            onPressed: controller.online
                                ? controller.refresh
                                : null,
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Container(
                    decoration: BoxDecoration(
                      color: AppPalette.surface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppPalette.border),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x52000000),
                          blurRadius: 28,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (devices.isEmpty)
                          _DeviceListEmptyState(
                            online: controller.online,
                            connecting: controller.connecting,
                          )
                        else
                          for (var index = 0; index < devices.length; index++)
                            _DeviceListRow(
                              device: devices[index],
                              showDivider: index < devices.length - 1,
                              selected:
                                  devices[index]['device_id']?.toString() ==
                                  controller.selectedDeviceId,
                              onConnect: () => onConnect(devices[index]),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DeviceListEmptyState extends StatelessWidget {
  const _DeviceListEmptyState({required this.online, required this.connecting});

  final bool online;
  final bool connecting;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 38),
        decoration: BoxDecoration(
          color: AppPalette.surfaceSubtle,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppPalette.border),
        ),
        child: Column(
          children: [
            Icon(
              connecting
                  ? Icons.sync_rounded
                  : online
                  ? Icons.devices_other_outlined
                  : Icons.cloud_off_outlined,
              color: AppPalette.textMuted,
              size: 32,
            ),
            const SizedBox(height: 12),
            Text(
              connecting
                  ? '正在同步在线设备…'
                  : online
                  ? '暂无其他在线设备'
                  : '本机上线后可查看其他在线设备',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppPalette.textSecondary,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceListRow extends StatelessWidget {
  const _DeviceListRow({
    required this.device,
    required this.showDivider,
    required this.selected,
    required this.onConnect,
  });

  final Map<String, dynamic> device;
  final bool showDivider;
  final bool selected;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final id = device['device_id']?.toString() ?? '';
    final trusted = device['trusted'] == true;
    return Column(
      children: [
        Material(
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
              : Colors.transparent,
          child: InkWell(
            onTap: onConnect,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppPalette.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppPalette.border),
                    ),
                    child: const Icon(
                      Icons.computer_rounded,
                      color: AppPalette.textSecondary,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          device['display_name']?.toString() ?? '未知设备',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppPalette.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _formatDeviceId(id),
                          style: const TextStyle(
                            color: AppPalette.textMuted,
                            fontSize: 11,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trusted)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primaryContainer,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.verified_user_rounded,
                                size: 13,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '受信任',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: AppPalette.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          '在线',
                          style: TextStyle(
                            color: AppPalette.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(width: 16),
                  FilledButton.tonalIcon(
                    onPressed: onConnect,
                    icon: Icon(
                      trusted
                          ? Icons.bolt_rounded
                          : Icons.arrow_forward_rounded,
                      size: 17,
                    ),
                    label: Text(trusted ? '一键连接' : '连接'),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider) const Divider(indent: 74, endIndent: 20),
      ],
    );
  }
}

String _formatDeviceId(String value) {
  final normalized = value.replaceAll(RegExp(r'\s+'), '');
  if (normalized.length != 9) return value;
  return '${normalized.substring(0, 3)} ${normalized.substring(3, 6)} '
      '${normalized.substring(6)}';
}
