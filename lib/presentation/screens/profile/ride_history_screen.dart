import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_theme.dart';
import '../../providers/app_providers.dart';

class RideHistoryScreen extends ConsumerStatefulWidget {
  const RideHistoryScreen({super.key});

  @override
  ConsumerState<RideHistoryScreen> createState() => _RideHistoryScreenState();
}

class _RideHistoryScreenState extends ConsumerState<RideHistoryScreen> {
  List<Map<String, dynamic>> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final userId = ref.read(authProvider)?.id;
    if (userId == null) {
      setState(() => _loading = false);
      return;
    }
    final list =
        await ref.read(localStorageServiceProvider).loadRideHistory(userId);
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authProvider);
    final totalTrips = _entries.length;
    final totalKm = _entries.fold<double>(
      0,
      (sum, e) => sum + ((e['distance_km'] as num?)?.toDouble() ?? 0),
    );
    final totalSaved = _entries.fold<double>(
      0,
      (sum, e) => sum + ((e['fuel_saved_inr'] as num?)?.toDouble() ?? 0),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Private Ride History'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // ── Privacy Notice ──
                Container(
                  width: double.infinity,
                  color: AppTheme.accentGreen.withOpacity(0.1),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline_rounded,
                          size: 16, color: AppTheme.accentGreen),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Private to ${profile?.fullName ?? 'you'} only. Location links auto-expire on arrival.',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Impact Stats Card (#34) ──
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Your Commute Impact',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _impactMetric('$totalTrips', 'Trips'),
                            _impactMetric(
                                '${totalKm.toStringAsFixed(1)} km', 'Pooled'),
                            _impactMetric(
                                '₹${totalSaved.toStringAsFixed(0)}', 'Saved'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // ── History List ──
                Expanded(
                  child: _entries.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'No completed trips yet. Complete a Safe Ride or run the Demo Simulator to record your first trip.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 14, color: AppTheme.textSecondary),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          itemCount: _entries.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final e = _entries[i];
                            final dt = DateTime.tryParse(
                                e['completed_at']?.toString() ?? '');
                            final rating = e['rating_given'] as int?;
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppTheme.divider),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppTheme.background,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          (e['role']?.toString() ?? 'passenger')
                                              .toUpperCase(),
                                          style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      const Spacer(),
                                      if (dt != null)
                                        Text(
                                          DateFormat('dd MMM, hh:mm a')
                                              .format(dt),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.textSecondary),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${e['origin_address']} → ${e['destination_address']}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Text(
                                        'With ${e['partner_name'] ?? 'Community Member'} • ${(e['distance_km'] as num?)?.toStringAsFixed(1) ?? '0'} km',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary),
                                      ),
                                      const Spacer(),
                                      if (rating != null && rating > 0)
                                        Row(
                                          children: [
                                            const Icon(Icons.star_rounded,
                                                color: Colors.amber, size: 15),
                                            const SizedBox(width: 2),
                                            Text('$rating/5',
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                          ],
                                        ),
                                    ],
                                  ),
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

  Widget _impactMetric(String value, String label) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

