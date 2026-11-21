import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_icon.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/app_api_error_view.dart';
import '../../../../core/widgets/app_loading_view.dart';
import '../../../profile/data/models/profile_models.dart';
import '../../../profile/data/providers/profile_providers.dart';

class LockManagementPage extends ConsumerWidget {
  const LockManagementPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homeState = ref.watch(currentHomeProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                const _LockManagementHeader(),
                Expanded(
                  child: homeState.when(
                    loading: () => const AppLoadingView(message: '正在加载门锁信息'),
                    error: (error, _) => AppApiErrorView(
                      error: error,
                      onRetry: () => ref.invalidate(currentHomeProvider),
                    ),
                    data: (data) => _LockManagementContent(
                      homes: data?.homes ?? const [],
                      lock: data?.lock,
                    ),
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

class _LockManagementHeader extends StatelessWidget {
  const _LockManagementHeader();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        AppSpacing.sm,
        AppSpacing.pageHorizontal,
        AppSpacing.sm,
      ),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            SizedBox(
              width: 80,
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.goNamed(RouteNames.home);
                    }
                  },
                  child: const Padding(
                    padding: EdgeInsets.all(AppSpacing.sm),
                    child: AppIcon.iconBack,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Text('门锁管理', style: AppTextStyles.normalPageTitle),
              ),
            ),
            const SizedBox(width: 80),
          ],
        ),
      ),
    );
  }
}

class _LockManagementContent extends StatelessWidget {
  const _LockManagementContent({required this.homes, required this.lock});

  final List<CurrentHome> homes;
  final LockInfo? lock;

  @override
  Widget build(BuildContext context) {
    final lockInfo = lock;
    final activeLock = lockInfo != null && !lockInfo.isLeaseInvalidForLock
        ? lockInfo
        : null;
    final managedHomes = homes
        .where((home) => home.hasSmartLock && home.leaseId.isNotEmpty)
        .toList();
    final lockMatchesHome =
        activeLock != null &&
        managedHomes.any((home) => home.leaseId == activeLock.leaseId);
    final hasStandaloneLock =
        activeLock != null && activeLock.leaseId.isNotEmpty && !lockMatchesHome;

    if (managedHomes.isEmpty && !hasStandaloneLock) {
      return _NoManagedLockView(
        onViewLeases: () => context.pushNamed(RouteNames.lease),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        AppSpacing.md,
        AppSpacing.pageHorizontal,
        AppSpacing.xxl,
      ),
      children: [
        Text(
          '当前租住门锁',
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '查看门锁状态，进入对应租约进行蓝牙开锁。',
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        for (final home in managedHomes) ...[
          _ManagedLockCard(
            title: home.displayTitle.isEmpty ? '租住地址' : home.displayTitle,
            subtitle: _addressFor(home),
            leaseId: home.leaseId,
            lock: activeLock?.leaseId == home.leaseId ? activeLock : null,
            status: home.lockStatus,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (hasStandaloneLock)
          _ManagedLockCard(
            title: activeLock!.lockName.isEmpty ? '智能门锁' : activeLock.lockName,
            subtitle: activeLock.lockBrand,
            leaseId: activeLock.leaseId,
            lock: activeLock,
            status: activeLock.lockStatus,
          ),
      ],
    );
  }

  String _addressFor(CurrentHome home) {
    final address = home.address.trim();
    if (address.isNotEmpty) return address;
    return home.addressLabel;
  }
}

class _ManagedLockCard extends StatelessWidget {
  const _ManagedLockCard({
    required this.title,
    required this.subtitle,
    required this.leaseId,
    required this.lock,
    required this.status,
  });

  final String title;
  final String subtitle;
  final String leaseId;
  final LockInfo? lock;
  final String status;

  @override
  Widget build(BuildContext context) {
    final normalizedStatus = status.toUpperCase();
    final isOnline = normalizedStatus == 'ONLINE';
    final statusLabel = switch (normalizedStatus) {
      'ONLINE' => '门锁在线',
      'OFFLINE' => '门锁离线',
      'UNBOUND' => '尚未绑定',
      _ => '已关联租约',
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xs,
            children: [
              _LockAttribute(
                icon: isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                label: statusLabel,
              ),
              if (lock != null)
                _LockAttribute(
                  icon: Icons.battery_5_bar_rounded,
                  label: '电量 ${lock!.batteryLevel}%',
                ),
              if (lock != null)
                _LockAttribute(
                  icon: Icons.verified_user_outlined,
                  label: lock!.hasPermission ? '开锁权限有效' : '开锁权限待确认',
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.pushNamed(
                RouteNames.tenantLockUnlock,
                pathParameters: {'leaseId': leaseId},
              ),
              icon: const Icon(Icons.lock_open_rounded, size: 18),
              label: const Text('进入蓝牙开锁'),
            ),
          ),
        ],
      ),
    );
  }
}

class _LockAttribute extends StatelessWidget {
  const _LockAttribute({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.textSecondary),
        const SizedBox(width: AppSpacing.xs),
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _NoManagedLockView extends StatelessWidget {
  const _NoManagedLockView({required this.onViewLeases});

  final VoidCallback onViewLeases;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(
                color: AppColors.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.lock_open_rounded,
                color: AppColors.primary,
                size: 34,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              '暂无可管理的门锁',
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '当前租约没有已绑定的智能门锁。可以在我的租约中查看租住信息。',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              onPressed: onViewLeases,
              child: const Text('查看我的租约'),
            ),
          ],
        ),
      ),
    );
  }
}
