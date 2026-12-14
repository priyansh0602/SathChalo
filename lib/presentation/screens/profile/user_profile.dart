import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/models/profile_model.dart';
import '../../providers/app_providers.dart';
import '../auth/login_screen.dart';
import '../demo/demo_simulator_screen.dart';
import 'institution_dashboard_screen.dart';
import 'ride_history_screen.dart';

class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({super.key});

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen> {
  final _vehicleNumberCtrl = TextEditingController();
  final _vehicleModelCtrl = TextEditingController();
  final _vehicleColorCtrl = TextEditingController();
  bool _editingVehicle = false;

  static const _availableCircleTags = [
    'Friends of Friends',
    'Jaipur City Commuters',
    'Malviya Nagar Circle',
    'Sitapura Tech Corridor',
  ];

  @override
  void dispose() {
    _vehicleNumberCtrl.dispose();
    _vehicleModelCtrl.dispose();
    _vehicleColorCtrl.dispose();
    super.dispose();
  }

  Future<void> _showAddContactDialog(ProfileModel profile) async {
    if (profile.trustedContacts.length >= 5) {
      _showSnack('Maximum 5 trusted contacts allowed.');
      return;
    }

    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    String relation = 'Family';

    final added = await showDialog<TrustedContact>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('Add Trusted Contact',
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  color: AppTheme.textPrimary)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                style: const TextStyle(color: AppTheme.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Contact Name',
                  hintText: 'e.g. Sunita Sharma',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                style: const TextStyle(color: AppTheme.textPrimary),
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '10-Digit Mobile',
                  hintText: '9876543210',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: relation,
                dropdownColor: Colors.white,
                style: const TextStyle(
                    color: AppTheme.textPrimary, fontSize: 14),
                decoration: const InputDecoration(labelText: 'Relation'),
                items: const [
                  DropdownMenuItem(value: 'Family', child: Text('Family')),
                  DropdownMenuItem(value: 'Friend', child: Text('Friend')),
                  DropdownMenuItem(
                      value: 'Roommate', child: Text('Roommate / Colleague')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => relation = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                final phone = phoneCtrl.text.trim();
                if (name.length < 2 || phone.length < 10) return;
                Navigator.pop(
                  ctx,
                  TrustedContact(
                    id: 'tc_${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    phone: '+91 $phone',
                    relation: relation,
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(88, 42),
              ),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();

    if (added != null) {
      final updated = [...profile.trustedContacts, added];
      await ref.read(authProvider.notifier).saveTrustedContacts(updated);
    }
  }

  Future<void> _seedDemoContacts(ProfileModel profile) async {
    const demoContacts = [
      TrustedContact(
        id: 'demo_tc_1',
        name: 'Maa (Demo Contact)',
        phone: '+91 9000000001',
        relation: 'Family',
      ),
      TrustedContact(
        id: 'demo_tc_2',
        name: 'Ananya Hostel (Demo)',
        phone: '+91 9000000002',
        relation: 'Friend',
      ),
    ];
    final existingIds = profile.trustedContacts.map((c) => c.id).toSet();
    final merged = [
      ...profile.trustedContacts,
      ...demoContacts.where((c) => !existingIds.contains(c.id)),
    ].take(5).toList();
    await ref.read(authProvider.notifier).saveTrustedContacts(merged);
    _showSnack('2 demo trusted contacts added.');
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authProvider);
    if (profile == null) return const SizedBox.shrink();

    final circleOptions = {
      if (profile.institutionName != null && profile.institutionName!.isNotEmpty)
        profile.institutionName!,
      ..._availableCircleTags,
    }.toList();

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: const Text('My Profile',
            style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: AppTheme.textPrimary)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppTheme.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await ref.read(authProvider.notifier).logout();
              if (!context.mounted) return;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (_) => false,
              );
            },
            child: const Text('Logout',
                style: TextStyle(
                    color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // ─── Header ──────────────────────────────────────────────────────
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
              child: Column(
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: const BoxDecoration(
                      color: AppTheme.accentGreen,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      profile.initials,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    profile.fullName,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    profile.phone,
                    style: const TextStyle(
                        fontSize: 14, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      if (profile.isAadhaarVerified)
                        _BadgePill(
                          icon: Icons.verified_user_rounded,
                          label: 'Aadhaar Verified',
                          color: AppTheme.accentGreen,
                        ),
                      if (profile.institutionName != null &&
                          profile.institutionName!.isNotEmpty)
                        _BadgePill(
                          icon: Icons.apartment_rounded,
                          label: profile.institutionName!,
                          color: AppTheme.accentBlue,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _StatChip(
                          label: 'Rides',
                          value: profile.totalRides.toString()),
                      const SizedBox(width: 12),
                      _StatChip(
                          label: 'Rating',
                          value: profile.rating.toStringAsFixed(1),
                          icon: Icons.star_rounded,
                          iconColor: Colors.amber),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ─── Trusted Contacts (2–5) ──────────────────────────────────────
            _SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.contact_emergency_rounded,
                          color: AppTheme.errorRed, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Trusted Contacts (${profile.trustedContacts.length}/5)',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      if (profile.trustedContacts.length < 5)
                        TextButton.icon(
                          onPressed: () => _showAddContactDialog(profile),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add'),
                        ),
                    ],
                  ),
                  Text(
                    profile.trustedContacts.length < 2
                        ? 'Add 2–5 trusted contacts who receive your live ride link and alerts.'
                        : 'Ready for Safe Ride sharing & SOS escalation.',
                    style: TextStyle(
                      fontSize: 12,
                      color: profile.trustedContacts.length < 2
                          ? AppTheme.warning
                          : AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (profile.trustedContacts.isEmpty)
                    OutlinedButton.icon(
                      onPressed: () => _seedDemoContacts(profile),
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('Add 2 Demo Contacts'),
                    )
                  else
                    ...profile.trustedContacts.map(
                      (c) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const CircleAvatar(
                              radius: 16,
                              backgroundColor: AppTheme.primary,
                              child: Icon(Icons.person,
                                  size: 16, color: Colors.white),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${c.name} • ${c.relation}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    c.phone,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove contact',
                              icon: const Icon(Icons.delete_outline,
                                  size: 18, color: AppTheme.errorRed),
                              onPressed: () {
                                final remaining = profile.trustedContacts
                                    .where((x) => x.id != c.id)
                                    .toList();
                                ref
                                    .read(authProvider.notifier)
                                    .saveTrustedContacts(remaining);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ─── Trusted Circles ─────────────────────────────────────────────
            _SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.groups_rounded,
                          color: AppTheme.accentBlue, size: 22),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Trusted Circle Matching',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            Text(
                              'Match only within your verified college, office, or friends-of-friends',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: profile.trustedCircleOnly,
                        activeTrackColor: AppTheme.accentGreen,
                        onChanged: (val) => ref
                            .read(authProvider.notifier)
                            .updateCommunitySettings(trustedCircleOnly: val),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: circleOptions.map((tag) {
                      final active = profile.circleTags.contains(tag);
                      return FilterChip(
                        label: Text(
                          tag,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w600,
                            color: active
                                ? const Color(0xFF0E6B2F)
                                : AppTheme.textPrimary,
                          ),
                        ),
                        selected: active,
                        backgroundColor: AppTheme.background,
                        selectedColor: const Color(0xFFE6F7ED),
                        checkmarkColor: const Color(0xFF0E6B2F),
                        side: BorderSide(
                          color: active
                              ? AppTheme.accentGreen
                              : AppTheme.divider,
                          width: active ? 1.5 : 1.0,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        onSelected: (sel) {
                          final updated = [...profile.circleTags];
                          if (sel && !updated.contains(tag)) {
                            updated.add(tag);
                          } else if (!sel) {
                            updated.remove(tag);
                          }
                          ref
                              .read(authProvider.notifier)
                              .updateCommunitySettings(circleTags: updated);
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ─── Driver Mode Toggle ──────────────────────────────────────────
            _SectionCard(
              child: Row(
                children: [
                  const Icon(Icons.drive_eta_rounded,
                      color: AppTheme.textPrimary, size: 22),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Driver Mode',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppTheme.textPrimary)),
                        Text('Offer rides to verified community members',
                            style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: profile.isDriver,
                    activeColor: AppTheme.accentGreen,
                    onChanged: (val) async {
                      await ref
                          .read(authProvider.notifier)
                          .updateDriverMode(val);
                    },
                  ),
                ],
              ),
            ),

            // ─── Vehicle Info (if driver) ─────────────────────────────────
            if (profile.isDriver) ...[
              const SizedBox(height: 12),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Vehicle Details',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary)),
                        TextButton(
                          onPressed: () {
                            if (!_editingVehicle) {
                              _vehicleNumberCtrl.text =
                                  profile.vehicleNumber ?? '';
                              _vehicleModelCtrl.text =
                                  profile.vehicleModel ?? '';
                              _vehicleColorCtrl.text =
                                  profile.vehicleColor ?? '';
                            }
                            setState(() => _editingVehicle = !_editingVehicle);
                          },
                          child: Text(
                            _editingVehicle ? 'Cancel' : 'Edit',
                            style: const TextStyle(
                                fontSize: 13,
                                color: AppTheme.accentGreen,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_editingVehicle) ...[
                      _TextField(
                          ctrl: _vehicleNumberCtrl,
                          hint: 'RJ 14 AB 1234',
                          label: 'Number Plate'),
                      const SizedBox(height: 10),
                      _TextField(
                          ctrl: _vehicleModelCtrl,
                          hint: 'e.g. Swift Dzire / Activa',
                          label: 'Vehicle Model'),
                      const SizedBox(height: 10),
                      _TextField(
                          ctrl: _vehicleColorCtrl,
                          hint: 'e.g. White',
                          label: 'Color'),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () async {
                            await ref
                                .read(authProvider.notifier)
                                .updateVehicleInfo(
                                  vehicleNumber: _vehicleNumberCtrl.text.trim(),
                                  vehicleModel: _vehicleModelCtrl.text.trim(),
                                  vehicleColor: _vehicleColorCtrl.text.trim(),
                                );
                            setState(() => _editingVehicle = false);
                          },
                          child: const Text('Save Vehicle'),
                        ),
                      ),
                    ] else if (profile.hasVehicle) ...[
                      _InfoRow(label: 'Plate', value: profile.vehicleNumber!),
                      const SizedBox(height: 6),
                      _InfoRow(label: 'Model', value: profile.vehicleModel!),
                      const SizedBox(height: 6),
                      _InfoRow(
                          label: 'Color', value: profile.vehicleColor ?? '—'),
                    ] else
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Add your vehicle details for Safe Ride verification.',
                          style: TextStyle(
                              fontSize: 13, color: AppTheme.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 12),

            // ─── Menu Items ────────────────────────────────────────────────
            _SectionCard(
              child: Column(
                children: [
                  _MenuItem(
                    icon: Icons.history_rounded,
                    label: 'Ride History & Impact Stats',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const RideHistoryScreen()),
                    ),
                  ),
                  const Divider(height: 1),
                  _MenuItem(
                    icon: Icons.play_circle_outline_rounded,
                    label: 'Trip Safety Simulator (Demo)',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const DemoSimulatorScreen()),
                    ),
                  ),
                  const Divider(height: 1),
                  _MenuItem(
                    icon: Icons.analytics_outlined,
                    label: 'Institution Dashboard (Aggregate)',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const InstitutionDashboardScreen()),
                    ),
                  ),
                  const Divider(height: 1),
                  _MenuItem(
                    icon: Icons.privacy_tip_outlined,
                    label: 'Privacy & Safety Promise',
                    onTap: () => _showSnack(
                        'Location is only shared during active trips, links expire automatically, and phone numbers stay masked until accepted.'),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _BadgePill(
      {required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;
  const _SectionCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? iconColor;

  const _StatChip({
    required this.label,
    required this.value,
    this.icon,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 4),
          ],
          Text(value,
              style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppTheme.textPrimary)),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(
                  fontSize: 12, color: AppTheme.textSecondary)),
        ],
      ),
    );
  }
}

class _TextField extends StatelessWidget {
  final TextEditingController ctrl;
  final String hint;
  final String label;

  const _TextField({
    required this.ctrl,
    required this.hint,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: ctrl,
      style: const TextStyle(color: AppTheme.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        labelText: label,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide:
              const BorderSide(color: AppTheme.accentGreen, width: 2),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 13, color: AppTheme.textSecondary)),
        Text(value,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary)),
      ],
    );
  }
}

class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppTheme.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textPrimary)),
            ),
            const Icon(Icons.arrow_forward_ios_rounded,
                size: 14, color: AppTheme.textHint),
          ],
        ),
      ),
    );
  }
}
