import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/project_repository.dart';
import '../../domain/structure_models.dart';
import '../bloc/erp_structure_bloc.dart';

class ProjectStructureScreen extends StatelessWidget {
  const ProjectStructureScreen({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ErpStructureBloc>(
      create: (ctx) => ErpStructureBloc(
        projectRepository: ctx.read<ProjectRepository>(),
      )..add(ErpStructureTowersRequested(projectId)),
      child: _ProjectStructureView(projectId: projectId),
    );
  }
}

class _ProjectStructureView extends StatelessWidget {
  const _ProjectStructureView({required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final canWrite = Permissions.canWriteProjects(auth.permissions, auth.user?.role);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return BlocConsumer<ErpStructureBloc, ErpStructureState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!)),
          );
        }
        if (state.actionMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.actionMessage!)),
          );
        }
      },
      builder: (context, state) {
        return Scaffold(
          backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
          appBar: AppBar(
            backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
            elevation: 0,
            title: Text(
              state.project?.name ?? 'Project Structure',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            leading: const AppBackButton(fallbackLocation: '/erp/projects'),
            actions: [
              HeaderActionButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded),
                label: 'Refresh',
                onPressed: () {
                  context
                      .read<ErpStructureBloc>()
                      .add(ErpStructureTowersRequested(projectId));
                },
              ),
            ],
          ),
          floatingActionButton: canWrite
              ? FloatingActionButton.extended(
                  onPressed: () => context.go('/erp/structure/$projectId/towers/new'),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Tower'),
                )
              : null,
          body: () {
            if (state.status == LoadStatus.loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.status == LoadStatus.failure && state.towers.isEmpty) {
              return Center(child: Text(state.errorMessage ?? 'Failed to load towers'));
            }
            if (state.towers.isEmpty) {
              return const Center(
                child: Text('No towers yet. Tap Add Tower to start the project structure.'),
              );
            }
            return RepaintBoundary(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                itemCount: state.towers.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) => _TowerCard(
                  tower: state.towers[i],
                  canWrite: canWrite,
                  projectId: projectId,
                ),
              ),
            );
          }(),
        );
      },
    );
  }
}

class _TowerCard extends StatelessWidget {
  const _TowerCard({
    required this.tower,
    required this.canWrite,
    required this.projectId,
  });

  final ErpProjectTower tower;
  final bool canWrite;
  final String projectId;

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete tower?'),
        content: Text(
          tower.duplexCount > 0
              ? 'This will delete ${tower.name} and all ${tower.sellableUnitsCount} units (${tower.physicalUnitsCount} physical units) in it.'
              : 'This will delete ${tower.name} and all ${tower.unitCount} units in it.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (context.mounted) {
      context.read<ErpStructureBloc>().add(
            ErpStructureTowerDeleted(projectId: projectId, towerId: tower.id),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark
                ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                : const Color(0xFFCFD8DC),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: const Color(0xFF2563eb).withValues(alpha: 0.12),
                  child: Text(
                    tower.name.isNotEmpty ? tower.name[0].toUpperCase() : 'T',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2563eb),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            tower.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: isDark ? Colors.white : const Color(0xFF212F3D),
                            ),
                          ),
                          if (tower.duplexCount > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563eb).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${tower.sellableUnitsCount} Units (${tower.duplexCount} Duplex)',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF2563eb),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (tower.phase != null && tower.phase!.isNotEmpty) tower.phase,
                          tower.duplexCount > 0
                              ? '${tower.sellableUnitsCount} units (${tower.physicalUnitsCount} physical units • ${tower.floorCount} floors × ${tower.flatsPerFloor} flats)'
                              : '${tower.floorCount} floors × ${tower.flatsPerFloor} flats = ${tower.plannedUnits} units',
                          tower.hasGround ? 'GF flats (from 0)' : 'GF parking (from 1)',
                          if (tower.basementCount > 0)
                            tower.basementCount == 1
                                ? 'basement -1'
                                : 'basements -1…-${tower.basementCount}',
                          tower.statusCode,
                        ].whereType<String>().join(' • '),
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                        ),
                      ),
                    ],
                  ),
                ),
                if (canWrite)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Manage Tower',
                        onPressed: () => context.go(
                          '/erp/structure/$projectId/towers/${tower.id}/units',
                        ),
                        icon: const Icon(Icons.grid_view_rounded),
                        color: const Color(0xFF2563eb),
                      ),
                      IconButton(
                        tooltip: 'Edit Tower',
                        onPressed: () =>
                            context.go('/erp/structure/$projectId/towers/${tower.id}'),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: 'Delete Tower',
                        onPressed: () => _delete(context),
                        icon: const Icon(Icons.delete_outline),
                        color: const Color(0xFFEF4444),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
