import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/realtime/master_data_sync.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/org_repository.dart';
import '../domain/org_models.dart';

final orgRepositoryProvider = Provider<OrgRepository>((ref) {
  return OrgRepository(dioClient: ref.watch(dioClientProvider));
});

final institutesListProvider =
    FutureProvider.autoDispose<List<Institute>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).listInstitutes(includeInactive: true);
});

final organizationsListProvider =
    FutureProvider.autoDispose<List<Organization>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).listOrganizations(includeInactive: true);
});

final activeOrganizationsProvider =
    FutureProvider.autoDispose<List<Organization>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).listActiveOrganizations();
});

final instituteMembersProvider = FutureProvider.autoDispose
    .family<InstituteMembersPayload, String>((ref, instituteId) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).getInstituteMembers(instituteId);
});

final jobDesignationsProvider =
    FutureProvider.autoDispose<List<Designation>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref
      .watch(orgRepositoryProvider)
      .listDesignations(isAlias: false, includeInactive: true);
});

final positionDesignationsProvider =
    FutureProvider.autoDispose<List<Designation>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref
      .watch(orgRepositoryProvider)
      .listDesignations(isAlias: true, includeInactive: true);
});

final positionsListProvider =
    FutureProvider.autoDispose<List<Position>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).listPositions();
});

final positionSlotsProvider =
    FutureProvider.autoDispose<List<PositionSlot>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).listPositionSlots();
});

final pickerInstitutesProvider =
    FutureProvider.autoDispose<List<Institute>>((ref) async {
  ref.watch(masterDataEpochProvider);
  return ref.watch(orgRepositoryProvider).listActiveInstitutes();
});

final activeInstitutesProvider =
    FutureProvider.autoDispose<List<Institute>>((ref) async {
  ref.watch(masterDataEpochProvider);
  final all = await ref.watch(orgRepositoryProvider).listInstitutes();
  return all.where((i) => i.isActive).toList();
});
