import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/providers/session_provider.dart';
import '../core/services/arr_api.dart';
import '../core/services/jellyfin_realtime.dart';
import '../core/services/tv_companion_server.dart';
import '../features/auth/profile_picker_screen.dart';
import '../features/discover/discover_screen.dart';
import '../features/discover/requests_screen.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/library_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import 'device_layout.dart';
import 'theme.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;
  bool _sidebarExpanded = false;

  @override
  Widget build(BuildContext context) {
    ref.listen<TvRemoteCommand?>(tvRemoteCommandProvider, (_, cmd) {
      if (cmd?.tabIndex != null && mounted) {
        setState(() => _index = cmd!.tabIndex!);
      }
    });
    final realtime = ref.watch(jellyfinRealtimeProvider);
    final config = ref.watch(sessionProvider).asData?.value;
    final queueCount = ref.watch(arrQueueProvider).asData?.value.length ?? 0;
    final ff = DeviceLayout.formFactor(
      context,
      forceTvMode: config?.forceTvMode,
    );
    final isTv = ff == DeviceFormFactor.tv;
    final isIpadLandscape = ff == DeviceFormFactor.tabletLandscape;
    final showDownloads = !isTv && (Platform.isIOS || !Platform.isAndroid);

    final pages = <Widget>[
      HomeScreen(
        onOpenDiscover: () => setState(() => _index = 1),
        onOpenSearch: () => setState(() => _index = 3),
        onOpenProfileSwitcher: () => _openProfilePicker(context),
      ),
      DiscoverScreen(
        onOpenSettings: () => setState(
          () => _index = isTv ? 5 : (showDownloads ? 5 : 4),
        ),
      ),
      const LibraryScreen(),
      const SearchScreen(),
      if (isTv) const RequestsScreen(),
      if (!isTv && showDownloads) const DownloadsScreen(),
      const SettingsScreen(),
    ];

    final safeIndex = _index.clamp(0, pages.length - 1);

    // 1. Firestick / TV Netflix-style Expandable Left Sidebar
    if (isTv) {
      final navDestinations = <({
        IconData icon,
        IconData selectedIcon,
        String label,
        int badge,
      })>[
        (
          icon: Icons.home_outlined,
          selectedIcon: Icons.home_rounded,
          label: 'Home',
          badge: 0,
        ),
        (
          icon: Icons.local_fire_department_outlined,
          selectedIcon: Icons.local_fire_department_rounded,
          label: 'New & Hot',
          badge: 0,
        ),
        (
          icon: Icons.video_library_outlined,
          selectedIcon: Icons.video_library_rounded,
          label: 'Library',
          badge: 0,
        ),
        (
          icon: Icons.search_rounded,
          selectedIcon: Icons.search_rounded,
          label: 'Search',
          badge: 0,
        ),
        (
          icon: Icons.inbox_outlined,
          selectedIcon: Icons.inbox_rounded,
          label: 'Requests',
          badge: queueCount,
        ),
        (
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings_rounded,
          label: 'Settings',
          badge: 0,
        ),
      ];

      return Scaffold(
        backgroundColor: NatColors.background,
        body: Row(
          children: [
            Focus(
              skipTraversal: true,
              onFocusChange: (focused) {
                if (_sidebarExpanded != focused) {
                  setState(() => _sidebarExpanded = focused);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: _sidebarExpanded ? 216 : 74,
                color: NatColors.canvasBlack,
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: _TvSidebarItem(
                          expanded: _sidebarExpanded,
                          selected: false,
                          icon: Icons.person_rounded,
                          label: config?.jellyfinUsername ?? 'Profile',
                          customLeading: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: NatColors.netflixRed,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              (config?.jellyfinUsername ?? 'N')
                                  .substring(0, 1)
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          onTap: () => _openProfilePicker(context),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          itemCount: navDestinations.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 4),
                          itemBuilder: (context, i) {
                            final d = navDestinations[i];
                            final selected = safeIndex == i;
                            return _TvSidebarItem(
                              expanded: _sidebarExpanded,
                              selected: selected,
                              icon: selected ? d.selectedIcon : d.icon,
                              label: d.label,
                              badgeCount: d.badge,
                              onTap: () => setState(() => _index = i),
                            );
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                        child: _TvSidebarItem(
                          expanded: _sidebarExpanded,
                          selected: false,
                          icon: Icons.refresh_rounded,
                          label: 'Refresh',
                          onTap: realtime.refreshAll,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const VerticalDivider(width: 1, color: NatColors.border),
            Expanded(
              child: ColoredBox(
                color: NatColors.background,
                child: KeyedSubtree(
                  key: ValueKey<int>(safeIndex),
                  child: pages[safeIndex],
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 2. iPad Landscape: Netflix-style sleek top navigation bar with direct Requests & Refresh
    if (isIpadLandscape) {
      final navItems = [
        (0, 'Home'),
        (1, 'New & Hot'),
        (2, 'Library'),
        (3, 'Search'),
        if (showDownloads) (4, 'Downloads'),
        (showDownloads ? 5 : 4, 'Settings'),
      ];
      return Scaffold(
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                decoration: const BoxDecoration(
                  color: Color(0xFF0C0C0F),
                  border: Border(
                    bottom: BorderSide(color: NatColors.border, width: 0.7),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: NatColors.netflixRed,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'N',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'NAT Player',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: navItems.map((entry) {
                            final selected = safeIndex == entry.$1;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: selected
                                      ? Colors.white
                                      : NatColors.textSecondary,
                                  backgroundColor: selected
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.transparent,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                ),
                                onPressed: () =>
                                    setState(() => _index = entry.$1),
                                child: Text(
                                  entry.$2,
                                  style: TextStyle(
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    if (config?.isSeerrConfigured ?? false)
                      TextButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const RequestsScreen(),
                          ),
                        ),
                        icon: Badge(
                          isLabelVisible: queueCount > 0,
                          label: Text('$queueCount'),
                          child: const Icon(Icons.inbox_rounded, size: 18),
                        ),
                        label: const Text('Requests'),
                      ),
                    IconButton(
                      tooltip: 'Refresh Library',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      onPressed: () {
                        realtime.refreshAll();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Refreshing library...'),
                            duration: Duration(seconds: 1),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => _openProfilePicker(context),
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 15,
                            backgroundColor: NatColors.netflixRed,
                            child: Text(
                              (config?.jellyfinUsername ?? 'U')
                                  .substring(0, 1)
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.arrow_drop_down_rounded,
                            color: NatColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(index: safeIndex, children: pages),
            ),
          ],
        ),
      );
    }

    // 3. iPhone & iPad Portrait: Clean Netflix-style bottom bar
    return Scaffold(
      body: IndexedStack(index: safeIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: queueCount > 0,
              label: Text('$queueCount'),
              child: const Icon(Icons.local_fire_department_outlined),
            ),
            selectedIcon: const Icon(Icons.local_fire_department_rounded),
            label: 'New & Hot',
          ),
          const NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library_rounded),
            label: 'Library',
          ),
          const NavigationDestination(
            icon: Icon(Icons.search_rounded),
            selectedIcon: Icon(Icons.search_rounded),
            label: 'Search',
          ),
          if (showDownloads)
            const NavigationDestination(
              icon: Icon(Icons.download_for_offline_outlined),
              selectedIcon: Icon(Icons.download_for_offline_rounded),
              label: 'Downloads',
            ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  void _openProfilePicker(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ProfilePickerScreen(),
      ),
    );
  }
}

class _TvSidebarItem extends StatefulWidget {
  const _TvSidebarItem({
    required this.expanded,
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
    this.customLeading,
  });

  final bool expanded;
  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;
  final Widget? customLeading;

  @override
  State<_TvSidebarItem> createState() => _TvSidebarItemState();
}

class _TvSidebarItemState extends State<_TvSidebarItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final iconWidget = widget.customLeading ??
        Badge(
          isLabelVisible: widget.badgeCount > 0,
          label: Text('${widget.badgeCount}'),
          child: Icon(
            widget.icon,
            size: 22,
            color: widget.selected || _focused
                ? Colors.white
                : NatColors.textSecondary,
          ),
        );

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _focused ? 1.03 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: _focused
                  ? Colors.white.withValues(alpha: 0.16)
                  : (widget.selected
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _focused ? Colors.white : Colors.transparent,
                width: _focused ? 2 : 0,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 3.5,
                  height: widget.selected ? 22 : 0,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: NatColors.netflixRed,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                iconWidget,
                if (widget.expanded) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: widget.selected || _focused
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: widget.selected || _focused
                            ? Colors.white
                            : NatColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
