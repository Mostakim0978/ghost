// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/l10n/app_localizations.dart';
import 'package:billmaster_pro/features/billing/presentation/bills_screen.dart';
import 'package:billmaster_pro/features/customers/presentation/customers_screen.dart';
import 'package:billmaster_pro/features/dashboard/presentation/dashboard_screen.dart';
import 'package:billmaster_pro/features/organizations/presentation/organizations_screen.dart';
import 'package:billmaster_pro/features/payments/presentation/payments_screen.dart';
import 'package:billmaster_pro/features/settings/presentation/more_and_settings_screens.dart';
import 'package:material_ui/material_ui.dart';

/// Main 5-Tab Bottom Navigation Shell:
/// 1. Dashboard  2. Customers  3. Bills  4. Payments  5. More
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);

    final pages = [
      DashboardScreen(
        onNavigateTab: (i) => setState(() => _index = i),
        onOpenSyncCenter: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const SyncCenterScreen()),
        ),
        onOpenOrganizations: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const OrganizationsScreen()),
        ),
      ),
      const CustomersScreen(),
      const BillsScreen(),
      const PaymentsScreen(),
      const MoreHubScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: const Icon(Icons.dashboard_rounded),
            label: s.navDashboard,
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline_rounded),
            selectedIcon: const Icon(Icons.people_rounded),
            label: s.navCustomers,
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long_rounded),
            label: s.navBills,
          ),
          NavigationDestination(
            icon: const Icon(Icons.payments_outlined),
            selectedIcon: const Icon(Icons.payments_rounded),
            label: s.navPayments,
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view_rounded),
            label: s.navMore,
          ),
        ],
      ),
    );
  }
}
