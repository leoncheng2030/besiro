import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_theme.dart';
import 'besiro_mark.dart';

class AppWindowHeader extends StatefulWidget {
  const AppWindowHeader({super.key});

  static const double height = 46;

  @override
  State<AppWindowHeader> createState() => _AppWindowHeaderState();
}

class _AppWindowHeaderState extends State<AppWindowHeader>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('besiro/window');

  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshMaximized());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    unawaited(_refreshMaximized());
  }

  Future<void> _refreshMaximized() async {
    if (!Platform.isWindows) return;
    try {
      final value = await _channel.invokeMethod<bool>('isMaximized');
      if (mounted && value != null && value != _maximized) {
        setState(() => _maximized = value);
      }
    } on MissingPluginException {
      // Widget tests do not load the Windows runner channel.
    } on PlatformException {
      // Keep the last known state if the native window is unavailable.
    }
  }

  Future<void> _dragWindow() async {
    try {
      await _channel.invokeMethod<void>('drag');
    } on MissingPluginException {
      // Ignore in non-runner contexts.
    } on PlatformException {
      // Ignore transient window-state failures.
    }
  }

  Future<void> _minimize() async {
    try {
      await _channel.invokeMethod<void>('minimize');
    } on MissingPluginException {
      // Ignore in non-runner contexts.
    } on PlatformException {
      // Ignore transient window-state failures.
    }
  }

  Future<void> _toggleMaximize() async {
    try {
      final value = await _channel.invokeMethod<bool>('toggleMaximize');
      if (mounted && value != null) {
        setState(() => _maximized = value);
      }
    } on MissingPluginException {
      // Ignore in non-runner contexts.
    } on PlatformException {
      // Ignore transient window-state failures.
    }
  }

  Future<void> _close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // Ignore in non-runner contexts.
    } on PlatformException {
      // Ignore transient window-state failures.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows) {
      return const SizedBox.shrink();
    }

    return Container(
      height: AppWindowHeader.height,
      decoration: const BoxDecoration(
        color: AppPalette.sidebar,
        border: Border(bottom: BorderSide(color: AppPalette.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: MouseRegion(
              cursor: SystemMouseCursors.basic,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => unawaited(_dragWindow()),
                onDoubleTap: () => unawaited(_toggleMaximize()),
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    const BesiroMark(size: 28),
                    const SizedBox(width: 9),
                    const Text(
                      'Besiro',
                      style: TextStyle(
                        color: AppPalette.textOnDark,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _WindowControlButton(
            tooltip: '最小化到托盘',
            icon: Icons.remove_rounded,
            onPressed: _minimize,
          ),
          _WindowControlButton(
            tooltip: _maximized ? '还原' : '最大化',
            icon: _maximized
                ? Icons.filter_none_rounded
                : Icons.crop_square_rounded,
            onPressed: _toggleMaximize,
          ),
          _WindowControlButton(
            tooltip: '关闭到托盘',
            icon: Icons.close_rounded,
            closeButton: true,
            onPressed: _close,
          ),
        ],
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.closeButton = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool closeButton;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final background = _hovered
        ? widget.closeButton
              ? const Color(0xFFC42B1C)
              : AppPalette.surfaceRaised
        : Colors.transparent;
    final foreground = _hovered && widget.closeButton
        ? Colors.white
        : AppPalette.textOnDarkMuted;

    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: background,
          child: InkWell(
            onTap: widget.onPressed,
            hoverColor: Colors.transparent,
            splashColor: Colors.white10,
            child: SizedBox(
              width: 46,
              height: AppWindowHeader.height,
              child: Icon(widget.icon, size: 18, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}
