import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/bloc/load_status.dart';
import '../../data/rbac_repository.dart';
import '../../domain/rbac_models.dart';

abstract class AdminEmployeePermissionEvent extends Equatable {
  const AdminEmployeePermissionEvent();

  @override
  List<Object?> get props => [];
}

class EmployeePermissionLoadRequested extends AdminEmployeePermissionEvent {
  const EmployeePermissionLoadRequested(this.userId);
  final String userId;

  @override
  List<Object?> get props => [userId];
}

class EmployeePermissionPatched extends AdminEmployeePermissionEvent {
  const EmployeePermissionPatched({
    required this.userId,
    required this.moduleKey,
    required this.data,
  });

  final String userId;
  final String moduleKey;
  final Map<String, dynamic> data;

  @override
  List<Object?> get props => [userId, moduleKey, data];
}

class EmployeePermissionResetRequested extends AdminEmployeePermissionEvent {
  const EmployeePermissionResetRequested(this.userId);
  final String userId;

  @override
  List<Object?> get props => [userId];
}

class AdminEmployeePermissionState extends Equatable {
  const AdminEmployeePermissionState({
    this.status = LoadStatus.initial,
    this.catalog,
    this.matrix,
    this.isActing = false,
    this.errorMessage,
    this.actionMessage,
  });

  final LoadStatus status;
  final PermissionCatalogTree? catalog;
  final UserPermissionMatrix? matrix;
  final bool isActing;
  final String? errorMessage;
  final String? actionMessage;

  AdminEmployeePermissionState copyWith({
    LoadStatus? status,
    PermissionCatalogTree? catalog,
    UserPermissionMatrix? matrix,
    bool? isActing,
    String? errorMessage,
    String? actionMessage,
  }) {
    return AdminEmployeePermissionState(
      status: status ?? this.status,
      catalog: catalog ?? this.catalog,
      matrix: matrix ?? this.matrix,
      isActing: isActing ?? this.isActing,
      errorMessage: errorMessage,
      actionMessage: actionMessage,
    );
  }

  @override
  List<Object?> get props => [
        status,
        catalog,
        matrix,
        isActing,
        errorMessage,
        actionMessage,
      ];
}

class AdminEmployeePermissionBloc
    extends Bloc<AdminEmployeePermissionEvent, AdminEmployeePermissionState> {
  AdminEmployeePermissionBloc({required RbacRepository rbacRepository})
      : _rbacRepository = rbacRepository,
        super(const AdminEmployeePermissionState()) {
    on<EmployeePermissionLoadRequested>(_onLoadRequested);
    on<EmployeePermissionPatched>(_onPatched);
    on<EmployeePermissionResetRequested>(_onReset);
  }

  final RbacRepository _rbacRepository;

  Future<void> _onLoadRequested(
    EmployeePermissionLoadRequested event,
    Emitter<AdminEmployeePermissionState> emit,
  ) async {
    emit(state.copyWith(status: LoadStatus.loading, errorMessage: null));
    try {
      final results = await Future.wait([
        _rbacRepository.getPermissionCatalog(),
        _rbacRepository.getUserPermissions(event.userId),
      ]);
      emit(state.copyWith(
        status: LoadStatus.success,
        catalog: results[0] as PermissionCatalogTree,
        matrix: results[1] as UserPermissionMatrix,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: LoadStatus.failure,
        errorMessage: e.toString(),
      ));
    }
  }

  Future<void> _onPatched(
    EmployeePermissionPatched event,
    Emitter<AdminEmployeePermissionState> emit,
  ) async {
    try {
      final updated = await _rbacRepository.patchUserPermission(
        event.userId,
        event.moduleKey,
        event.data,
      );
      emit(state.copyWith(
        status: LoadStatus.success,
        matrix: updated,
      ));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onReset(
    EmployeePermissionResetRequested event,
    Emitter<AdminEmployeePermissionState> emit,
  ) async {
    emit(state.copyWith(isActing: true, errorMessage: null, actionMessage: null));
    try {
      final updated = await _rbacRepository.resetUserPermissions(event.userId);
      emit(state.copyWith(
        isActing: false,
        matrix: updated,
        actionMessage: 'Employee overrides reset to role defaults.',
      ));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }
}
