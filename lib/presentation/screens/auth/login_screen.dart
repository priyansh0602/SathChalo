import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_theme.dart';
import '../../../data/datasources/kyc_service.dart';
import '../../../presentation/providers/app_providers.dart';
import '../home/home_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _aadhaarCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();

  bool _isLoading = false;
  bool _showOtp = false;
  bool _showIdentityPreview = false;

  String? _referenceId;
  String? _maskedPhone;
  String? _aadhaarMasked;
  Map<String, dynamic>? _fetchedIdentity;

  late AnimationController _animCtrl;
  late Animation<Offset> _slideAnim;

  static const List<Map<String, String>> _sampleAadhaars = [
    {'label': 'Rohan • 4829 1038 5512', 'number': '482910385512'},
    {'label': 'Priya • 7391 2045 8841', 'number': '739120458841'},
    {'label': 'Aarav • 6154 8820 3390', 'number': '615488203390'},
  ];

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _slideAnim = Tween<Offset>(
            begin: const Offset(0, 0.2), end: Offset.zero)
        .animate(CurvedAnimation(parent: _animCtrl, curve: Curves.easeOut));
    _animCtrl.forward();
  }

  @override
  void dispose() {
    _aadhaarCtrl.dispose();
    _otpCtrl.dispose();
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final cleanAadhaar = KycService.normalizeAadhaar(_aadhaarCtrl.text);
    if (cleanAadhaar.length != 12) {
      _showSnack('Please enter a valid 12-digit Aadhaar number.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      final kycService = ref.read(kycServiceProvider);
      final challenge = await kycService.requestAadhaarOtp(cleanAadhaar);
      if (!mounted) return;
      setState(() {
        _referenceId = challenge['reference_id']?.toString();
        _maskedPhone = challenge['masked_phone']?.toString();
        _aadhaarMasked = challenge['aadhaar_masked']?.toString();
        _isLoading = false;
        _showOtp = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpCtrl.text.trim();
    if (otp.length != 6) {
      _showSnack('Enter the 6-digit OTP sent to your Aadhaar mobile (demo: 123456)');
      return;
    }

    setState(() => _isLoading = true);
    try {
      final kycService = ref.read(kycServiceProvider);
      final result = await kycService.verifyAadhaarOtp(
        referenceId: _referenceId ?? '',
        otp: otp,
        aadhaarNumber: _aadhaarCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _fetchedIdentity = result;
        _showIdentityPreview = true;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _confirmLogin() async {
    final identity = _fetchedIdentity;
    if (identity == null) return;

    setState(() => _isLoading = true);
    try {
      await ref.read(authProvider.notifier).loginWithAadhaarDetails(
            name: identity['name']?.toString() ?? 'Verified User',
            phone: identity['phone']?.toString() ?? '',
            gender: identity['gender']?.toString() ?? 'Not specified',
            dob: identity['dob']?.toString() ?? '',
            lastFour: identity['last_four']?.toString() ?? '',
          );

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    } catch (e) {
      _showSnack('Sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _quickDemoSignIn() async {
    setState(() => _isLoading = true);
    try {
      await ref.read(authProvider.notifier).loginWithAadhaarDetails(
            name: 'Rohan Sharma',
            phone: '+91 9829045112',
            gender: 'Male',
            dob: '1999-07-18',
            lastFour: '5512',
          );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    } catch (e) {
      _showSnack('Demo sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SlideTransition(
            position: _slideAnim,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 32),

                // ─── Logo + Open Verified Badge ─────────────────────────
                Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: AppTheme.primary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.directions_car_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.accentGreen.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified_user_outlined,
                              size: 14, color: AppTheme.accentGreen),
                          SizedBox(width: 6),
                          Text(
                            'Aadhaar Verified • Open to All',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accentGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                const Text(
                  'Login with\nAadhaar',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.textPrimary,
                    letterSpacing: -0.5,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Safer, verified, traceable rides for everyone — travel anywhere across the city.',
                  style: TextStyle(fontSize: 14, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 24),

                if (_showIdentityPreview) ...[
                  // ─── Fetched Aadhaar Identity Card ─────────────────────
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.accentGreen.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: AppTheme.accentGreen.withValues(alpha: 0.22)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.person_rounded,
                                  color: AppTheme.primary, size: 28),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Aadhaar Identity Verified',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.accentGreen,
                                    ),
                                  ),
                                  Text(
                                    _fetchedIdentity?['name']?.toString() ?? '',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.verified,
                                color: AppTheme.accentGreen, size: 24),
                          ],
                        ),
                        const Divider(height: 28),
                        _IdentityRow(
                          label: 'Aadhaar',
                          value: _fetchedIdentity?['aadhaar_masked']
                                  ?.toString() ??
                              'XXXX XXXX ${_fetchedIdentity?['last_four'] ?? ''}',
                        ),
                        const SizedBox(height: 10),
                        _IdentityRow(
                          label: 'Gender',
                          value:
                              _fetchedIdentity?['gender']?.toString() ?? '',
                        ),
                        const SizedBox(height: 10),
                        _IdentityRow(
                          label: 'Date of Birth',
                          value: _fetchedIdentity?['dob_display']?.toString() ??
                              _fetchedIdentity?['dob']?.toString() ??
                              '',
                        ),
                        const SizedBox(height: 10),
                        _IdentityRow(
                          label: 'Registered Mobile',
                          value:
                              _fetchedIdentity?['phone']?.toString() ?? '',
                        ),
                        const SizedBox(height: 10),
                        _IdentityRow(
                          label: 'Address',
                          value:
                              _fetchedIdentity?['address']?.toString() ?? '',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mock Aadhaar OTP lookup active for demo. Ready to connect official UIDAI / DigiLocker e-KYC.',
                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _confirmLogin,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _isLoading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text(
                              'Confirm & Continue',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => setState(() {
                                _showIdentityPreview = false;
                                _showOtp = false;
                                _otpCtrl.clear();
                              }),
                      child: const Text(
                        'Use a different Aadhaar',
                        style: TextStyle(
                            color: AppTheme.textSecondary, fontSize: 13),
                      ),
                    ),
                  ),
                ] else if (!_showOtp) ...[
                  // ─── Step 1: 12-Digit Aadhaar Input ─────────────────────
                  const _Label('12-Digit Aadhaar Number'),
                  const SizedBox(height: 8),
                  _InputField(
                    controller: _aadhaarCtrl,
                    hint: 'Enter 12-digit Aadhaar (e.g. 482910385512)',
                    keyboardType: TextInputType.number,
                    maxLength: 12,
                    prefix: const Icon(Icons.credit_card_rounded,
                        size: 18, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Tap a sample Aadhaar or enter any 12 digits:',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _sampleAadhaars.map((sample) {
                      final selected =
                          KycService.normalizeAadhaar(_aadhaarCtrl.text) ==
                              sample['number'];
                      return ChoiceChip(
                        label: Text(sample['label']!,
                            style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        selectedColor: AppTheme.primary,
                        labelStyle: TextStyle(
                          color: selected ? Colors.white : AppTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) =>
                            setState(() => _aadhaarCtrl.text = sample['number']!),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 22),

                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.divider),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.security_rounded,
                            size: 18, color: AppTheme.accentGreen),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Your details are fetched via OTP sent to your Aadhaar-linked mobile number so everyone in the ride stays verified and traceable.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _sendOtp,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.5, color: Colors.white),
                            )
                          : const Text(
                              'Get OTP on Aadhaar Mobile',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Center(
                    child: TextButton.icon(
                      onPressed: _isLoading ? null : _quickDemoSignIn,
                      icon: const Icon(Icons.flash_on_rounded, size: 16),
                      label: const Text(
                        'Quick Demo Sign-In',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ] else ...[
                  // ─── Step 2: Aadhaar OTP Verification ───────────────────
                  const Text(
                    'Enter Aadhaar OTP',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'We sent a 6-digit OTP to ${_maskedPhone ?? '+91 ••••••'} '
                    'linked to Aadhaar ${_aadhaarMasked ?? ''}.\nDemo OTP: 123456',
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _InputField(
                    controller: _otpCtrl,
                    hint: '123456',
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    prefix: const Icon(Icons.lock_outline, size: 18),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _verifyOtp,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _isLoading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text(
                              'Verify OTP & Fetch Details',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => setState(() {
                                _showOtp = false;
                                _otpCtrl.clear();
                              }),
                      child: const Text(
                        'Change Aadhaar Number',
                        style: TextStyle(
                            color: AppTheme.textSecondary, fontSize: 13),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary));
  }
}

class _InputField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final TextInputType keyboardType;
  final Widget? prefix;
  final int? maxLength;

  const _InputField({
    required this.controller,
    required this.hint,
    this.keyboardType = TextInputType.text,
    this.prefix,
    this.maxLength,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      maxLength: maxLength,
      inputFormatters: maxLength != null
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        prefixIcon: prefix,
        filled: true,
        fillColor: AppTheme.background,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppTheme.divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppTheme.divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppTheme.primary, width: 2),
        ),
      ),
    );
  }
}

class _IdentityRow extends StatelessWidget {
  final String label;
  final String value;
  const _IdentityRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 13, color: AppTheme.textSecondary)),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
