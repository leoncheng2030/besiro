import 'dart:io';

import 'package:flutter/material.dart';

import '../platform/windows_window.dart';
import '../signaling/user_session.dart';
import '../ui/app_theme.dart';
import 'app_settings.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with AutomaticKeepAliveClientMixin {
  RemoteSettings get _settings => AppSettingsController.instance.value;

  @override
  bool get wantKeepAlive => true;

  Future<void> _save(RemoteSettings settings) async {
    await AppSettingsController.instance.update(settings);
    if (mounted) setState(() {});
  }

  Future<void> _reset() async {
    if (Platform.isWindows) {
      if (_settings.launchAtStartup) {
        await WindowsWindow.setStartupEnabled(false);
      }
    }
    await AppSettingsController.instance.reset();
    if (mounted) setState(() {});
  }

  Future<void> _toggleStartup(bool value) async {
    final saved = await WindowsWindow.setStartupEnabled(value);
    if (!saved) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法修改开机启动设置，请检查系统权限。')));
      return;
    }
    await _save(_settings.copyWith(launchAtStartup: value));
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出账号'),
        content: const Text('退出后会断开当前账号的设备连接，并返回登录页。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await UserSessionController.instance.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final settings = _settings;
    final compact = MediaQuery.sizeOf(context).width < 700;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? 18 : 40,
        24,
        compact ? 18 : 40,
        44,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '偏好设置',
                          style: TextStyle(
                            color: AppPalette.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          '设置',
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
                          '管理账号、连接体验与画面质量。',
                          style: TextStyle(
                            color: AppPalette.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _reset,
                    icon: const Icon(Icons.restore_rounded, size: 17),
                    label: Text(compact ? '重置' : '恢复默认'),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              _TwoPane(
                children: [
                  _SettingsSection(
                    icon: Icons.account_circle_outlined,
                    title: '账号',
                    subtitle: '设备归属与在线状态会关联到当前账号',
                    child: ListenableBuilder(
                      listenable: UserSessionController.instance,
                      builder: (context, _) {
                        final user =
                            UserSessionController.instance.session?.user;
                        final name = user?.displayName.isNotEmpty == true
                            ? user!.displayName
                            : user?.username ?? '未登录';
                        final initial = name.isEmpty
                            ? 'R'
                            : name.substring(0, 1).toUpperCase();
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppPalette.surfaceSubtle,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppPalette.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      user == null
                                          ? '尚未登录'
                                          : '@${user.username}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppPalette.textMuted,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '退出登录',
                                onPressed: _logout,
                                style: IconButton.styleFrom(
                                  foregroundColor: AppPalette.textSecondary,
                                ),
                                icon: const Icon(
                                  Icons.logout_rounded,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  _SettingsSection(
                    icon: Icons.palette_outlined,
                    title: '主题颜色',
                    subtitle: '选择界面强调色，修改后立即生效',
                    child: _AccentPicker(
                      selected: settings.accent,
                      onSelected: (accent) =>
                          _save(settings.copyWith(accent: accent)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _SettingsSection(
                icon: Icons.shield_outlined,
                title: '连接与安全',
                subtitle: '控制其他设备连接本机时是否需要确认',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SettingsSwitch(
                      key: const Key('auto-accept-same-account'),
                      title: '允许同账号设备自动批准',
                      subtitle: '开启后，同账号设备发起连接时无需在本机点击允许',
                      value: settings.autoAcceptSameAccount,
                      onChanged: (value) => _save(
                        settings.copyWith(autoAcceptSameAccount: value),
                      ),
                    ),
                    const Divider(),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          settings.autoAcceptSameAccount
                              ? Icons.info_outline_rounded
                              : Icons.verified_user_outlined,
                          size: 17,
                          color: settings.autoAcceptSameAccount
                              ? AppPalette.warning
                              : AppPalette.textMuted,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            '自动批准只免点击，仍会校验链接密钥。要创建免密钥一键连接，'
                            '请先关闭自动批准，在下次连接时勾选“信任此设备”。',
                            style: TextStyle(
                              color: AppPalette.textSecondary,
                              fontSize: 11.5,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '受信任设备',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${settings.trustedControllers.length} 台',
                          style: const TextStyle(
                            color: AppPalette.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (settings.trustedControllers.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 15,
                        ),
                        decoration: BoxDecoration(
                          color: AppPalette.surfaceSubtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppPalette.border),
                        ),
                        child: const Text(
                          '首次连接时勾选“信任此设备”，以后即可从设备列表一键连接。',
                          style: TextStyle(
                            color: AppPalette.textSecondary,
                            fontSize: 11.5,
                            height: 1.5,
                          ),
                        ),
                      )
                    else
                      for (final controller in settings.trustedControllers)
                        Container(
                          key: ValueKey(
                            'trusted-controller-${controller.deviceId}',
                          ),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                          decoration: BoxDecoration(
                            color: AppPalette.surfaceSubtle,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppPalette.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.verified_user_rounded,
                                size: 19,
                                color: AppPalette.success,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      controller.displayName.isEmpty
                                          ? '受信任设备'
                                          : controller.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _formatControllerDeviceId(
                                        controller.deviceId,
                                      ),
                                      style: const TextStyle(
                                        color: AppPalette.textMuted,
                                        fontSize: 10.5,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '移除信任',
                                onPressed: () => _save(
                                  settings.withoutTrustedController(
                                    controller.deviceId,
                                  ),
                                ),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (Platform.isWindows) ...[
                _SettingsSection(
                  icon: Icons.power_settings_new_rounded,
                  title: '启动与托盘',
                  subtitle: '开机自启，以及最小化或关闭时驻留系统托盘',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SettingsSwitch(
                        key: const Key('launch-at-startup'),
                        title: '开机自动启动',
                        subtitle: '登录 Windows 后静默启动并最小化到系统托盘',
                        value: settings.launchAtStartup,
                        onChanged: _toggleStartup,
                      ),
                      const SizedBox(height: 10),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 2),
                        child: Text(
                          '点击最小化或关闭按钮后，应用会继续在系统托盘运行；'
                          '右键托盘图标选择“退出 Besiro”可完全退出。',
                          style: TextStyle(
                            color: AppPalette.textSecondary,
                            fontSize: 11.5,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              _SettingsSection(
                icon: Icons.videocam_outlined,
                title: '视频画质',
                subtitle: 'H.264 硬件编码与动态码率控制',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<VideoQuality>(
                      segments: VideoQuality.values
                          .map(
                            (quality) => ButtonSegment(
                              value: quality,
                              label: Text(quality.label),
                            ),
                          )
                          .toList(),
                      selected: {settings.quality},
                      onSelectionChanged: (value) =>
                          _save(settings.copyWith(quality: value.first)),
                      showSelectedIcon: false,
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final bitrate = _OptionField<int>(
                          label: '最大码率',
                          value: settings.maxBitrateKbps,
                          options: const [
                            (1000, '1 Mbps'),
                            (3000, '3 Mbps'),
                            (5000, '5 Mbps'),
                            (8000, '8 Mbps'),
                            (12000, '12 Mbps'),
                          ],
                          onChanged: (value) =>
                              _save(settings.copyWith(maxBitrateKbps: value)),
                        );
                        final fps = _OptionField<int>(
                          label: '最大帧率',
                          value: settings.maxFps,
                          options: const [
                            (15, '15 FPS'),
                            (24, '24 FPS'),
                            (30, '30 FPS'),
                            (60, '60 FPS'),
                          ],
                          onChanged: (value) =>
                              _save(settings.copyWith(maxFps: value)),
                        );
                        if (constraints.maxWidth < 520) {
                          return Column(
                            children: [
                              bitrate,
                              const SizedBox(height: 12),
                              fps,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: bitrate),
                            const SizedBox(width: 12),
                            Expanded(child: fps),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    _TwoPane(
                      breakpoint: 560,
                      children: [
                        _SettingsSwitch(
                          title: '自适应画面',
                          subtitle: '弱网时优先保持操作响应',
                          value: settings.adaptiveMedia,
                          onChanged: (value) =>
                              _save(settings.copyWith(adaptiveMedia: value)),
                        ),
                        _SettingsSwitch(
                          title: '显示实时遥测',
                          subtitle: '显示编码、FPS、RTT 和码率',
                          value: settings.showSessionStats,
                          onChanged: (value) =>
                              _save(settings.copyWith(showSessionStats: value)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TwoPane extends StatelessWidget {
  const _TwoPane({required this.children, this.breakpoint = 760});

  final List<Widget> children;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    assert(children.length == 2);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              children.first,
              const SizedBox(height: 14),
              children.last,
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: children.first),
              const SizedBox(width: 14),
              Expanded(child: children.last),
            ],
          ),
        );
      },
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppPalette.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x42000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppPalette.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppPalette.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

class _OptionField<T> extends StatelessWidget {
  const _OptionField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.$1, child: Text(option.$2)),
      ],
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    );
  }
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppPalette.border),
      ),
      child: Material(
        color: Colors.transparent,
        child: SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 3,
          ),
          dense: true,
          title: Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              subtitle,
              style: const TextStyle(
                color: AppPalette.textMuted,
                fontSize: 11.5,
              ),
            ),
          ),
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _AccentPicker extends StatelessWidget {
  const _AccentPicker({required this.selected, required this.onSelected});

  final AppAccent selected;
  final ValueChanged<AppAccent> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: AppAccent.values
          .map(
            (accent) => _AccentChoice(
              accent: accent,
              selected: accent == selected,
              onTap: () => onSelected(accent),
            ),
          )
          .toList(),
    );
  }
}

class _AccentChoice extends StatelessWidget {
  const _AccentChoice({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AppAccent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${accent.label}主题',
      child: Material(
        key: ValueKey('accent-${accent.name}'),
        color: selected ? accent.containerColor : AppPalette.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? accent.brightColor : AppPalette.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: accent.color,
                    shape: BoxShape.circle,
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 12,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 8),
                Text(
                  accent.label,
                  style: TextStyle(
                    color: selected
                        ? AppPalette.textPrimary
                        : AppPalette.textSecondary,
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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

String _formatControllerDeviceId(String value) {
  final normalized = value.replaceAll(RegExp(r'\s+'), '');
  if (normalized.length != 9) return value;
  return '${normalized.substring(0, 3)} ${normalized.substring(3, 6)} '
      '${normalized.substring(6)}';
}
