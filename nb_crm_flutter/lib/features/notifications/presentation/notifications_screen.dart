import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/dio_client.dart';
import '../../auth/domain/permissions.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../../collaboration/presentation/app_notifications.dart';
import '../../../core/push/os_permission_ux.dart';
import '../data/notifications_repository.dart';
import 'notification_prefs_sheet.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late final NotificationsRepository _repo;
  List<AppUserNotification> _items = const [];
  bool _loading = true;
  String? _error;

  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final dio = context.read<DioClient>();
    _repo = NotificationsRepository(dioClient: dio);
    unawaited(_load());
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _repo.list();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
      // Keep bell panel in sync with server announcements.
      ref.read(appNotificationsProvider.notifier).mergeServerNotifications([
        for (final n in list)
          AppNotice(
            id: n.id,
            kind: n.kind,
            title: n.title,
            body: n.body,
            at: n.createdAt,
            path: n.path,
            read: n.isRead,
          ),
      ]);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _markAllRead() async {
    try {
      await _repo.markAllRead();
      await ref.read(appNotificationsProvider.notifier).markAllRead();
      await _load();
    } catch (_) {}
  }

  Future<void> _sendBroadcast() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.length < 2 || body.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a title and message')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final result = await _repo.broadcast(title: title, body: body);
      if (!mounted) return;
      _titleCtrl.clear();
      _bodyCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sent to ${result.sent} employees')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  bool _canBroadcast(AuthState auth) {
    final role = auth.user?.role;
    return Permissions.isAdmin(role) ||
        (auth.user?.companyAdminGranted == true);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final canSend = _canBroadcast(auth);
    final theme = Theme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 720;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Push preferences',
            onPressed: () async {
              await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (ctx) => Padding(
                  padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
                  child: const SizedBox(
                    height: 560,
                    child: NotificationPrefsSheet(),
                  ),
                ),
              );
            },
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: 'Mark all read',
            onPressed: _items.isEmpty ? null : _markAllRead,
            icon: const Icon(Icons.done_all),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: narrow ? 16 : 24,
            vertical: 16,
          ),
          children: [
            const OsNotifyPermissionBanner(),
            const SizedBox(height: 8),
            if (canSend) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Notify all employees',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Sends to everyone in your company. Appears in their notification panel and this screen.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _titleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          border: OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _bodyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Message',
                          border: OutlineInputBorder(),
                          alignLabelWithHint: true,
                        ),
                        minLines: 3,
                        maxLines: 6,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _sending ? null : _sendBroadcast,
                        icon: _sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.campaign_outlined),
                        label: Text(_sending ? 'Sending…' : 'Send to all employees'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              'Inbox',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              )
            else if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: Text('No notifications yet')),
              )
            else
              ..._items.map((n) => _buildNotificationCard(theme, n)),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic>? _parseRichPayload(String? rawPath) {
    if (rawPath == null || !rawPath.contains('__rich=')) return null;
    try {
      final uri = Uri.tryParse(rawPath);
      final rawRich = uri?.queryParameters['__rich'];
      if (rawRich == null || rawRich.isEmpty) return null;
      final decoded = jsonDecode(rawRich);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  String? _cleanRoutePath(String? rawPath, Map<String, dynamic>? rich) {
    final ctaPath = rich?['ctaPath']?.toString().trim();
    if (ctaPath != null && ctaPath.isNotEmpty) return ctaPath;
    if (rawPath == null || rawPath.isEmpty) return null;
    final uri = Uri.tryParse(rawPath);
    if (uri == null) return rawPath;
    if (!uri.queryParameters.containsKey('__rich')) return rawPath;
    final nextParams = Map<String, String>.from(uri.queryParameters)..remove('__rich');
    return uri.replace(queryParameters: nextParams.isEmpty ? null : nextParams).toString();
  }

  Widget _buildNotificationCard(ThemeData theme, AppUserNotification n) {
    const gold = Color(0xFFC5A36A);
    final rich = _parseRichPayload(n.path);
    final displayType = (rich?['displayType'] ?? '').toString().toLowerCase();
    final badge = rich?['badge']?.toString().trim();
    final bannerImageUrl = rich?['bannerImageUrl']?.toString().trim();
    final ctaLabel = rich?['ctaLabel']?.toString().trim();
    final slides = (rich?['slides'] is List ? rich!['slides'] as List : const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final isAlert = n.kind == 'announce_alert' || displayType == 'alert';

    Future<void> handleOpen([String? overridePath]) async {
      if (!n.isRead) {
        try {
          await _repo.markRead(n.id);
        } catch (_) {}
      }
      if (!mounted) return;
      final target = (overridePath ?? _cleanRoutePath(n.path, rich))?.trim();
      if (target != null && target.isNotEmpty && target != '/notifications') {
        context.go(target);
      } else {
        await _load();
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isAlert
              ? Colors.redAccent.withValues(alpha: 0.6)
              : (!n.isRead ? gold.withValues(alpha: 0.55) : theme.dividerColor),
          width: isAlert ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: () => handleOpen(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (bannerImageUrl != null && bannerImageUrl.isNotEmpty)
              Image.network(
                bannerImageUrl,
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      isAlert
                          ? CircleAvatar(
                              backgroundColor: Colors.redAccent.withValues(alpha: 0.16),
                              child: const Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
                            )
                          : Container(
                              width: 40,
                              height: 40,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF141416),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: n.isRead ? theme.dividerColor : gold.withValues(alpha: 0.7),
                                ),
                              ),
                              child: Image.asset(
                                'assets/images/nb-logo.png',
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Icon(
                                  n.kind.startsWith('announce')
                                      ? Icons.campaign_outlined
                                      : Icons.notifications_outlined,
                                  color: gold,
                                  size: 20,
                                ),
                              ),
                            ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (badge != null && badge.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                margin: const EdgeInsets.only(bottom: 4),
                                decoration: BoxDecoration(
                                  color: gold.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: Image.asset(
                                        'assets/images/nb-logo.png',
                                        width: 14,
                                        height: 14,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      badge,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: gold,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            Text(
                              n.title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: n.isRead ? FontWeight.w600 : FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(n.body),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (slides.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 220,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: slides.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (_, idx) {
                          final s = slides[idx];
                          final sImg = s['imageUrl']?.toString().trim() ?? '';
                          final sTitle = s['title']?.toString() ?? '';
                          final sBody = s['body']?.toString() ?? '';
                          final sCtaLabel = s['ctaLabel']?.toString().trim() ?? '';
                          final sCtaPath = s['ctaPath']?.toString().trim() ?? '';
                          return Container(
                            width: 240,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: theme.dividerColor),
                              color: theme.colorScheme.surfaceContainerLowest,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (sImg.isNotEmpty)
                                  Image.network(
                                    sImg,
                                    height: 105,
                                    width: double.infinity,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (sTitle.isNotEmpty)
                                          Text(
                                            sTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                          ),
                                        if (sBody.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 3),
                                            child: Text(
                                              sBody,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          ),
                                        const Spacer(),
                                        if (sCtaLabel.isNotEmpty && sCtaPath.isNotEmpty)
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.zero,
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            onPressed: () => handleOpen(sCtaPath),
                                            child: Text('$sCtaLabel →', style: const TextStyle(fontSize: 12)),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        _fmt(n.createdAt),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                      const Spacer(),
                      if (ctaLabel != null && ctaLabel.isNotEmpty)
                        TextButton(
                          onPressed: () => handleOpen(),
                          child: Text('$ctaLabel →'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fmt(DateTime at) {
    final local = at.toLocal();
    final d =
        '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
    final t =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return '$d · $t';
  }
}
