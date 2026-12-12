import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';
import '../bloc/crm_headers_bloc.dart';
import '../widgets/crm_scope_selector.dart';

class CrmHeadersScreen extends StatelessWidget {
  const CrmHeadersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<CrmHeadersBloc>(
      create: (ctx) => CrmHeadersBloc(
        crmRepository: ctx.read<CrmRepository>(),
      )..add(const CrmHeadersLoadRequested()),
      child: const _CrmHeadersView(),
    );
  }
}

class _CrmHeadersView extends StatelessWidget {
  const _CrmHeadersView();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFFC5A059).withValues(alpha: 0.18)
        : const Color(0xFFE2E8F0);
    final textMuted = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF64748B);
    final primaryGold = isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB);

    return BlocConsumer<CrmHeadersBloc, CrmHeadersState>(
      listener: (context, state) {
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!), backgroundColor: Colors.red),
          );
        } else if (state.actionMessage != null && state.actionMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.actionMessage!), backgroundColor: Colors.green),
          );
        }
      },
      builder: (context, state) {
        final selectedProject = state.selectedProject;
        return Scaffold(
          backgroundColor: isDark ? const Color(0xFF141210) : const Color(0xFFF8FAFC),
          appBar: AppBar(
            title: TourTarget(
              id: TourIds.step('crm.headers', 2),
              child: Text(selectedProject == null
                ? 'Projects & Campaign Webhooks'
                : '${selectedProject.name} — Campaigns & Headers'),
            ),
            leading: selectedProject != null
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () {
                      context.read<CrmHeadersBloc>().add(const CrmHeadersProjectSelected(null));
                    },
                  )
                : const AppBackButton(fallbackLocation: '/crm/pre-sales'),
            backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            actions: [
              CrmScopeSelectorWidget(
                onScopeChanged: () {
                  context.read<CrmHeadersBloc>().add(const CrmHeadersLoadRequested());
                },
              ),
              const SizedBox(width: 8),
              if (selectedProject == null)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ElevatedButton.icon(
                    onPressed: () => _showAddProjectDialog(context, primaryGold),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Project'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGold,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ElevatedButton.icon(
                    onPressed: () => _showAddCampaignDialog(context, selectedProject, primaryGold),
                    icon: const Icon(Icons.campaign_rounded, size: 18),
                    label: const Text('Add Campaign'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGold,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () {
                  context.read<CrmHeadersBloc>().add(const CrmHeadersLoadRequested());
                },
              ),
            ],
          ),
          body: selectedProject == null
              ? _buildProjectsView(context, state, isDark, cardBg, borderColor, textMuted, primaryGold)
              : _buildProjectDetailView(context, state, selectedProject, isDark, cardBg, borderColor, textMuted, primaryGold),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // View 1: Projects List
  // ---------------------------------------------------------------------------
  Widget _buildProjectsView(
    BuildContext context,
    CrmHeadersState state,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textMuted,
    Color primaryColor,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Banner Info
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1B18) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.account_tree_outlined, color: primaryColor, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Project Campaigns & Header Ingestion',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Select or create a project to manage its marketing campaigns, copy inbound Webhook URLs, and control dynamic table headers.',
                        style: TextStyle(fontSize: 13, color: textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ALL PROJECTS',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (state.status == LoadStatus.loading && state.projects.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
              ),
            )
          else if (state.status == LoadStatus.failure && state.projects.isEmpty)
            Center(child: Text('Error loading projects: ${state.errorMessage}', style: const TextStyle(color: Colors.red)))
          else if (state.projects.isEmpty)
            Container(
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.folder_open_outlined, size: 48, color: textMuted),
                    const SizedBox(height: 14),
                    const Text(
                      'No Projects Created Yet',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Click "+ Add Project" to create your first real estate project / module.',
                      style: TextStyle(fontSize: 13, color: textMuted),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: () => _showAddProjectDialog(context, primaryColor),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Project'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 700;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: isWide ? 2 : 1,
                    mainAxisExtent: 170,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: state.projects.length,
                  itemBuilder: (context, idx) {
                    final project = state.projects[idx];
                    return _buildProjectCard(context, project, isDark, cardBg, borderColor, textMuted, primaryColor);
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildProjectCard(
    BuildContext context,
    CrmProject project,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textMuted,
    Color primaryColor,
  ) {
    final dateFormat = DateFormat('dd MMM yyyy');
    return InkWell(
      onTap: () {
        context.read<CrmHeadersBloc>().add(CrmHeadersProjectSelected(project));
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.apartment_rounded, color: primaryColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.name,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Code: ${project.code}${project.location != null ? " • ${project.location}" : ""}',
                        style: TextStyle(fontSize: 12, color: textMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded, size: 20, color: textMuted),
                  onSelected: (val) {
                    if (val == 'edit') {
                      _showEditProjectDialog(context, project);
                    } else if (val == 'delete') {
                      _confirmDeleteProject(context, project);
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit_outlined, size: 18), SizedBox(width: 8), Text('Edit')])),
                    const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red), SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red))])),
                  ],
                ),
              ],
            ),
            if (project.description != null && project.description!.isNotEmpty)
              Text(
                project.description!,
                style: TextStyle(fontSize: 12, color: textMuted, fontStyle: FontStyle.italic),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.campaign_outlined, size: 14, color: primaryColor),
                      const SizedBox(width: 6),
                      Text(
                        '${project.campaigns.length} Campaigns',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: primaryColor),
                      ),
                    ],
                  ),
                ),
                if (project.startDate != null)
                  Text(
                    'Started: ${dateFormat.format(project.startDate!)}',
                    style: TextStyle(fontSize: 11, color: textMuted),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // View 2: Project Detail (Campaigns & Headers)
  // ---------------------------------------------------------------------------
  Widget _buildProjectDetailView(
    BuildContext context,
    CrmHeadersState state,
    CrmProject project,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textMuted,
    Color primaryColor,
  ) {
    final campaigns = state.campaigns;
    final selectedCampaignId = state.selectedCampaignId;
    final columns = state.columns;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Project Summary Banner (Clean, no duplicate New Campaign button)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.apartment_rounded, color: primaryColor, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.name,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Code: ${project.code}${project.location != null ? " • ${project.location}" : ""}',
                        style: TextStyle(fontSize: 13, color: textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Campaigns List Section
          Text(
            'CAMPAIGNS & INBOUND WEBHOOKS',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: textMuted,
            ),
          ),
          const SizedBox(height: 12),

          if (state.status == LoadStatus.loading && campaigns.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
              ),
            )
          else if (state.status == LoadStatus.failure && campaigns.isEmpty)
            Text('Error loading campaigns: ${state.errorMessage}', style: const TextStyle(color: Colors.red))
          else if (campaigns.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.campaign_outlined, size: 36, color: textMuted),
                    const SizedBox(height: 10),
                    Text(
                      '0 Campaigns created for this project yet.',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: isDark ? Colors.white : const Color(0xFF1E293B)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Click "+ Add Campaign" in the top-right toolbar to create your first campaign.',
                      style: TextStyle(fontSize: 12, color: textMuted),
                    ),
                  ],
                ),
              ),
            )
          else
            Builder(
              builder: (context) {
                final effectiveCampaignId =
                    (selectedCampaignId != null && campaigns.any((c) => c.id == selectedCampaignId))
                        ? selectedCampaignId
                        : campaigns.first.id;

                return Column(
                  children: [
                    // Campaign Selector Chips
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: campaigns.map((camp) {
                          final isSelected = camp.id == effectiveCampaignId;
                          return Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: ChoiceChip(
                              selected: isSelected,
                              onSelected: (_) {
                                context.read<CrmHeadersBloc>().add(CrmHeadersCampaignSelected(camp.id));
                              },
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isSelected ? Icons.check_circle_rounded : Icons.campaign_outlined,
                                  size: 16,
                                  color: isSelected ? Colors.white : primaryColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  camp.name,
                                  style: TextStyle(
                                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                    color: isSelected ? Colors.white : (isDark ? Colors.white : Colors.black87),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isSelected ? Colors.white.withValues(alpha: 0.25) : (isDark ? Colors.white12 : Colors.grey.shade200),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    camp.binLeadsCount > 0
                                        ? '${camp.activeLeadsCount} active · ${camp.totalLeadsCount} total'
                                        : '${camp.leadsCount} leads',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isSelected ? Colors.white : textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            selectedColor: primaryColor,
                            backgroundColor: isDark ? const Color(0xFF282521) : const Color(0xFFF1F5F9),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(
                                color: isSelected ? primaryColor : borderColor,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Selected Campaign Webhook URL & Actions card
                  ...campaigns.where((c) => c.id == effectiveCampaignId).map((activeCamp) {
                    final webhookUrl = activeCamp.webhookUrl;
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Icon(Icons.campaign_rounded, color: primaryColor, size: 20),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'Campaign: ${activeCamp.name}',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: activeCamp.platform == 'GOOGLE'
                                            ? const Color(0xFFEA4335).withValues(alpha: 0.12)
                                            : activeCamp.platform == 'META'
                                                ? const Color(0xFF2563EB).withValues(alpha: 0.12)
                                                : Colors.grey.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        activeCamp.platformLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: activeCamp.platform == 'GOOGLE'
                                              ? const Color(0xFFEA4335)
                                              : activeCamp.platform == 'META'
                                                  ? const Color(0xFF2563EB)
                                                  : Colors.grey.shade700,
                                        ),
                                      ),
                                    ),
                                    if (activeCamp.adId != null && activeCamp.adId!.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.purple.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'Tag: ${activeCamp.adId}',
                                          style: const TextStyle(fontSize: 11, color: Colors.purple, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 18),
                                    tooltip: 'Edit Campaign',
                                    onPressed: () => _showEditCampaignDialog(context, activeCamp, primaryColor),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                                    tooltip: 'Delete Campaign',
                                    onPressed: () => _confirmDeleteCampaign(context, activeCamp),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _CampaignAllocationPanel(
                            campaign: activeCamp,
                            isDark: isDark,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            textMuted: textMuted,
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Icon(Icons.link_rounded, color: textMuted, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                'Inbound Webhook URL (paste into Meta / Google Lead Form / n8n)',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textMuted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF141210) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: borderColor),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: SelectableText(
                                    webhookUrl.isNotEmpty ? webhookUrl : 'Generating webhook endpoint...',
                                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.copy_rounded, size: 18),
                                  tooltip: 'Copy Webhook URL',
                                  onPressed: webhookUrl.isNotEmpty
                                      ? () {
                                          Clipboard.setData(ClipboardData(text: webhookUrl));
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Text('Webhook URL copied! Paste into Meta / Google Lead Form / n8n.'),
                                              backgroundColor: Colors.green,
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: webhookUrl.isEmpty
                                      ? null
                                      : () => _testCampaignWebhookPing(context, activeCamp, primaryColor),
                                  icon: const Icon(Icons.bolt_rounded, size: 18),
                                  label: const Text('Test Ping'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: primaryColor,
                                    side: BorderSide(color: primaryColor),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Sends a sample ${activeCamp.platformLabel} lead with your Ad ID and shows the webhook response.',
                                  style: TextStyle(fontSize: 11, color: textMuted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              );
            },
          ),
          const SizedBox(height: 28),

          // Headers & Dynamic Columns Management
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TABLE HEADERS & VISIBILITY TOGGLE',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Toggle ON to display in Pre-Sales table. Toggle OFF to hide.',
                    style: TextStyle(fontSize: 12, color: textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _showMergeColumnsDialog(context, primaryColor),
                    icon: const Icon(Icons.call_merge_rounded, size: 16),
                    label: const Text('Merge Columns'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryColor,
                      side: BorderSide(color: primaryColor),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddColumnDialog(context),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add Header'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Columns Table
          if (state.status == LoadStatus.loading && columns.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
              ),
            )
          else if (state.status == LoadStatus.failure && columns.isEmpty)
            Center(child: Text('Error loading headers: ${state.errorMessage}', style: const TextStyle(color: Colors.red)))
          else if (columns.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.view_column_outlined, size: 40, color: textMuted),
                    const SizedBox(height: 12),
                    const Text(
                      'This campaign has its own headers (separate from other campaigns).\n'
                      'Add columns here, or import Excel / receive a webhook — fields appear automatically.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Incoming webhooks will automatically register headers here with First Letter Capitalization and Underscores.',
                      style: TextStyle(fontSize: 12, color: textMuted),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: columns.length,
                separatorBuilder: (_, __) => Divider(height: 1, color: borderColor),
                itemBuilder: (context, idx) {
                  final col = columns[idx];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF282521) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Center(
                            child: Text(
                              '${idx + 1}',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textMuted),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    col.label,
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isDark ? Colors.white10 : Colors.black12,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      col.dataType,
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textMuted),
                                    ),
                                  ),
                                  if (col.isSystem) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.blue.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text('DEFAULT', style: TextStyle(fontSize: 10, color: Colors.blue, fontWeight: FontWeight.w700)),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Key: ${col.columnKey}${col.options.isNotEmpty ? " • Options: [${col.options.join(', ')}]" : ""}',
                                style: TextStyle(fontSize: 12, color: textMuted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Horizontal Visibility Toggle (Zero vertical overflow)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              col.isVisibleInTable ? 'VISIBLE' : 'HIDDEN',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: col.isVisibleInTable ? const Color(0xFF16A34A) : textMuted,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Switch(
                              value: col.isVisibleInTable,
                              activeThumbColor: primaryColor,
                              onChanged: (val) {
                                context.read<CrmHeadersBloc>().add(
                                      CrmHeadersColumnVisibilityToggled(col.id, val),
                                    );
                              },
                            ),
                          ],
                        ),
                        if (!col.isSystem) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 20),
                            tooltip: 'Delete Column',
                            onPressed: () => _confirmDeleteColumn(context, col),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialog: Add Project
  // ---------------------------------------------------------------------------
  void _showAddProjectDialog(BuildContext context, Color primaryColor) {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final locationCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Real Estate Project'),
          content: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Project Name *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Skyline Heights, Greenwood Residency',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      final generated = val.toUpperCase().trim().replaceAll(RegExp(r'[^A-Z0-9_]'), '_');
                      codeCtrl.text = generated;
                      setDialogState(() {});
                    },
                  ),
                  const SizedBox(height: 14),

                  const Text('Project Code *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. SKYLINE_HEIGHTS',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),

                  const Text('Location / City', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: locationCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Ahmedabad, SG Highway',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),

                  const Text('Start Date', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selectedDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                      );
                      if (picked != null) {
                        setDialogState(() => selectedDate = picked);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(DateFormat('dd MMM yyyy').format(selectedDate)),
                          const Icon(Icons.calendar_today_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  const Text('Description (Optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      hintText: 'e.g. 3 & 4 BHK Luxury Apartments',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final code = codeCtrl.text.trim();
                if (name.isEmpty || code.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter Project Name and Code')),
                  );
                  return;
                }

                Navigator.pop(dialogCtx);
                context.read<CrmHeadersBloc>().add(
                      CrmHeadersProjectCreated({
                        'name': name,
                        'code': code,
                        'location': locationCtrl.text.trim().isEmpty ? null : locationCtrl.text.trim(),
                        'startDate': selectedDate.toIso8601String(),
                        'description': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                      }),
                    );
              },
              child: const Text('Create Project'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditProjectDialog(BuildContext context, CrmProject project) {
    final nameCtrl = TextEditingController(text: project.name);
    final locationCtrl = TextEditingController(text: project.location ?? '');
    final descCtrl = TextEditingController(text: project.description ?? '');

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Edit Project: ${project.name}'),
        content: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Project Name', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: locationCtrl, decoration: const InputDecoration(labelText: 'Location', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder())),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(dialogCtx);
              context.read<CrmHeadersBloc>().add(
                    CrmHeadersProjectUpdated(project.id, {
                      'name': name,
                      'location': locationCtrl.text.trim().isEmpty ? null : locationCtrl.text.trim(),
                      'description': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                    }),
                  );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteProject(BuildContext context, CrmProject project) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Project?'),
        content: Text('Are you sure you want to delete project "${project.name}"? All associated campaigns will also be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<CrmHeadersBloc>().add(CrmHeadersProjectDeleted(project.id));
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialog: Add Campaign
  // ---------------------------------------------------------------------------
  void _showAddCampaignDialog(BuildContext context, CrmProject project, Color primaryColor) {
    final nameCtrl = TextEditingController();
    final adIdCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();
    List<int> selectedTelecallerIds = [];
    String assignmentMode = 'ROUND_ROBIN';
    String platform = 'GOOGLE';
    List<CrmSalesUser> employees = [];
    bool employeesLoaded = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (!employeesLoaded) {
            context.read<CrmRepository>().getHrmsEmployees().then((list) {
              if (dialogCtx.mounted) {
                setDialogState(() {
                  employees = list;
                  employeesLoaded = true;
                });
              }
            }).catchError((_) {});
          }

          final selectedEmployees = employees.where((e) => selectedTelecallerIds.contains(e.employeeId)).toList();
          final tagHint = platform == 'GOOGLE'
              ? 'e.g. AW-18215320232, G-XXXXXXXX, GTM-XXXXXX'
              : platform == 'META'
                  ? 'e.g. 2385194820194 (Meta Ad ID)'
                  : 'e.g. website form tag / external id';

          return AlertDialog(
            title: Text('Add Campaign — ${project.name}'),
            content: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Campaign Name *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Google Search 2026, Meta Lead Ads',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text('Platform *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Google Ads', style: TextStyle(fontSize: 11)),
                          selected: platform == 'GOOGLE',
                          onSelected: (_) => setDialogState(() => platform = 'GOOGLE'),
                        ),
                        ChoiceChip(
                          label: const Text('Meta Ads', style: TextStyle(fontSize: 11)),
                          selected: platform == 'META',
                          onSelected: (_) => setDialogState(() => platform = 'META'),
                        ),
                        ChoiceChip(
                          label: const Text('Website / Other', style: TextStyle(fontSize: 11)),
                          selected: platform == 'WEBHOOK',
                          onSelected: (_) => setDialogState(() => platform = 'WEBHOOK'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    const Text('Tag / Ad ID *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: adIdCtrl,
                      decoration: InputDecoration(
                        hintText: tagHint,
                        border: const OutlineInputBorder(),
                        helperText: 'One campaign = one tag. Create another campaign for another Google/Meta tag.',
                        helperMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text('Campaign Launch Date *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(DateFormat('dd MMM yyyy').format(selectedDate)),
                            const Icon(Icons.calendar_today_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text('Assign leads to person(s)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    const Text(
                      'Incoming leads from this campaign webhook are routed to these people (status: Not Started).',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),

                    InkWell(
                      onTap: () => _showTelecallerCheckboxDialog(
                        context: context,
                        employees: employees,
                        initialSelected: selectedTelecallerIds,
                        onConfirmed: (updated) => setDialogState(() => selectedTelecallerIds = updated),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.checklist_rounded, size: 18, color: Color(0xFF2563EB)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                selectedTelecallerIds.isEmpty
                                    ? 'Select people with checkboxes...'
                                    : '${selectedTelecallerIds.length} person(s) assigned (Click to modify)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: selectedTelecallerIds.isEmpty ? FontWeight.normal : FontWeight.bold,
                                ),
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down_rounded),
                          ],
                        ),
                      ),
                    ),
                    if (selectedEmployees.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: selectedEmployees.map((emp) {
                          return Chip(
                            avatar: CircleAvatar(
                              radius: 10,
                              child: Text(emp.fullName.isNotEmpty ? emp.fullName[0].toUpperCase() : '?', style: const TextStyle(fontSize: 10)),
                            ),
                            label: Text(emp.fullName, style: const TextStyle(fontSize: 11)),
                            deleteIcon: const Icon(Icons.close, size: 14),
                            onDeleted: () => setDialogState(() => selectedTelecallerIds.remove(emp.employeeId)),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Text('Routing Mode: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Round-Robin', style: TextStyle(fontSize: 11)),
                            selected: assignmentMode == 'ROUND_ROBIN',
                            onSelected: (val) => setDialogState(() => assignmentMode = 'ROUND_ROBIN'),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Specific (First Person)', style: TextStyle(fontSize: 11)),
                            selected: assignmentMode == 'SPECIFIC',
                            onSelected: (val) => setDialogState(() => assignmentMode = 'SPECIFIC'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),

                    const Text('Description (Optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Targeting 3 BHK buyers in Ahmedabad',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),

                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: primaryColor.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline_rounded, size: 18, color: primaryColor),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'A unique Webhook URL will be generated. This campaign keeps its own headers (not shared with Manual or other campaigns). Paste the URL into Meta / Google / n8n.',
                              style: TextStyle(fontSize: 12, color: primaryColor),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  final adId = adIdCtrl.text.trim();
                  if (name.isEmpty || adId.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please enter Campaign Name and Tag / Ad ID')),
                    );
                    return;
                  }

                  Navigator.pop(dialogCtx);
                  context.read<CrmHeadersBloc>().add(
                        CrmHeadersCampaignCreated({
                          'projectId': project.id,
                          'name': name,
                          'adId': adId,
                          'platform': platform,
                          'startDate': selectedDate.toIso8601String(),
                          'description': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                          'module': 'PRE_SALES',
                          'assignedTelecallerIds': selectedTelecallerIds,
                          'assignmentMode': assignmentMode,
                        }),
                      );
                },
                child: const Text('Create Campaign'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showTelecallerCheckboxDialog({
    required BuildContext context,
    required List<CrmSalesUser> employees,
    required List<int> initialSelected,
    required Function(List<int>) onConfirmed,
  }) {
    List<int> tempSelected = List.from(initialSelected);
    String searchQuery = '';

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setLocalState) {
          final filtered = employees.where((e) {
            if (searchQuery.isEmpty) return true;
            return e.fullName.toLowerCase().contains(searchQuery.toLowerCase()) ||
                (e.designation ?? '').toLowerCase().contains(searchQuery.toLowerCase());
          }).toList();

          return AlertDialog(
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Select assignees', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                TextButton(
                  onPressed: () {
                    setLocalState(() {
                      if (tempSelected.length == employees.length) {
                        tempSelected.clear();
                      } else {
                        tempSelected = employees.map((e) => e.employeeId).toList();
                      }
                    });
                  },
                  child: Text(tempSelected.length == employees.length ? 'Deselect All' : 'Select All'),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              height: 400,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search by name, designation or role...',
                      prefixIcon: Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    onChanged: (val) => setLocalState(() => searchQuery = val),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Leads for this campaign go only to the people you select (any role — not telecallers only).',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No people match search'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (ctx, idx) {
                              final emp = filtered[idx];
                              final isChecked = tempSelected.contains(emp.employeeId);
                              return CheckboxListTile(
                                value: isChecked,
                                title: Text(emp.fullName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                subtitle: Text('${emp.designation ?? ""} • #${emp.employeeId}', style: const TextStyle(fontSize: 11)),
                                secondary: CircleAvatar(
                                  radius: 14,
                                  child: Text(emp.fullName.isNotEmpty ? emp.fullName[0].toUpperCase() : '?', style: const TextStyle(fontSize: 11)),
                                ),
                                dense: true,
                                onChanged: (val) {
                                  setLocalState(() {
                                    if (val == true) {
                                      tempSelected.add(emp.employeeId);
                                    } else {
                                      tempSelected.remove(emp.employeeId);
                                    }
                                  });
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  onConfirmed(tempSelected);
                },
                child: Text('Confirm (${tempSelected.length})'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialog: Add Dynamic Column
  // ---------------------------------------------------------------------------
  void _showAddColumnDialog(BuildContext context) {
    final labelCtrl = TextEditingController();
    final keyCtrl = TextEditingController();
    final optionsCtrl = TextEditingController();
    String selectedType = 'TEXT';
    bool isRequired = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Table Header'),
          content: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Header Label *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Client Budget, Unit Preference',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      final generated = val
                          .trim()
                          .replaceAll(RegExp(r'[\s\-.]+'), '_')
                          .split('_')
                          .where((p) => p.isNotEmpty)
                          .map((p) => p[0].toUpperCase() + p.substring(1))
                          .join('_');
                      keyCtrl.text = generated;
                      setDialogState(() {});
                    },
                  ),
                  const SizedBox(height: 14),

                  const Text('Normalized Key (Underscore & Capitalized) *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: keyCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Client_Budget, Unit_Preference',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),

                  const Text('Data Type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  NbDropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedType,
                    items: const [
                      DropdownMenuItem(value: 'TEXT', child: Text('Text')),
                      DropdownMenuItem(value: 'NUMBER', child: Text('Number')),
                      DropdownMenuItem(value: 'DATE', child: Text('Date')),
                      DropdownMenuItem(value: 'SELECT', child: Text('Dropdown (Select)')),
                      DropdownMenuItem(value: 'PHONE', child: Text('Phone Number')),
                      DropdownMenuItem(value: 'EMAIL', child: Text('Email Address')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => selectedType = val);
                    },
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),

                  if (selectedType == 'SELECT') ...[
                    const SizedBox(height: 14),
                    const Text('Dropdown Choices (Comma separated)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: optionsCtrl,
                      decoration: const InputDecoration(
                        hintText: 'e.g. 1 BHK, 2 BHK, 3 BHK, Villa',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mandatory / Required Field'),
                    value: isRequired,
                    onChanged: (val) => setDialogState(() => isRequired = val),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final label = labelCtrl.text.trim();
                final key = keyCtrl.text.trim();
                if (label.isEmpty || key.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter Header Label and Key')),
                  );
                  return;
                }

                List<String> options = [];
                if (selectedType == 'SELECT' && optionsCtrl.text.trim().isNotEmpty) {
                  options = optionsCtrl.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
                }

                Navigator.pop(dialogCtx);
                context.read<CrmHeadersBloc>().add(
                      CrmHeadersColumnCreated({
                        'module': 'PRE_SALES',
                        'columnKey': key,
                        'label': label,
                        'dataType': selectedType,
                        'options': options,
                        'isRequired': isRequired,
                        'isVisibleInTable': true,
                      }),
                    );
              },
              child: const Text('Add Header'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialog: Merge Columns
  // ---------------------------------------------------------------------------
  void _showMergeColumnsDialog(BuildContext context, Color primaryColor) {
    final cols = context.read<CrmHeadersBloc>().state.columns;
    if (cols.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least 2 columns are required to perform a merge.')),
      );
      return;
    }

    String sourceKey = cols[0].columnKey;
    String targetKey = cols[1].columnKey;
    String retainedLabel = cols[1].label;
    final labelCtrl = TextEditingController(text: retainedLabel);

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Merge Columns'),
          content: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: primaryColor.withValues(alpha: 0.2)),
                    ),
                    child: Text(
                      'Merge two columns that have the same meaning (e.g. "client_name" into "Name"). All existing lead data from Source will be transferred to Target, and Source column will be deleted.',
                      style: TextStyle(fontSize: 12, color: primaryColor),
                    ),
                  ),
                  const SizedBox(height: 16),

                  const Text('Source Column (To be merged & removed) *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  NbDropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: sourceKey,
                    items: cols
                        .map((c) => DropdownMenuItem(
                              value: c.columnKey,
                              child: Text('${c.label} (${c.columnKey})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => sourceKey = val);
                      }
                    },
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 14),

                  const Text('Target Column (To keep & store data) *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  NbDropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: targetKey,
                    items: cols
                        .map((c) => DropdownMenuItem(
                              value: c.columnKey,
                              child: Text('${c.label} (${c.columnKey})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          targetKey = val;
                          final match = cols.firstWhere((c) => c.columnKey == val);
                          retainedLabel = match.label;
                          labelCtrl.text = match.label;
                        });
                      }
                    },
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 14),

                  const Text('Final Retained Header Label *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Client Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
              onPressed: () {
                if (sourceKey == targetKey) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Source and Target columns cannot be the same')),
                  );
                  return;
                }

                Navigator.pop(dialogCtx);
                context.read<CrmHeadersBloc>().add(
                  CrmHeadersColumnsMerged(
                    sourceKey: sourceKey,
                    targetKey: targetKey,
                    targetLabel: labelCtrl.text.trim().isEmpty ? null : labelCtrl.text.trim(),
                  ),
                );
              },
              child: const Text('Confirm & Merge'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _testCampaignWebhookPing(
    BuildContext context,
    CrmCampaign camp,
    Color primaryColor,
  ) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    Map<String, dynamic>? result;
    Object? error;
    try {
      result = await context.read<CrmRepository>().testCampaignWebhook(camp.id);
    } catch (e) {
      error = e;
    }

    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // loading

    final pretty = const JsonEncoder.withIndent('  ');
    final success = result != null && result['success'] == true;
    final responseBody = result != null
        ? pretty.convert(result)
        : pretty.convert({'success': false, 'error': error?.toString() ?? 'Unknown error'});
    final requestBody = result?['requestPayload'] != null
        ? pretty.convert(result!['requestPayload'])
        : '';
    final webhookResponse = result?['response'] != null
        ? pretty.convert(result!['response'])
        : '';

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                success ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                color: success ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  success ? 'Webhook Test OK' : 'Webhook Test Failed',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    success
                        ? 'Sample ${camp.platformLabel} lead was accepted. Share the webhook URL with the ads person — intake is live.'
                        : 'Ping did not succeed. Check Ad ID / webhook token, then try again.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (result?['webhookUrl'] != null) ...[
                    const Text('Webhook URL', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    SelectableText(
                      result!['webhookUrl'].toString(),
                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (result?['adId'] != null) ...[
                    Text(
                      'Ad / Tag ID: ${result!['adId']}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                  ],
                  if (result?['elapsedMs'] != null)
                    Text(
                      'Elapsed: ${result!['elapsedMs']} ms',
                      style: TextStyle(fontSize: 11, color: isDark ? Colors.white54 : Colors.grey),
                    ),
                  if (requestBody.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('Request payload', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF141210) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        requestBody,
                        style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                      ),
                    ),
                  ],
                  if (webhookResponse.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('Webhook response', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (success ? const Color(0xFF16A34A) : const Color(0xFFDC2626))
                            .withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (success ? const Color(0xFF16A34A) : const Color(0xFFDC2626))
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: SelectableText(
                        webhookResponse,
                        style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                      ),
                    ),
                  ],
                  if (!success && error != null) ...[
                    const SizedBox(height: 12),
                    SelectableText(
                      responseBody,
                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: Color(0xFFDC2626)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: responseBody));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Full test result copied')),
                );
              },
              child: const Text('Copy Result'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
  }

  void _showEditCampaignDialog(BuildContext context, CrmCampaign camp, Color primaryColor) {
    final nameCtrl = TextEditingController(text: camp.name);
    final adIdCtrl = TextEditingController(text: camp.adId ?? '');
    final descCtrl = TextEditingController(text: camp.description ?? '');
    List<int> selectedTelecallerIds = List.from(camp.assignedTelecallerIds);
    String assignmentMode = camp.assignmentMode.isNotEmpty ? camp.assignmentMode : 'ROUND_ROBIN';
    String platform = camp.platform.isNotEmpty ? camp.platform.toUpperCase() : 'WEBHOOK';
    List<CrmSalesUser> employees = [];
    bool employeesLoaded = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (!employeesLoaded) {
            context.read<CrmRepository>().getHrmsEmployees().then((list) {
              if (dialogCtx.mounted) {
                setDialogState(() {
                  employees = list;
                  employeesLoaded = true;
                });
              }
            }).catchError((_) {});
          }

          final selectedEmployees = employees.where((e) => selectedTelecallerIds.contains(e.employeeId)).toList();
          final tagHint = platform == 'GOOGLE'
              ? 'e.g. AW-18215320232, G-XXXXXXXX, GTM-XXXXXX'
              : platform == 'META'
                  ? 'e.g. 2385194820194 (Meta Ad ID)'
                  : 'e.g. website form tag / external id';

          return AlertDialog(
            title: Text('Edit Campaign — ${camp.name}'),
            content: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Campaign Name *', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    const Text('Platform', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Google Ads', style: TextStyle(fontSize: 11)),
                          selected: platform == 'GOOGLE',
                          onSelected: (_) => setDialogState(() => platform = 'GOOGLE'),
                        ),
                        ChoiceChip(
                          label: const Text('Meta Ads', style: TextStyle(fontSize: 11)),
                          selected: platform == 'META',
                          onSelected: (_) => setDialogState(() => platform = 'META'),
                        ),
                        ChoiceChip(
                          label: const Text('Website / Other', style: TextStyle(fontSize: 11)),
                          selected: platform == 'WEBHOOK',
                          onSelected: (_) => setDialogState(() => platform = 'WEBHOOK'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: adIdCtrl,
                      decoration: InputDecoration(
                        labelText: 'Tag / Ad ID',
                        hintText: tagHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text('Assign leads to person / group', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    const Text(
                      'Inbound leads from this campaign webhook go to these people (status: Not Started)',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),

                    InkWell(
                      onTap: () => _showTelecallerCheckboxDialog(
                        context: context,
                        employees: employees,
                        initialSelected: selectedTelecallerIds,
                        onConfirmed: (updated) => setDialogState(() => selectedTelecallerIds = updated),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.checklist_rounded, size: 18, color: Color(0xFF2563EB)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                selectedTelecallerIds.isEmpty
                                    ? 'Select people with checkboxes...'
                                    : '${selectedTelecallerIds.length} person(s) assigned (Click to modify)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: selectedTelecallerIds.isEmpty ? FontWeight.normal : FontWeight.bold,
                                ),
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down_rounded),
                          ],
                        ),
                      ),
                    ),
                    if (selectedEmployees.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: selectedEmployees.map((emp) {
                          return Chip(
                            avatar: CircleAvatar(
                              radius: 10,
                              child: Text(emp.fullName.isNotEmpty ? emp.fullName[0].toUpperCase() : '?', style: const TextStyle(fontSize: 10)),
                            ),
                            label: Text(emp.fullName, style: const TextStyle(fontSize: 11)),
                            deleteIcon: const Icon(Icons.close, size: 14),
                            onDeleted: () => setDialogState(() => selectedTelecallerIds.remove(emp.employeeId)),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Text('Routing Mode: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Round-Robin', style: TextStyle(fontSize: 11)),
                            selected: assignmentMode == 'ROUND_ROBIN',
                            onSelected: (val) => setDialogState(() => assignmentMode = 'ROUND_ROBIN'),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Specific (First Person)', style: TextStyle(fontSize: 11)),
                            selected: assignmentMode == 'SPECIFIC',
                            onSelected: (val) => setDialogState(() => assignmentMode = 'SPECIFIC'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),

                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder()),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) return;
                  Navigator.pop(dialogCtx);
                  context.read<CrmHeadersBloc>().add(
                    CrmHeadersCampaignUpdated(camp.id, {
                      'name': name,
                      'adId': adIdCtrl.text.trim().isEmpty ? null : adIdCtrl.text.trim(),
                      'platform': platform,
                      'description': descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                      'assignedTelecallerIds': selectedTelecallerIds,
                      'assignmentMode': assignmentMode,
                    }),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDeleteColumn(BuildContext context, CrmColumnConfig col) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Header?'),
        content: Text('Are you sure you want to delete header "${col.label}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<CrmHeadersBloc>().add(CrmHeadersColumnDeleted(col.id));
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteCampaign(BuildContext context, CrmCampaign camp) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Campaign?'),
        content: Text('Are you sure you want to delete campaign "${camp.name}"? Leads and webhook configurations under this campaign will be archived.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<CrmHeadersBloc>().add(CrmHeadersCampaignDeleted(camp.id));
            },
            child: const Text('Delete Campaign'),
          ),
        ],
      ),
    );
  }
}

/// Live campaign-wise view: who holds how many leads (+ Waiting List).
class _CampaignAllocationPanel extends StatefulWidget {
  const _CampaignAllocationPanel({
    required this.campaign,
    required this.isDark,
    required this.cardBg,
    required this.borderColor,
    required this.textMuted,
  });

  final CrmCampaign campaign;
  final bool isDark;
  final Color cardBg;
  final Color borderColor;
  final Color textMuted;

  @override
  State<_CampaignAllocationPanel> createState() => _CampaignAllocationPanelState();
}

class _CampaignAllocationPanelState extends State<_CampaignAllocationPanel> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _stats;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _CampaignAllocationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.campaign.id != widget.campaign.id ||
        oldWidget.campaign.assignedTelecallerIds.join(',') !=
            widget.campaign.assignedTelecallerIds.join(',')) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stats = await context.read<CrmRepository>().getCampaignAllocation(widget.campaign.id);
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.campaign.assignmentMode == 'SPECIFIC' ? 'Specific' : 'Round-Robin';
    final assigneeCount = widget.campaign.assignedTelecallerIds.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF181614) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: widget.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.pie_chart_outline_rounded, size: 16, color: Color(0xFF2563EB)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  assigneeCount > 0
                      ? 'Lead allocation · $assigneeCount assignee(s) · $mode'
                      : 'Lead allocation · no campaign assignees (global waiting-list pool)',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Refresh allocation',
                icon: const Icon(Icons.refresh_rounded, size: 18),
                onPressed: _loading ? null : _load,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              assigneeCount == 0
                  ? 'No assignees → uses punched-in telecaller Waiting List pool.'
                  : assigneeCount == 1
                      ? '1 assignee → all leads go to them (no Waiting List for this campaign).'
                      : '$assigneeCount assignees → round-robin among them only. If none free/punched-in, leads wait on Waiting List.',
              style: TextStyle(fontSize: 11, color: widget.textMuted),
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else if (_error != null)
            Text('Could not load allocation: $_error', style: const TextStyle(fontSize: 12, color: Colors.redAccent))
          else ...[
            Text(
              'Active ${_stats?['activeLeads'] ?? _stats?['totalLeads'] ?? 0}'
              ' · Bin ${_stats?['binCount'] ?? 0}'
              ' · Total ${_stats?['totalLeads'] ?? 0}'
              '${(_stats?['unallocatedCount'] ?? 0) > 0 ? ' · ${_stats!['unallocatedCount']} on Waiting List' : ''}',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: widget.textMuted),
            ),
            const SizedBox(height: 8),
            ...(() {
              final raw = _stats?['assignees'];
              if (raw is! List || raw.isEmpty) {
                return [
                  Text(
                    'No allocated leads yet for this campaign.',
                    style: TextStyle(fontSize: 12, color: widget.textMuted),
                  ),
                ];
              }
              return raw.map((row) {
                final m = Map<String, dynamic>.from(row as Map);
                final name = m['fullName']?.toString() ?? 'Unknown';
                final desig = m['designation']?.toString();
                final count = int.tryParse('${m['leadCount'] ?? 0}') ?? 0;
                final isAssignee = m['isCampaignAssignee'] == true;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: const Color(0xFF2563EB).withValues(alpha: 0.15),
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            Text(
                              [
                                if (desig != null && desig.isNotEmpty) desig,
                                if (isAssignee) 'campaign assignee',
                              ].join(' · '),
                              style: TextStyle(fontSize: 10.5, color: widget.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '$count lead${count == 1 ? '' : 's'}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF2563EB)),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList();
            })(),
          ],
        ],
      ),
    );
  }
}
