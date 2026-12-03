import 'package:flutter/material.dart';

import 'admin_tokens.dart';

/// En-tête et marges communs à tous les modules.
class PageFrame extends StatelessWidget {
  const PageFrame({
    required this.title,
    required this.subtitle,
    required this.child,
    this.actions = const [],
    super.key,
  });
  final String title;
  final String subtitle;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 720;
    final gutter = width < 700
        ? AdminSpace.l
        : width < 1200
        ? AdminSpace.xl
        : AdminSpace.xxl;
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
        const SizedBox(height: AdminSpace.xs),
        Text(subtitle, style: const TextStyle(color: AdminColors.muted)),
      ],
    );
    final actionBar = Wrap(
      alignment: compact ? WrapAlignment.start : WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AdminSpace.s,
      runSpacing: AdminSpace.s,
      children: actions,
    );
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: gutter,
        vertical: AdminSpace.xl,
      ),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (compact) ...[
                titleBlock,
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: AdminSpace.l),
                  actionBar,
                ],
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleBlock),
                    if (actions.isNotEmpty)
                      Flexible(
                        child: Align(
                          alignment: Alignment.topRight,
                          child: actionBar,
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: AdminSpace.xl),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
