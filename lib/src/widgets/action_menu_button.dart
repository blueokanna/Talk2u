import 'package:flutter/material.dart';

class ActionMenuButton extends StatelessWidget {
  const ActionMenuButton({
    super.key,
    required this.menuChildren,
    this.icon = Icons.more_vert_rounded,
    this.tooltip,
    this.enabled = true,
  });

  final List<Widget> menuChildren;
  final IconData icon;
  final String? tooltip;
  final bool enabled;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: menuChildren,
    builder: (context, controller, _) => IconButton(
      tooltip: tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
      onPressed: enabled
          ? (controller.isOpen ? controller.close : () => controller.open())
          : null,
      icon: Icon(icon),
    ),
  );
}
