import 'package:flutter/material.dart';

class ResponsiveBreakpoints {
  static const double desktop = 800;
  static const double extendedRail = 1100;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= desktop;
}

class NavDestinationItem {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final VoidCallback onTap;
  final bool enabled;
  final bool isLibrarianSection;

  const NavDestinationItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.onTap,
    this.enabled = true,
    this.isLibrarianSection = false,
  });
}

/// Renders a persistent left NavigationRail on PC/Web (>= 800px)
/// and a standard AppBar + Drawer on Mobile (< 800px).
class ResponsiveShell extends StatefulWidget {
  final String title;
  final int selectedIndex;
  final List<NavDestinationItem> destinations;
  final String? userEmail;
  final bool isLoggedIn;
  final VoidCallback onAuthAction;
  final List<Widget>? appBarActions;
  final Widget body;

  /// If set, the system back button calls this instead of leaving the app.
  final VoidCallback? onBack;

  const ResponsiveShell({
    super.key,
    required this.title,
    required this.selectedIndex,
    required this.destinations,
    required this.userEmail,
    required this.isLoggedIn,
    required this.onAuthAction,
    required this.body,
    this.appBarActions,
    this.onBack,
  });

  @override
  State<ResponsiveShell> createState() => _ResponsiveShellState();
}

class _ResponsiveShellState extends State<ResponsiveShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey _bodyKey = GlobalKey();
  bool _sidebarCollapsed = false;

  int get _selected =>
      widget.selectedIndex.clamp(0, widget.destinations.length - 1);

  @override
  Widget build(BuildContext context) {
    final body = KeyedSubtree(key: _bodyKey, child: widget.body);

    return PopScope<Object?>(
      canPop: widget.onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final scaffold = _scaffoldKey.currentState;
        if (scaffold != null && scaffold.isDrawerOpen) {
          scaffold.closeDrawer();
        } else {
          widget.onBack?.call();
        }
      },
      child: ResponsiveBreakpoints.isDesktop(context)
          ? _buildDesktop(context, body)
          : _buildMobile(context, body),
    );
  }

  Widget _buildDesktop(BuildContext context, Widget body) {
    final canExtend =
        MediaQuery.sizeOf(context).width >= ResponsiveBreakpoints.extendedRail;
    final extended = canExtend && !_sidebarCollapsed;

    return Scaffold(
      key: _scaffoldKey,
      body: Row(
        children: [
          SizedBox(
            width: extended ? 256 : 128,
            child: _buildSidebar(context, extended, canToggle: canExtend),
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(
            child: Scaffold(
              appBar: AppBar(
                automaticallyImplyLeading: false,
                title: Text(widget.title),
                actions: [
                  ...?widget.appBarActions,
                  if (!widget.isLoggedIn)
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: FilledButton.icon(
                        onPressed: widget.onAuthAction,
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Login'),
                      ),
                    ),
                ],
              ),
              body: body,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context,
    bool extended, {
    required bool canToggle,
  }) {
    final theme = Theme.of(context);
    final logo = Icon(
      Icons.auto_stories,
      color: theme.colorScheme.primary,
      size: 28,
    );

    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                primary: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: NavigationRail(
                      minWidth: 128,
                      minExtendedWidth: 256,
                      extended: extended,
                      labelType: extended
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      selectedIndex: _selected,
                      onDestinationSelected: (idx) {
                        final item = widget.destinations[idx];
                        if (item.enabled) item.onTap();
                      },
                      leading: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: extended
                            ? SizedBox(
                                width: 224,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        logo,
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Bookly',
                                            style: theme.textTheme.titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                ),
                                          ),
                                        ),
                                        if (canToggle)
                                          IconButton(
                                            icon: const Icon(Icons.menu_open),
                                            tooltip: 'Collapse sidebar',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () => setState(
                                              () => _sidebarCollapsed = true,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      widget.userEmail ?? 'Guest Reader',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (canToggle) ...[
                                    IconButton(
                                      icon: const Icon(Icons.menu),
                                      tooltip: 'Expand sidebar',
                                      onPressed: () => setState(
                                        () => _sidebarCollapsed = false,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                  ],
                                  logo,
                                ],
                              ),
                      ),
                      destinations: [
                        for (final d in widget.destinations)
                          NavigationRailDestination(
                            icon: Icon(
                              d.icon,
                              color: d.enabled ? null : theme.disabledColor,
                            ),
                            selectedIcon: Icon(d.selectedIcon),
                            label: Text(d.label),
                            disabled: !d.enabled,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: IconButton.filledTonal(
                onPressed: widget.onAuthAction,
                tooltip: widget.isLoggedIn ? 'Sign out' : 'Login',
                icon: Icon(widget.isLoggedIn ? Icons.logout : Icons.login),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobile(BuildContext context, Widget body) {
    final theme = Theme.of(context);
    final destinations = widget.destinations;

    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        title: Text(widget.title),
        centerTitle: true,
        actions: [
          ...?widget.appBarActions,
          if (!widget.isLoggedIn)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ElevatedButton(
                onPressed: widget.onAuthAction,
                child: const Text('Login'),
              ),
            ),
        ],
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Text(
                    'Bookly',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(widget.userEmail ?? 'Not logged in'),
                ],
              ),
            ),
            for (var i = 0; i < destinations.length; i++) ...[
              if (destinations[i].isLibrarianSection &&
                  (i == 0 || !destinations[i - 1].isLibrarianSection))
                const Divider(),
              ListTile(
                leading: Icon(
                  i == _selected
                      ? destinations[i].selectedIcon
                      : destinations[i].icon,
                ),
                title: Text(destinations[i].label),
                selected: i == _selected,
                enabled: destinations[i].enabled,
                onTap: destinations[i].enabled
                    ? () {
                        Navigator.pop(context);
                        destinations[i].onTap();
                      }
                    : null,
              ),
            ],
            const Divider(),
            ListTile(
              leading: Icon(widget.isLoggedIn ? Icons.logout : Icons.login),
              title: Text(widget.isLoggedIn ? 'Sign out' : 'Login'),
              onTap: () {
                Navigator.pop(context);
                widget.onAuthAction();
              },
            ),
          ],
        ),
      ),
      body: body,
    );
  }
}

/// Centers and constrains form pages on desktop screens so inputs do not
/// stretch edge-to-edge.
class ResponsiveFormContainer extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveFormContainer({
    super.key,
    required this.child,
    this.maxWidth = 520,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}