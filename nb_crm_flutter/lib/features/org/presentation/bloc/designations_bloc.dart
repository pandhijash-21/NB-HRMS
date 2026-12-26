import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/realtime/app_event_bus.dart';
import '../../data/org_repository.dart';
import '../../domain/org_models.dart';

abstract class DesignationsEvent extends Equatable {
  const DesignationsEvent();

  @override
  List<Object?> get props => [];
}

class DesignationsLoadRequested extends DesignationsEvent {
  const DesignationsLoadRequested();
}

class DesignationCreated extends DesignationsEvent {
  const DesignationCreated(this.name);
  final String name;

  @override
  List<Object?> get props => [name];
}

class DesignationToggled extends DesignationsEvent {
  const DesignationToggled({required this.id, required this.isActive});
  final String id;
  final bool isActive;

  @override
  List<Object?> get props => [id, isActive];
}

class DesignationDeleted extends DesignationsEvent {
  const DesignationDeleted(this.id);
  final String id;

  @override
  List<Object?> get props => [id];
}

class DesignationsState extends Equatable {
  const DesignationsState({
    this.status = LoadStatus.initial,
    this.designations = const [],
    this.isActing = false,
    this.errorMessage,
    this.actionMessage,
  });

  final LoadStatus status;
  final List<Designation> designations;
  final bool isActing;
  final String? errorMessage;
  final String? actionMessage;

  DesignationsState copyWith({
    LoadStatus? status,
    List<Designation>? designations,
    bool? isActing,
    String? errorMessage,
    String? actionMessage,
  }) {
    return DesignationsState(
      status: status ?? this.status,
      designations: designations ?? this.designations,
      isActing: isActing ?? this.isActing,
      errorMessage: errorMessage,
      actionMessage: actionMessage,
    );
  }

  @override
  List<Object?> get props => [
        status,
        designations,
        isActing,
        errorMessage,
        actionMessage,
      ];
}

class DesignationsBloc extends Bloc<DesignationsEvent, DesignationsState> {
  DesignationsBloc({required OrgRepository orgRepository})
      : _orgRepository = orgRepository,
        super(const DesignationsState()) {
    on<DesignationsLoadRequested>(_onLoadRequested);
    on<DesignationCreated>(_onCreated);
    on<DesignationToggled>(_onToggled);
    on<DesignationDeleted>(_onDeleted);
    _sub = AppEventBus.instance.on<ErpRealtimeEvent>().listen((event) {
      if (event.module == 'designations' || event.module == 'roles') {
        add(const DesignationsLoadRequested());
      }
    });
  }

  final OrgRepository _orgRepository;
  StreamSubscription<ErpRealtimeEvent>? _sub;

  Future<List<Designation>> _fetch() {
    return _orgRepository.listDesignations(isAlias: false, includeInactive: true);
  }

  Future<void> _onLoadRequested(
    DesignationsLoadRequested event,
    Emitter<DesignationsState> emit,
  ) async {
    if (state.designations.isEmpty) {
      emit(state.copyWith(status: LoadStatus.loading, errorMessage: null));
    }
    try {
      final list = await _fetch();
      emit(state.copyWith(status: LoadStatus.success, designations: list));
    } catch (e) {
      emit(state.copyWith(
        status: state.designations.isEmpty ? LoadStatus.failure : LoadStatus.success,
        errorMessage: e.toString(),
      ));
    }
  }

  Future<void> _onCreated(
    DesignationCreated event,
    Emitter<DesignationsState> emit,
  ) async {
    emit(state.copyWith(isActing: true, errorMessage: null, actionMessage: null));
    try {
      final created = await _orgRepository.createDesignation(name: event.name.trim());
      final list = await _fetch();
      emit(state.copyWith(
        isActing: false,
        status: LoadStatus.success,
        designations: list.any((d) => d.id == created.id) ? list : [created, ...list],
        actionMessage: 'Designation added',
      ));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onToggled(
    DesignationToggled event,
    Emitter<DesignationsState> emit,
  ) async {
    emit(state.copyWith(isActing: true, errorMessage: null, actionMessage: null));
    try {
      await _orgRepository.updateDesignation(event.id, isActive: event.isActive);
      final list = await _fetch();
      emit(state.copyWith(
        isActing: false,
        status: LoadStatus.success,
        designations: list,
      ));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onDeleted(
    DesignationDeleted event,
    Emitter<DesignationsState> emit,
  ) async {
    emit(state.copyWith(isActing: true, errorMessage: null, actionMessage: null));
    try {
      await _orgRepository.deleteDesignation(event.id);
      final list = await _fetch();
      emit(state.copyWith(
        isActing: false,
        status: LoadStatus.success,
        designations: list,
        actionMessage: 'Designation deleted / deactivated',
      ));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  @override
  Future<void> close() {
    _sub?.cancel();
    return super.close();
  }
}
