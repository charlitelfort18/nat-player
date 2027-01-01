import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/providers/session_provider.dart';
import '../core/services/arr_api.dart';
import '../core/services/jellyfin_realtime.dart';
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

  @override
  Widget build(BuildContext context) {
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

    // 1. Firestick / TV 10-foot NavigationRail (with Requests as a clean tab — zero transition overlap)
    if (isTv) {
      return Scaffold(
        backgroundColor: NatColors.background,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: safeIndex,
              onDestinationSelected: (i) => setState(() => _index = i),
              extended: MediaQuery.sizeOf(context).width >= 1180,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: _NatBrandMark(
                  username: config?.jellyfinUsername ?? 'U',
                  onProfileTap: () => _openProfilePicker(context),
                ),
              ),
              trailing: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: IconButton(
                  tooltip: 'Refresh Library',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: realtime.refreshAll,
                ),
              ),
              destinations: [
                const NavigationRailDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: Text('Home'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.local_fire_department_outlined),
                  selectedIcon: Icon(Icons.local_fire_department_rounded),
                  label: Text('New & Hot'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.video_library_outlined),
                  selectedIcon: Icon(Icons.video_library_rounded),
                  label: Text('Library'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.search_rounded),
                  selectedIcon: Icon(Icons.search_rounded),
                  label: Text('Search'),
                ),
                NavigationRailDestination(
                  icon: Badge(
                    isLabelVisible: queueCount > 0,
                    label: Text('$queueCount'),
                    child: const Icon(Icons.inbox_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: queueCount > 0,
                    label: Text('$queueCount'),
                    child: const Icon(Icons.inbox_rounded),
                  ),
                  label: const Text('Requests'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: Text('Settings'),
                ),
              ],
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

class _NatBrandMark extends StatelessWidget {
  const _NatBrandMark({
    required this.username,
    required this.onProfileTap,
  });

  final String username;
  final VoidCallback onProfileTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: NatColors.netflixRed,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: const Text(
            'N',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 20,
            ),
          ),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: onProfileTap,
          borderRadius: BorderRadius.circular(20),
          child: CircleAvatar(
            radius: 15,
            backgroundColor: NatColors.surfaceElevated,
            child: Text(
              username.isEmpty ? 'U' : username[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
