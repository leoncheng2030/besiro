import 'package:flutter/material.dart';

import '../core/protocol.dart';

class HostScreenSelector extends StatelessWidget {
  const HostScreenSelector({
    super.key,
    required this.state,
    required this.onSelected,
  });

  final HostScreenState state;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    if (state.screens.length <= 1) return const SizedBox.shrink();
    return PopupMenuButton<int>(
      tooltip: '切换显示器',
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.monitor_outlined, size: 20),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final screen in state.screens)
          CheckedPopupMenuItem<int>(
            value: screen.index,
            checked: screen.index == state.selectedIndex,
            child: Text('${screen.displayLabel} · ${screen.sizeLabel}'),
          ),
      ],
    );
  }
}
