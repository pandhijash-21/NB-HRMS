import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/network/dio_client.dart';

class AdminLoginLogEntry extends Equatable {
  const AdminLoginLogEntry({
    required this.id,
    required this.displayName,
    required this.roleName,
    required this.loggedAt,
    this.username,
    this.ipAddress,
    this.location,
    this.deviceId,
    this.hardwareDeviceId,
    this.platform,
    this.matchedEmployeeName,
    this.matchedEmployeeCode,
    this.matchedEmployees = const [],
  });

  final String id;
  final String displayName;
  final String? username;
  final String roleName;
  final DateTime? loggedAt;
  final String? ipAddress;
  final String? location;
  final String? deviceId;
  final String? hardwareDeviceId;
  final String? platform;
  final String? matchedEmployeeName;
  final String? matchedEmployeeCode;
  final List<Map<String, dynamic>> matchedEmployees;

  factory AdminLoginLogEntry.fromJson(Map<String, dynamic> json) {
    final rawMatches = json['matchedEmployees'];
    return AdminLoginLogEntry(
      id: json['id']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? 'Admin',
      username: json['username']?.toString(),
      roleName: json['roleName']?.toString() ?? '',
      loggedAt: DateTime.tryParse(json['loggedAt']?.toString() ?? ''),
      ipAddress: json['ipAddress']?.toString(),
      location: json['location']?.toString(),
      deviceId: json['deviceId']?.toString(),
      hardwareDeviceId: json['hardwareDeviceId']?.toString(),
      platform: json['platform']?.toString(),
      matchedEmployeeName: json['matchedEmployeeName']?.toString(),
      matchedEmployeeCode: json['matchedEmployeeCode']?.toString(),
      matchedEmployees: rawMatches is List
          ? rawMatches.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const [],
    );
  }

  @override
  List<Object?> get props => [id, displayName, loggedAt, deviceId, matchedEmployeeCode];
}

abstract class AdminLoginLogsEvent extends Equatable {
  const AdminLoginLogsEvent();

  @override
  List<Object?> get props => [];
}

class AdminLoginLogsLoadRequested extends AdminLoginLogsEvent {
  const AdminLoginLogsLoadRequested({this.search = '', this.page = 1});
  final String search;
  final int page;

  @override
  List<Object?> get props => [search, page];
}

class AdminLoginLogsState extends Equatable {
  const AdminLoginLogsState({
    this.status = LoadStatus.initial,
    this.logs = const [],
    this.search = '',
    this.page = 1,
    this.pages = 1,
    this.total = 0,
    this.errorMessage,
  });

  final LoadStatus status;
  final List<AdminLoginLogEntry> logs;
  final String search;
  final int page;
  final int pages;
  final int total;
  final String? errorMessage;

  AdminLoginLogsState copyWith({
    LoadStatus? status,
    List<AdminLoginLogEntry>? logs,
    String? search,
    int? page,
    int? pages,
    int? total,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AdminLoginLogsState(
      status: status ?? this.status,
      logs: logs ?? this.logs,
      search: search ?? this.search,
      page: page ?? this.page,
      pages: pages ?? this.pages,
      total: total ?? this.total,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [status, logs, search, page, pages, total, errorMessage];
}

class AdminLoginLogsBloc extends Bloc<AdminLoginLogsEvent, AdminLoginLogsState> {
  AdminLoginLogsBloc({required DioClient dio})
      : _dio = dio,
        super(const AdminLoginLogsState()) {
    on<AdminLoginLogsLoadRequested>(_onLoad);
  }

  final DioClient _dio;

  Future<void> _onLoad(
    AdminLoginLogsLoadRequested event,
    Emitter<AdminLoginLogsState> emit,
  ) async {
    emit(state.copyWith(status: LoadStatus.loading, search: event.search, page: event.page, clearError: true));
    try {
      final data = await _dio.getEnvelope<Map<String, dynamic>>(
        'admin/login-logs',
        queryParameters: {
          'page': event.page,
          'limit': 40,
          if (event.search.trim().isNotEmpty) 'search': event.search.trim(),
        },
        parse: (raw) => Map<String, dynamic>.from(raw as Map),
      );
      final logs = (data['logs'] as List<dynamic>? ?? [])
          .map((e) => AdminLoginLogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      final pagination = data['pagination'] is Map ? Map<String, dynamic>.from(data['pagination'] as Map) : const {};
      emit(state.copyWith(
        status: LoadStatus.success,
        logs: logs,
        page: (pagination['page'] as num?)?.toInt() ?? event.page,
        pages: (pagination['pages'] as num?)?.toInt() ?? 1,
        total: (pagination['total'] as num?)?.toInt() ?? logs.length,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: LoadStatus.failure,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      ));
    }
  }
}
