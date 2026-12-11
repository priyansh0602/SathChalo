import 'dart:math';

/// Handles Aadhaar OTP verification and fetches identity details.
/// Currently backed by deterministic mock e-KYC responses; replace the HTTP
/// calls inside [requestAadhaarOtp] and [verifyAadhaarOtp] when connecting the
/// official UIDAI / DigiLocker / Sandbox e-KYC backend.
class KycService {
  static const List<_MockAadhaarRecord> _sampleDirectory = [
    _MockAadhaarRecord(
      aadhaar: '482910385512',
      name: 'Rohan Sharma',
      gender: 'Male',
      dob: '1999-07-18',
      dobDisplay: '18 Jul 1999',
      phone: '+91 9829045112',
      address: 'Vaishali Nagar, Jaipur',
    ),
    _MockAadhaarRecord(
      aadhaar: '739120458841',
      name: 'Priya Verma',
      gender: 'Female',
      dob: '2000-03-22',
      dobDisplay: '22 Mar 2000',
      phone: '+91 9784123841',
      address: 'Malviya Nagar, Jaipur',
    ),
    _MockAadhaarRecord(
      aadhaar: '615488203390',
      name: 'Aarav Mehta',
      gender: 'Male',
      dob: '1998-11-05',
      dobDisplay: '05 Nov 1998',
      phone: '+91 9928019390',
      address: 'C-Scheme, Jaipur',
    ),
    _MockAadhaarRecord(
      aadhaar: '502844197723',
      name: 'Ananya Singh',
      gender: 'Female',
      dob: '2001-01-14',
      dobDisplay: '14 Jan 2001',
      phone: '+91 9414077723',
      address: 'Mansarovar, Jaipur',
    ),
  ];

  static const List<Map<String, String>> _generatedIdentities = [
    {'name': 'Kabir Joshi', 'gender': 'Male', 'dob': '1997-09-12', 'dobDisplay': '12 Sep 1997', 'address': 'Raja Park, Jaipur'},
    {'name': 'Neha Rathore', 'gender': 'Female', 'dob': '2000-06-25', 'dobDisplay': '25 Jun 2000', 'address': 'Tonk Road, Jaipur'},
    {'name': 'Vikram Choudhary', 'gender': 'Male', 'dob': '1996-12-03', 'dobDisplay': '03 Dec 1996', 'address': 'Jagatpura, Jaipur'},
    {'name': 'Meera Nair', 'gender': 'Female', 'dob': '1999-04-19', 'dobDisplay': '19 Apr 1999', 'address': 'Sodala, Jaipur'},
    {'name': 'Aditya Kulkarni', 'gender': 'Male', 'dob': '1998-08-30', 'dobDisplay': '30 Aug 1998', 'address': 'Bani Park, Jaipur'},
    {'name': 'Kavya Agarwal', 'gender': 'Female', 'dob': '2001-02-09', 'dobDisplay': '09 Feb 2001', 'address': 'Jawahar Nagar, Jaipur'},
  ];

  static String normalizeAadhaar(String raw) =>
      raw.replaceAll(RegExp(r'\D'), '');

  static String maskAadhaar(String cleanAadhaar) {
    if (cleanAadhaar.length != 12) return cleanAadhaar;
    return 'XXXX XXXX ${cleanAadhaar.substring(8)}';
  }

  static String maskPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return '+91 ••••••';
    return '+91 ••••••${digits.substring(digits.length - 4)}';
  }

  _MockAadhaarRecord _resolveRecord(String cleanAadhaar) {
    for (final rec in _sampleDirectory) {
      if (rec.aadhaar == cleanAadhaar) return rec;
    }
    final seed = cleanAadhaar.hashCode;
    final rand = Random(seed);
    final profile =
        _generatedIdentities[rand.nextInt(_generatedIdentities.length)];
    final mobileSuffix =
        cleanAadhaar.substring(8); // stable 4 digits linked to Aadhaar
    final mobilePrefix = 910000 + rand.nextInt(89999);
    return _MockAadhaarRecord(
      aadhaar: cleanAadhaar,
      name: profile['name']!,
      gender: profile['gender']!,
      dob: profile['dob']!,
      dobDisplay: profile['dobDisplay']!,
      phone: '+91 $mobilePrefix$mobileSuffix',
      address: profile['address']!,
    );
  }

  /// Validates the 12-digit Aadhaar number and triggers a mock OTP to the
  /// Aadhaar-registered mobile number.
  Future<Map<String, dynamic>> requestAadhaarOtp(String aadhaarInput) async {
    final clean = normalizeAadhaar(aadhaarInput);
    if (clean.length != 12) {
      throw Exception('Enter a valid 12-digit Aadhaar number.');
    }
    if (RegExp(r'^(\d)\1{11}$').hasMatch(clean)) {
      throw Exception('Enter a valid 12-digit Aadhaar number.');
    }

    // TODO(official-api): Replace mock delay with UIDAI / Sandbox Aadhaar
    // OTP request call when credentials are configured.
    await Future.delayed(const Duration(milliseconds: 500));

    final rec = _resolveRecord(clean);
    return {
      'reference_id': 'uidai_${DateTime.now().millisecondsSinceEpoch}',
      'aadhaar_masked': maskAadhaar(clean),
      'last_four': clean.substring(8),
      'masked_phone': maskPhone(rec.phone),
    };
  }

  /// Verifies the 6-digit OTP (mock OTP: 123456) sent to the Aadhaar-linked
  /// mobile number and returns the fetched Aadhaar profile details.
  Future<Map<String, dynamic>> verifyAadhaarOtp({
    required String referenceId,
    required String otp,
    required String aadhaarNumber,
  }) async {
    final cleanOtp = otp.trim();
    if (cleanOtp.length != 6) {
      throw Exception('Enter the 6-digit OTP sent to your Aadhaar mobile.');
    }

    // TODO(official-api): Replace mock check with official Aadhaar e-KYC OTP
    // verification response.
    await Future.delayed(const Duration(milliseconds: 450));
    if (cleanOtp != '123456') {
      throw Exception('Incorrect OTP. Use demo OTP 123456.');
    }

    final clean = normalizeAadhaar(aadhaarNumber);
    if (clean.length != 12) {
      throw Exception('Invalid Aadhaar number.');
    }

    final rec = _resolveRecord(clean);
    return {
      'reference_id': referenceId,
      'is_verified': true,
      'name': rec.name,
      'gender': rec.gender,
      'dob': rec.dob,
      'dob_display': rec.dobDisplay,
      'phone': rec.phone,
      'masked_phone': maskPhone(rec.phone),
      'last_four': clean.substring(8),
      'aadhaar_masked': maskAadhaar(clean),
      'address': rec.address,
    };
  }
}

class _MockAadhaarRecord {
  final String aadhaar;
  final String name;
  final String gender;
  final String dob;
  final String dobDisplay;
  final String phone;
  final String address;

  const _MockAadhaarRecord({
    required this.aadhaar,
    required this.name,
    required this.gender,
    required this.dob,
    required this.dobDisplay,
    required this.phone,
    required this.address,
  });
}
