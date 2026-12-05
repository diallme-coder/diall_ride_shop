import 'package:flutter/material.dart';

class ShellDestination {
  const ShellDestination({required this.icon, required this.selectedIcon, required this.label, required this.builder});
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final WidgetBuilder builder;
}

/// Responsive navigation: bottom bar on phones, rail on tablets, extended rail on desktops.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.title, required this.destinations, this.actions = const [], this.leading});
  final String title;
  final List<ShellDestination> destinations;
  final List<Widget> actions;
  final Widget? leading;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= widget.destinations.length) _index = 0;
  }

  @override
  Widget build(BuildContext context) {
    final destination = widget.destinations[_index];
    final appBar = AppBar(
      title: Text(widget.destinations.length > 1 ? destination.label : widget.title),
      actions: widget.actions,
    );
    final body = KeyedSubtree(key: ValueKey(_index), child: destination.builder(context));

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 840;
      if (!wide || widget.destinations.length < 2) {
        return Scaffold(
          appBar: appBar,
          body: SafeArea(child: body),
          bottomNavigationBar: widget.destinations.length < 2
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  destinations: [
                    for (final d in widget.destinations)
                      NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
                  ],
                ),
        );
      }
      final extended = constraints.maxWidth >= 1200;
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            extended: extended,
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: widget.leading ?? _Brand(title: widget.title, extended: extended),
            ),
            labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            destinations: [
              for (final d in widget.destinations)
                NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: Scaffold(appBar: appBar, body: body)),
        ]),
      );
    });
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.title, required this.extended});
  final String title;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final logo = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(12)),
      child: Icon(Icons.bolt_rounded, color: scheme.onPrimary),
    );
    if (!extended) return logo;
    return SizedBox(
      width: 220,
      child: Row(children: [
        const SizedBox(width: 8),
        logo,
        const SizedBox(width: 12),
        Flexible(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}
