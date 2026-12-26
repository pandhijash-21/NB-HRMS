import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_event_bus.dart';

const masterDataModules = {
  'organizations',
  'institutes',
  'designations',
  'roles',
  'lookups',
  'users',
};

class MasterDataEpochNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Bumped whenever shared master data changes so dropdowns refetch without a page refresh.
final masterDataEpochProvider =
    NotifierProvider<MasterDataEpochNotifier, int>(MasterDataEpochNotifier.new);

bool isMasterDataEvent(ErpRealtimeEvent event) =>
    masterDataModules.contains(event.module);

/// Keeps Riverpod master lists in sync with repository mutations.
class MasterDataSyncHost extends ConsumerStatefulWidget {
  const MasterDataSyncHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MasterDataSyncHost> createState() => _MasterDataSyncHostState();
}

class _MasterDataSyncHostState extends ConsumerState<MasterDataSyncHost> {
  StreamSubscription<ErpRealtimeEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = AppEventBus.instance.on<ErpRealtimeEvent>().listen((event) {
      if (!isMasterDataEvent(event)) return;
      ref.read(masterDataEpochProvider.notifier).bump();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
