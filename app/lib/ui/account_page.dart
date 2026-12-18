import 'dart:async';

import 'package:flutter/material.dart';

import '../settings/app_settings.dart';
import '../signaling/user_session.dart';
import 'app_theme.dart';
import 'besiro_mark.dart';

enum _AccountMode { login, register }

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _displayName = TextEditingController();
  final _serverUrl = TextEditingController();
  _AccountMode _mode = _AccountMode.login;
  String? _validationError;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _serverUrl.text = AppSettingsController.instance.value.signalServerUrl;
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _displayName.dispose();
    _serverUrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.length < 3) {
      setState(() => _validationError = '用户名至少需要 3 个字符。');
      return;
    }
    if (password.length < 8) {
      setState(() => _validationError = '密码至少需要 8 个字符。');
      return;
    }
    final serverUrl = _serverUrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    final parsedServer = Uri.tryParse(serverUrl);
    if (parsedServer == null ||
        !(parsedServer.scheme == 'http' || parsedServer.scheme == 'https') ||
        parsedServer.host.isEmpty) {
      setState(
        () => _validationError = '请输入完整的信令服务器地址，例如 http://127.0.0.1:8000 或 https://remote.example.com。',
      );
      return;
    }
    setState(() => _validationError = null);
    final controller = UserSessionController.instance;
    final settings = AppSettingsController.instance.value.copyWith(
      signalServerUrl: serverUrl,
    );
    await AppSettingsController.instance.update(settings);
    if (_mode == _AccountMode.login) {
      await controller.login(settings, username, password);
    } else {
      await controller.register(
        settings,
        username,
        password,
        _displayName.text,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = UserSessionController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller,
        AppSettingsController.instance,
      ]),
      builder: (context, _) {
        final error = _validationError ?? controller.error;
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                wide ? 48 : 20,
                wide ? 44 : 24,
                wide ? 48 : 20,
                40,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Expanded(flex: 9, child: _WelcomePanel()),
                            const SizedBox(width: 42),
                            Expanded(
                              flex: 9,
                              child: _AuthCard(
                                mode: _mode,
                                username: _username,
                                password: _password,
                                displayName: _displayName,
                                serverUrl: _serverUrl,
                                obscurePassword: _obscurePassword,
                                error: error,
                                busy: controller.busy,
                                onModeChanged: _changeMode,
                                onTogglePassword: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                                onSubmit: _submit,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _MobileBrand(),
                            const SizedBox(height: 34),
                            _AuthCard(
                              mode: _mode,
                              username: _username,
                              password: _password,
                              displayName: _displayName,
                              serverUrl: _serverUrl,
                              obscurePassword: _obscurePassword,
                              error: error,
                              busy: controller.busy,
                              onModeChanged: _changeMode,
                              onTogglePassword: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              onSubmit: _submit,
                            ),
                          ],
                        ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _changeMode(_AccountMode mode) {
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      _validationError = null;
    });
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final panelStart = Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.2),
      AppPalette.ink,
    );
    final panelEnd = Color.alphaBlend(
      scheme.secondary.withValues(alpha: 0.1),
      AppPalette.inkRaised,
    );
    return Container(
      height: 570,
      padding: const EdgeInsets.all(40),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [panelStart, panelEnd],
        ),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.22)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x42000000),
            blurRadius: 34,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BesiroMark(size: 54),
          const SizedBox(height: 38),
          const Text(
            '远程协助，\n像面对面一样自然。',
            style: TextStyle(
              color: AppPalette.textOnDark,
              fontSize: 38,
              height: 1.24,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            '使用设备 ID 与链接密钥建立专属连接。画面、操作与在线状态集中在一个清晰的工作台中。',
            style: TextStyle(
              color: AppPalette.textOnDarkMuted,
              fontSize: 15,
              height: 1.65,
            ),
          ),
          const Spacer(),
          const _FeatureLine(
            icon: Icons.lock_outline_rounded,
            title: '连接保护',
            detail: '账号隔离设备，连接全程加密',
          ),
          const SizedBox(height: 18),
          const _FeatureLine(
            icon: Icons.speed_rounded,
            title: '自适应画质',
            detail: '根据网络状况动态调整码率与帧率',
          ),
          const SizedBox(height: 18),
          const _FeatureLine(
            icon: Icons.devices_rounded,
            title: '多端协作',
            detail: 'Windows、Android 与 HarmonyOS',
          ),
        ],
      ),
    );
  }
}

class _FeatureLine extends StatelessWidget {
  const _FeatureLine({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 19, color: AppPalette.textOnDark),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppPalette.textOnDark,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: const TextStyle(
                  color: AppPalette.textOnDarkMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileBrand extends StatelessWidget {
  const _MobileBrand();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        BesiroMark(size: 46),
        SizedBox(width: 13),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Besiro',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            SizedBox(height: 2),
            Text(
              '安全远程协助',
              style: TextStyle(color: AppPalette.textMuted, fontSize: 11),
            ),
          ],
        ),
      ],
    );
  }
}

class _AuthCard extends StatelessWidget {
  const _AuthCard({
    required this.mode,
    required this.username,
    required this.password,
    required this.displayName,
    required this.serverUrl,
    required this.obscurePassword,
    required this.error,
    required this.busy,
    required this.onModeChanged,
    required this.onTogglePassword,
    required this.onSubmit,
  });

  final _AccountMode mode;
  final TextEditingController username;
  final TextEditingController password;
  final TextEditingController displayName;
  final TextEditingController serverUrl;
  final bool obscurePassword;
  final String? error;
  final bool busy;
  final ValueChanged<_AccountMode> onModeChanged;
  final VoidCallback onTogglePassword;
  final Future<void> Function() onSubmit;

  @override
  Widget build(BuildContext context) {
    final isLogin = mode == _AccountMode.login;
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 28, 26, 24),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppPalette.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D102A38),
            blurRadius: 30,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isLogin ? '欢迎回来' : '创建你的账号',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 7),
          Text(
            isLogin ? '登录后即可查看并连接属于你的设备。' : '注册后设备会自动绑定到当前账号。',
            style: const TextStyle(
              color: AppPalette.textSecondary,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 24),
          SegmentedButton<_AccountMode>(
            segments: const [
              ButtonSegment(
                value: _AccountMode.login,
                icon: Icon(Icons.login_rounded, size: 18),
                label: Text('登录'),
              ),
              ButtonSegment(
                value: _AccountMode.register,
                icon: Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text('注册'),
              ),
            ],
            selected: {mode},
            showSelectedIcon: false,
            onSelectionChanged: busy
                ? null
                : (value) => onModeChanged(value.first),
          ),
          const SizedBox(height: 22),
          TextField(
            key: const Key('signal-server-url'),
            controller: serverUrl,
            enabled: !busy,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: '信令服务器地址',
              hintText: RemoteSettings.defaultSignalServerUrl,
              helperText: '填写你自行部署的 Besiro 信令服务器',
              prefixIcon: Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: username,
            enabled: !busy,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: '用户名',
              hintText: '请输入用户名',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          if (!isLogin) ...[
            const SizedBox(height: 12),
            TextField(
              controller: displayName,
              enabled: !busy,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '显示名称',
                hintText: '可留空，默认使用用户名',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: password,
            enabled: !busy,
            obscureText: obscurePassword,
            enableSuggestions: false,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(onSubmit()),
            decoration: InputDecoration(
              labelText: '密码',
              hintText: '至少 8 个字符',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: obscurePassword ? '显示密码' : '隐藏密码',
                onPressed: onTogglePassword,
                icon: Icon(
                  obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                ),
              ),
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                color: AppPalette.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: AppPalette.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error!,
                      style: const TextStyle(
                        color: AppPalette.danger,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: busy ? null : () => unawaited(onSubmit()),
              child: busy
                  ? const SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(isLogin ? '登录并继续' : '注册并继续'),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Icon(
                Icons.cloud_done_outlined,
                size: 15,
                color: AppPalette.textMuted,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '信令服务：${AppSettingsController.instance.value.signalServerUrl}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppPalette.textMuted,
                    fontSize: 10.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
