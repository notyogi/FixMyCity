import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/auth_service.dart';
import '../services/api_service.dart';
import '../models/report_model.dart';
import '../providers/notifications_provider.dart';
import '../providers/my_reports_provider.dart';
import 'login_screen.dart';
import 'report_submission_screen.dart';
import 'my_reports_screen.dart';
import 'report_detail_screen.dart';
import '../db/sqlite_helper.dart';
import '../services/sync_service.dart';
import 'pending_reports_screen.dart';
import 'notifications_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  int _pendingCount = 0;
  final SyncService _syncService = SyncService();

  List<ReportModel> _reports = [];
  bool _isLoadingReports = true;
  String? _reportsError;
  String _selectedStatusFilter = 'All'; // 'All', 'Active', 'In Progress', 'Resolved'

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAllData();
    _syncService.isSyncingNotifier.addListener(_refreshPendingCount);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(notificationsProvider.notifier).init();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAllData();
      ref.read(notificationsProvider.notifier).onResume();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      ref.read(notificationsProvider.notifier).onPause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncService.isSyncingNotifier.removeListener(_refreshPendingCount);
    super.dispose();
  }

  Future<void> _refreshAllData() async {
    await Future.wait([
      _refreshPendingCount(),
      _fetchReports(),
    ]);
  }

  Future<void> _refreshPendingCount() async {
    try {
      final count = await SQLiteHelper.instance.getPendingReportsCount();
      if (mounted) {
        setState(() => _pendingCount = count);
      }
    } catch (_) {}
  }

  Future<void> _fetchReports() async {
    if (!mounted) return;
    setState(() {
      _isLoadingReports = true;
      _reportsError = null;
    });

    try {
      final reports = await ApiService().fetchReports(limit: 100);
      if (mounted) {
        setState(() {
          _reports = reports;
          _isLoadingReports = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _reportsError = e.toString();
          _isLoadingReports = false;
        });
      }
    }
  }

  int get _activeCount =>
      _reports.where((r) => r.normalizedStatus == 'Active').length;

  int get _inProgressCount =>
      _reports.where((r) => r.normalizedStatus == 'In Progress').length;

  int get _resolvedCount =>
      _reports.where((r) => r.normalizedStatus == 'Resolved').length;

  List<ReportModel> get _filteredReports {
    if (_selectedStatusFilter == 'All') return _reports;
    return _reports
        .where((r) => r.normalizedStatus.toLowerCase() == _selectedStatusFilter.toLowerCase())
        .toList();
  }

  void _onStatusCardTapped(String statusKey) {
    setState(() {
      if (_selectedStatusFilter.toLowerCase() == statusKey.toLowerCase()) {
        _selectedStatusFilter = 'All';
      } else {
        _selectedStatusFilter = statusKey;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final displayedReports = _filteredReports;
    final subtleTextColor = isDark ? Colors.grey.shade400 : const Color(0xFF64748B);
    final cardBorderColor = isDark
        ? theme.dividerColor.withValues(alpha: 0.25)
        : const Color(0xFFE2E8F0);
    final cardBgColor = isDark ? theme.cardColor : Colors.white;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 32,
                height: 32,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'FixMyCity',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 20,
                letterSpacing: -0.4,
              ),
            ),
          ],
        ),
        actions: [
          Consumer(
            builder: (context, ref, child) {
              final unreadCount = ref.watch(
                notificationsProvider.select((s) => s.unreadCount),
              );
              final badgeLabel = unreadCount > 9 ? '9+' : '$unreadCount';
              return Semantics(
                label: unreadCount > 0
                    ? 'Notifications, $unreadCount unread'
                    : 'Notifications',
                button: true,
                child: IconButton(
                  icon: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text(badgeLabel),
                    backgroundColor: const Color(0xFFE11D48),
                    child: Icon(
                      Icons.notifications_outlined,
                      color: isDark ? Colors.grey.shade300 : const Color(0xFF475569),
                    ),
                  ),
                  tooltip: unreadCount > 0
                      ? 'Notifications ($badgeLabel unread)'
                      : 'Notifications',
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                    _refreshAllData();
                  },
                ),
              );
            },
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: _pendingCount > 0,
              label: Text('$_pendingCount'),
              backgroundColor: const Color(0xFFD97706),
              child: Icon(
                Icons.cloud_queue_rounded,
                color: isDark ? Colors.grey.shade300 : const Color(0xFF475569),
              ),
            ),
            tooltip: 'Offline Queue ($_pendingCount pending)',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PendingReportsScreen()),
              );
              _refreshAllData();
            },
          ),
          IconButton(
            icon: Icon(
              Icons.logout_rounded,
              color: isDark ? Colors.grey.shade300 : const Color(0xFF475569),
            ),
            tooltip: 'Log Out',
            onPressed: () async {
              try {
                ref.read(notificationsProvider.notifier).clearOnLogout();
                ref.read(myReportsProvider.notifier).clearOnLogout();
                await AuthService().signOut();
              } catch (_) {}
              if (context.mounted) {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }
            },
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAllData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Soft Minimal Hero Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22.0),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? [
                            const Color(0xFF134E4A).withValues(alpha: 0.75),
                            const Color(0xFF0F3D39).withValues(alpha: 0.85),
                          ]
                        : const [
                            Color(0xFFEAF5F3),
                            Color(0xFFD8EEEA),
                          ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: isDark
                        ? theme.colorScheme.primary.withValues(alpha: 0.3)
                        : const Color(0xFFC5E4DF),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spotted an Issue?',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: isDark ? Colors.white : const Color(0xFF0F3F3B),
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Report potholes, broken streetlights, or water leaks directly to city municipal teams.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.82)
                            : const Color(0xFF336661),
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ReportSubmissionScreen(),
                          ),
                        );
                        _refreshAllData();
                      },
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: const Text(
                        'File a Report',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Pending Offline Reports Banner
              if (_pendingCount > 0) ...[
                const SizedBox(height: 16),
                InkWell(
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PendingReportsScreen(),
                      ),
                    );
                    _refreshAllData();
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF451A03).withValues(alpha: 0.4)
                          : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFFB45309).withValues(alpha: 0.5)
                            : const Color(0xFFFDE68A),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF78350F).withValues(alpha: 0.6)
                                : const Color(0xFFFEF3C7),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.cloud_off_rounded,
                            color: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$_pendingCount report${_pendingCount > 1 ? 's' : ''} waiting to sync',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Saved locally. Tap to view queue or retry.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: (isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E))
                                      .withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),

              // Quick Stats Row (Softer tones & interactive filter)
              Row(
                children: [
                  _buildStatCard(
                    context,
                    title: 'Active',
                    count: _isLoadingReports ? '—' : '$_activeCount',
                    color: const Color(0xFFD9822B),
                    softBg: isDark
                        ? const Color(0xFFD9822B).withValues(alpha: 0.14)
                        : const Color(0xFFFFF8F0),
                    icon: Icons.pending_actions_rounded,
                    isSelected: _selectedStatusFilter == 'Active',
                    onTap: () => _onStatusCardTapped('Active'),
                  ),
                  const SizedBox(width: 10),
                  _buildStatCard(
                    context,
                    title: 'In Progress',
                    count: _isLoadingReports ? '—' : '$_inProgressCount',
                    color: const Color(0xFF4A8FE7),
                    softBg: isDark
                        ? const Color(0xFF4A8FE7).withValues(alpha: 0.14)
                        : const Color(0xFFF2F7FF),
                    icon: Icons.build_circle_outlined,
                    isSelected: _selectedStatusFilter == 'In Progress',
                    onTap: () => _onStatusCardTapped('In Progress'),
                  ),
                  const SizedBox(width: 10),
                  _buildStatCard(
                    context,
                    title: 'Resolved',
                    count: _isLoadingReports ? '—' : '$_resolvedCount',
                    color: const Color(0xFF2E9E6B),
                    softBg: isDark
                        ? const Color(0xFF2E9E6B).withValues(alpha: 0.14)
                        : const Color(0xFFF1FBF6),
                    icon: Icons.check_circle_outline_rounded,
                    isSelected: _selectedStatusFilter == 'Resolved',
                    onTap: () => _onStatusCardTapped('Resolved'),
                  ),
                ],
              ),
              const SizedBox(height: 26),

              // Navigation Actions Header
              Text(
                'Quick Actions',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 12),

              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _buildActionTile(
                        context,
                        title: 'Community Reports',
                        subtitle: "Other citizens' reports",
                        icon: Icons.groups_rounded,
                        color: const Color(0xFF1A7F76),
                        cardBgColor: cardBgColor,
                        borderColor: cardBorderColor,
                        subtitleColor: subtleTextColor,
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => MyReportsScreen(
                                onlyMyReports: false,
                                title: 'Community Reports',
                                initialFilter: _selectedStatusFilter,
                              ),
                            ),
                          );
                          _refreshAllData();
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildActionTile(
                        context,
                        title: 'My Reports',
                        subtitle: 'Track your submissions',
                        icon: Icons.history_rounded,
                        color: const Color(0xFF5C6BC0),
                        cardBgColor: cardBgColor,
                        borderColor: cardBorderColor,
                        subtitleColor: subtleTextColor,
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => MyReportsScreen(
                                onlyMyReports: true,
                                title: 'My Reports',
                                initialFilter: _selectedStatusFilter,
                              ),
                            ),
                          );
                          _refreshAllData();
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),

              // Recent Community Activity Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Text(
                        'Recent Activity',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_selectedStatusFilter != 'All') ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _selectedStatusFilter,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () => setState(() => _selectedStatusFilter = 'All'),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  TextButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MyReportsScreen(
                            onlyMyReports: false,
                            title: 'Community Reports',
                            initialFilter: _selectedStatusFilter,
                          ),
                        ),
                      );
                      _refreshAllData();
                    },
                    child: const Text('View All'),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Actual Real Reports List
              if (_isLoadingReports) ...[
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 32.0),
                    child: CircularProgressIndicator(),
                  ),
                ),
              ] else if (_reportsError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.error_outline_rounded, color: Colors.red.shade700, size: 36),
                      const SizedBox(height: 8),
                      Text(
                        'Could not load recent reports',
                        style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade900),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _reportsError!,
                        style: TextStyle(fontSize: 12, color: Colors.red.shade700),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        onPressed: _fetchReports,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Retry'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (displayedReports.isEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(28.0),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.dividerColor.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.inbox_outlined, size: 48, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      Text(
                        _selectedStatusFilter == 'All'
                            ? 'No reports submitted yet'
                            : 'No $_selectedStatusFilter reports found',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _selectedStatusFilter == 'All'
                            ? 'Be the first citizen to report an infrastructure issue.'
                            : 'Tap another status card above or tap "File a Report".',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                      ),
                      if (_selectedStatusFilter != 'All') ...[
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () => setState(() => _selectedStatusFilter = 'All'),
                          child: const Text('Show All Reports'),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else ...[
                // List of real active/in-progress/resolved reports
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: displayedReports.length > 8 ? 8 : displayedReports.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final report = displayedReports[index];
                    return _buildRealReportCard(context, theme, report);
                  },
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Report an Issue',
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const ReportSubmissionScreen(),
            ),
          );
          _refreshAllData();
        },
        child: const Icon(Icons.add_a_photo_outlined),
      ),
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required String title,
    required String count,
    required Color color,
    required Color softBg,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
            decoration: BoxDecoration(
              color: isSelected ? color.withValues(alpha: 0.16) : softBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isSelected
                    ? color.withValues(alpha: 0.8)
                    : color.withValues(alpha: 0.18),
                width: isSelected ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(height: 8),
                Text(
                  count,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: color,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected
                        ? color
                        : (isDark ? Colors.grey.shade300 : const Color(0xFF64748B)),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRealReportCard(
    BuildContext context,
    ThemeData theme,
    ReportModel report,
  ) {
    final statusColor = report.statusColor;
    final isDark = theme.brightness == Brightness.dark;
    final cardBorder = isDark
        ? theme.dividerColor.withValues(alpha: 0.25)
        : const Color(0xFFE2E8F0);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? theme.cardColor : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ReportDetailScreen(report: report),
              ),
            );
            _refreshAllData();
          },
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Photo Thumbnail or Category Icon
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 58,
                    height: 58,
                    color: theme.colorScheme.primary.withValues(alpha: 0.08),
                    child: report.imageUrl != null && report.imageUrl!.isNotEmpty
                        ? Image.network(
                            report.imageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => Icon(
                              report.issueType.icon,
                              color: theme.colorScheme.primary,
                              size: 26,
                            ),
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              return Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    value: progress.expectedTotalBytes != null
                                        ? progress.cumulativeBytesLoaded /
                                            progress.expectedTotalBytes!
                                        : null,
                                  ),
                                ),
                              );
                            },
                          )
                        : Icon(
                            report.issueType.icon,
                            color: theme.colorScheme.primary,
                            size: 26,
                          ),
                  ),
                ),
                const SizedBox(width: 12),

                // Title, Category, Relative Time
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        report.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          letterSpacing: -0.2,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            report.issueType.icon,
                            size: 13,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              report.category,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: theme.colorScheme.primary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '•',
                            style: TextStyle(color: Colors.grey.shade400, fontSize: 11),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              report.formattedTimeAgo,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? Colors.grey.shade400
                                    : const Color(0xFF94A3B8),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      if (report.confirmationCount != null &&
                          report.confirmationCount! > 1) ...[
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${report.confirmationCount} confirmed',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4338CA),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Status Badge & Chevron
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        report.normalizedStatus,
                        style: TextStyle(
                          color: statusColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: isDark ? Colors.grey.shade500 : const Color(0xFFCBD5E1),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color cardBgColor,
    required Color borderColor,
    required Color subtitleColor,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: cardBgColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: subtitleColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
