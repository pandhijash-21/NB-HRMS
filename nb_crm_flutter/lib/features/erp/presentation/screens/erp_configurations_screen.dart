import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../lookups/presentation/bloc/lookups_bloc.dart';
import '../../../lookups/presentation/widgets/config_square_tiles.dart';
import '../../domain/contractor_lookup_keys.dart';
import '../../domain/dpr_lookup_keys.dart';
import '../../domain/project_lookup_keys.dart';
import '../../domain/work_order_lookup_keys.dart';

class ErpConfigurationsScreen extends StatefulWidget {
  const ErpConfigurationsScreen({super.key});

  @override
  State<ErpConfigurationsScreen> createState() => _ErpConfigurationsScreenState();
}

class _ErpConfigurationsScreenState extends State<ErpConfigurationsScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    final bloc = context.read<LookupsBloc>();
    if (bloc.state.status == LoadStatus.initial) {
      bloc.add(const LookupsLoadRequested());
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matches(List<String?> haystacks) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    for (final h in haystacks) {
      if (h != null && h.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final q = _query.trim();

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        title: const Text('Configurations', style: TextStyle(fontWeight: FontWeight.w700)),
        leading: const AppBackButton(fallbackLocation: '/erp/home'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFFC5A059)),
            onPressed: () => context.read<LookupsBloc>().add(const LookupsLoadRequested()),
          ),
        ],
      ),
        body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          TourTarget(
            id: TourIds.step('erp.config', 2),
            child: ConfigSearchField(
            controller: _searchCtrl,
            query: q,
            onChanged: (v) => setState(() => _query = v),
            onClear: () {
              _searchCtrl.clear();
              setState(() => _query = '');
            },
          ),
          ),
          const SizedBox(height: 20),
          BlocBuilder<LookupsBloc, LookupsState>(
            builder: (context, lookupsState) {
              if (lookupsState.status == LoadStatus.loading && lookupsState.groups.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (lookupsState.status == LoadStatus.failure && lookupsState.groups.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text('Failed to load lookups: ${lookupsState.errorMessage ?? 'Unknown error'}'),
                  ),
                );
              }

              final groups = lookupsState.groups;
              final project = groups
                  .where((g) => kProjectLookupKeys.contains(g.key))
                  .where((g) => _matches([g.label, g.description, g.key]))
                  .toList();
              final contractorLookups = groups
                  .where((g) => kContractorLookupKeys.contains(g.key))
                  .where((g) => _matches([g.label, g.description, g.key]))
                  .toList();
              final inventoryLookups = groups
                  .where((g) => kInventoryLookupKeys.contains(g.key))
                  .where((g) => _matches([g.label, g.description, g.key]))
                  .toList();
              final purchaseLookups = groups
                  .where((g) => kPurchaseLookupKeys.contains(g.key))
                  .where((g) => _matches([g.label, g.description, g.key]))
                  .toList();
              final wo = groups
                  .where((g) => kWoLookupKeys.contains(g.key))
                  .where((g) => _matches([g.label, g.description, g.key]))
                  .toList();
              final dpr = groups
                  .where((g) => g.key == DprLookupKeys.grade || g.key == DprLookupKeys.status)
                  .where((g) => _matches([g.label, g.description, g.key]))
                  .toList();

              final resourceTiles = [
                if (_matches(['Inventory', 'Materials', 'item code', 'catalogue']))
                  ConfigSquareItem(
                    title: 'Inventory',
                    subtitle: 'Item code, category, brand…',
                    icon: Icons.inventory_2_outlined,
                    color: const Color(0xFF2563eb),
                    onTap: () => context.go('/erp/configurations/inventory'),
                  ),
                if (_matches(['Labour', 'Labor', 'rates', 'labour']))
                  ConfigSquareItem(
                    title: 'Labour',
                    subtitle: 'Types & rates',
                    icon: Icons.groups_outlined,
                    color: const Color(0xFFea580c),
                    onTap: () => context.go('/erp/configurations/labour'),
                  ),
                if (_matches(['Stores', 'Store', 'warehouse', 'location', 'property']))
                  ConfigSquareItem(
                    title: 'Stores',
                    subtitle: 'Name, location & property',
                    icon: Icons.warehouse_outlined,
                    color: const Color(0xFF0D9488),
                    onTap: () => context.go('/erp/configurations/stores'),
                  ),
              ];

              final auth = context.watch<AuthBloc>().state;
              final canReadVendors = Permissions.canReadContractors(
                auth.permissions,
                auth.user?.role,
              );
              final woStatic = [
                if (_matches(['Activities', 'Work activities', 'activities']))
                  ConfigSquareItem(
                    title: 'Activities',
                    subtitle: 'Work activities',
                    icon: Icons.timeline_outlined,
                    color: const Color(0xFF1e3a5f),
                    onTap: () => context.go('/erp/configurations/activities'),
                  ),
                if (canReadVendors &&
                    _matches(['Contractors', 'Vendors', 'Agencies', 'contractors', 'vendors', 'agencies']))
                  ConfigSquareItem(
                    title: 'Agencies',
                    subtitle: 'Agency / Contractor / Other',
                    icon: Icons.handshake_outlined,
                    color: const Color(0xFFdc2626),
                    onTap: () => context.go('/erp/configurations/vendors'),
                  ),
                for (final g in wo)
                  ConfigSquareItem(
                    title: g.label,
                    subtitle: '${g.options.where((o) => o.isActive).length} options',
                    icon: Icons.straighten_outlined,
                    color: const Color(0xFF64748b),
                    onTap: () => context.go('/erp/configurations/lookups/${g.key}'),
                  ),
              ];

              final paymentTermsMatch = _matches(['Payment Terms', 'Payment', 'Terms', 'Schedule', 'milestones']);
              final pricingFormulasMatch = _matches(['Pricing', 'Taxes', 'Formula', 'BSV', 'FRC', 'PLC', 'Maintenance', 'GST', 'Stamp Duty', 'Rates']);

              final any = project.isNotEmpty ||
                  paymentTermsMatch ||
                  pricingFormulasMatch ||
                  resourceTiles.isNotEmpty ||
                  woStatic.isNotEmpty ||
                  contractorLookups.isNotEmpty ||
                  inventoryLookups.isNotEmpty ||
                  purchaseLookups.isNotEmpty ||
                  dpr.isNotEmpty;

              if (!any) {
                return Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text(
                    q.isEmpty ? 'No configurations found.' : 'No configurations match “$q”.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: isDark ? Colors.white54 : const Color(0xFF607D8B)),
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (project.isNotEmpty || paymentTermsMatch || pricingFormulasMatch) ...[
                    _sectionTitle(isDark, 'Projects & Commercials'),
                    _sectionHint(isDark, 'Pricing formulas, payment terms, and dropdowns used on projects and unit pricing.'),
                    const SizedBox(height: 12),
                    ConfigSquareGrid(
                      tiles: [
                        if (pricingFormulasMatch)
                          ConfigSquareItem(
                            title: 'Pricing & Tax Formulas',
                            subtitle: 'Formulas for BSV, FRC, PLC, Taxes & Maintenance',
                            icon: Icons.calculate_outlined,
                            color: const Color(0xFF8B5CF6),
                            onTap: () => context.go('/erp/configurations/pricing-formulas'),
                          ),
                        if (paymentTermsMatch)
                          ConfigSquareItem(
                            title: 'Payment Terms',
                            subtitle: 'Milestone payment schedules & % terms',
                            icon: Icons.payments_outlined,
                            color: const Color(0xFF10b981),
                            onTap: () => context.go('/erp/configurations/payment-terms'),
                          ),
                        for (final g in project)
                          ConfigSquareItem(
                            title: g.label,
                            subtitle: '${g.options.where((o) => o.isActive).length} options',
                            icon: Icons.apartment_rounded,
                            color: const Color(0xFF2563eb),
                            onTap: () => context.go('/erp/configurations/lookups/${g.key}'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 28),
                  ],
                  if (resourceTiles.isNotEmpty) ...[
                    _sectionTitle(isDark, 'BOQ & Resources'),
                    _sectionHint(isDark, 'Inventory, labour, and stores for ERP.'),
                    const SizedBox(height: 12),
                    ConfigSquareGrid(tiles: resourceTiles),
                    const SizedBox(height: 28),
                  ],
                  if (woStatic.isNotEmpty || contractorLookups.isNotEmpty) ...[
                    _sectionTitle(isDark, 'Work Orders'),
                    _sectionHint(isDark, 'Activities, vendors, and measurement units.'),
                    const SizedBox(height: 12),
                    if (woStatic.isNotEmpty) ConfigSquareGrid(tiles: woStatic),
                    if (contractorLookups.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _sectionTitle(isDark, 'Agency lookups', small: true),
                      const SizedBox(height: 10),
                      ConfigSquareGrid(
                        tiles: [
                          for (final g in contractorLookups)
                            ConfigSquareItem(
                              title: g.label,
                              subtitle: '${g.options.where((o) => o.isActive).length} options',
                              icon: Icons.list_alt_rounded,
                              color: const Color(0xFF0891b2),
                              onTap: () => context.go('/erp/configurations/lookups/${g.key}'),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 28),
                  ],
                  if (inventoryLookups.isNotEmpty) ...[
                    _sectionTitle(isDark, 'Inventory lookups'),
                    _sectionHint(isDark, 'Category, brand, UoM, and size options for inventory.'),
                    const SizedBox(height: 12),
                    ConfigSquareGrid(
                      tiles: [
                        for (final g in inventoryLookups)
                          ConfigSquareItem(
                            title: g.label,
                            subtitle: '${g.options.where((o) => o.isActive).length} options',
                            icon: Icons.category_outlined,
                            color: const Color(0xFF4f46e5),
                            onTap: () => context.go('/erp/configurations/lookups/${g.key}'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 28),
                  ],
                  if (purchaseLookups.isNotEmpty) ...[
                    _sectionTitle(isDark, 'Purchase lookups'),
                    _sectionHint(isDark, 'PR type, priority, and payment terms.'),
                    const SizedBox(height: 12),
                    ConfigSquareGrid(
                      tiles: [
                        for (final g in purchaseLookups)
                          ConfigSquareItem(
                            title: g.label,
                            subtitle: '${g.options.where((o) => o.isActive).length} options',
                            icon: Icons.shopping_bag_outlined,
                            color: const Color(0xFFb45309),
                            onTap: () => context.go('/erp/configurations/lookups/${g.key}'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 28),
                  ],
                  if (dpr.isNotEmpty) ...[
                    _sectionTitle(isDark, 'DPR'),
                    _sectionHint(isDark, 'Grade and status options for daily progress reports.'),
                    const SizedBox(height: 12),
                    ConfigSquareGrid(
                      tiles: [
                        for (final g in dpr)
                          ConfigSquareItem(
                            title: g.label,
                            subtitle: '${g.options.where((o) => o.isActive).length} options',
                            icon: g.key == DprLookupKeys.grade
                                ? Icons.grade_outlined
                                : Icons.flag_outlined,
                            color: const Color(0xFF1e3a5f),
                            onTap: () => context.go('/erp/configurations/lookups/${g.key}'),
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(bool isDark, String text, {bool small = false}) {
    return Text(
      text,
      style: TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: small ? 13 : 15,
        color: isDark ? (small ? Colors.white70 : Colors.white) : const Color(0xFF212F3D),
      ),
    );
  }

  Widget _sectionHint(bool isDark, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: isDark ? Colors.white54 : const Color(0xFF607D8B),
        ),
      ),
    );
  }
}
