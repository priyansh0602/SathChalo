import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sathchalo/data/datasources/help_places_service.dart';
import 'package:sathchalo/data/datasources/kyc_service.dart';
import 'package:sathchalo/data/datasources/local_storage_service.dart';
import 'package:sathchalo/data/datasources/maps_service.dart';
import 'package:sathchalo/data/datasources/supabase_datasource.dart';
import 'package:sathchalo/data/models/map_models.dart';
import 'package:sathchalo/data/models/profile_model.dart';
import 'package:sathchalo/data/repositories/ride_repository_impl.dart';
import 'package:sathchalo/presentation/providers/app_providers.dart';
import 'package:sathchalo/presentation/providers/safety_provider.dart';
import 'package:sathchalo/presentation/screens/safety/live_track_public_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Privacy & phone masking', () {
    test('masks phone numbers except last 4 digits until match accepted', () {
      expect(maskPhoneNumber('+91 9876543210'), '••••••3210');
      expect(maskPhoneNumber('9876543210'), '••••••3210');
      expect(maskPhoneNumber('123'), '••••');
      expect(maskPhoneNumber(null), 'Hidden until accepted');
      expect(maskPhoneNumber(''), 'Hidden until accepted');
    });
  });

  group('Fuel cost sharing calculator', () {
    test('calculates car fuel share split across driver and offered seats', () {
      // 10 km * 7 INR/km = 70 INR total; 3 offered seats + 1 driver = 4 riders -> ~18 INR
      final share = FuelCostShare.calculate(
        distanceMeters: 10000,
        vehicleType: 'car',
        offeredSeats: 3,
      );
      expect(share.distanceKm, 10.0);
      expect(share.totalFuelCost, 70.0);
      expect(share.recommendedPerSeat, 18.0);
      expect(share.maxAllowedPerSeat, 21.0);
    });

    test('enforces minimum cap of 10 INR for short bike trips', () {
      final share = FuelCostShare.calculate(
        distanceMeters: 1000,
        vehicleType: 'bike',
        offeredSeats: 1,
      );
      expect(share.maxAllowedPerSeat, greaterThanOrEqualTo(10.0));
    });
  });

  group('Corridor & direction matching', () {
    final maps = MapsService();
    final routePoints = [
      const LatLng(26.9124, 75.7438), // Vaishali Nagar
      const LatLng(26.9022, 75.7749), // Sodala
      const LatLng(26.8898, 75.7920), // Tonk Phatak
      const LatLng(26.8639, 75.8108), // MNIT Jaipur
    ];

    test('matches pickup before dropoff along route within 1.5 km', () {
      expect(
        maps.isDirectionCompatible(
          pickup: const LatLng(26.9030, 75.7755),
          dropoff: const LatLng(26.8650, 75.8100),
          polylinePoints: routePoints,
        ),
        isTrue,
      );
    });

    test('matches pickup ~900 m left and dropoff ~900 m right of path (within 1.5 km)', () {
      const straightPath = [
        LatLng(26.9000, 75.8000),
        LatLng(26.9200, 75.8000),
      ];
      // At ~26.91N, +/-0.0090 deg lon is ~893 m perpendicular from the route.
      expect(
        maps.isDirectionCompatible(
          pickup: const LatLng(26.9050, 75.7910), // ~893m left
          dropoff: const LatLng(26.9150, 75.8090), // ~893m right, further along
          polylinePoints: straightPath,
        ),
        isTrue,
      );
      expect(
        maps.minDistanceToRouteMeters(
          point: const LatLng(26.9050, 75.7910),
          polylinePoints: straightPath,
        ),
        lessThan(1500.0),
      );
    });

    test('rejects rider ~2.2 km off the path (outside 1.5 km corridor)', () {
      const straightPath = [
        LatLng(26.9000, 75.8000),
        LatLng(26.9200, 75.8000),
      ];
      // +0.0220 deg lon at 26.91N is ~2183 m perpendicular from the route.
      expect(
        maps.isDirectionCompatible(
          pickup: const LatLng(26.9050, 75.8220),
          dropoff: const LatLng(26.9150, 75.8000),
          polylinePoints: straightPath,
        ),
        isFalse,
      );
    });

    test('rejects reverse-direction request (dropoff before pickup)', () {
      expect(
        maps.isDirectionCompatible(
          pickup: const LatLng(26.8650, 75.8100),
          dropoff: const LatLng(26.9030, 75.7755),
          polylinePoints: routePoints,
        ),
        isFalse,
      );
    });

    test('rejects points far outside 1.5 km corridor', () {
      expect(
        maps.isDirectionCompatible(
          pickup: const LatLng(26.9800, 75.9500),
          dropoff: const LatLng(26.8650, 75.8100),
          polylinePoints: routePoints,
        ),
        isFalse,
      );
    });
  });

  group('Safety lifecycle & public link expiry', () {
    test('startSafeTrip enables sharing, triggers deviation/check-in, and expires on end', () async {
      final storage = LocalStorageService();
      final safety = SafetyNotifier(HelpPlacesService(storage));

      safety.startSafeTrip(
        rideId: 'ride_jaipur_1',
        routeLabel: 'Vaishali Nagar -> MNIT Jaipur',
        vehicleLabel: 'RJ14 AB 1234 • WagonR',
        partnerLabel: 'Ananya Sharma',
        communityLabel: 'MNIT Jaipur',
        contacts: const [
          TrustedContact(
            id: 'tc_1',
            name: 'Maa',
            phone: '+919876543210',
            relation: 'Mother',
          ),
        ],
        initialLat: 26.9124,
        initialLng: 75.7438,
        checklistAlreadyCompleted: true,
      );

      expect(safety.state.isTripActive, isTrue);
      expect(safety.state.isSharingLocation, isTrue);
      expect(safety.state.hasActiveShareLink, isTrue);

      final activeUri = Uri.parse(safety.state.shareUrl);
      expect(activeUri.queryParameters['track'], isNotEmpty);
      final liveView = LiveTrackPublicScreen.fromUri(activeUri);
      expect(liveView.isExpired, isFalse);
      expect(liveView.routeLabel, 'Vaishali Nagar -> MNIT Jaipur');
      expect(liveView.vehicleLabel, 'RJ14 AB 1234 • WagonR');

      safety.triggerRouteDeviation(graceSeconds: 30);
      expect(safety.state.alertType, SafetyAlertType.deviationPrompt);
      expect(safety.state.graceRemainingSeconds, 30);

      safety.confirmImOk();
      expect(safety.state.alertType, SafetyAlertType.none);

      safety.triggerCheckInPromptNow(graceSeconds: 45);
      expect(safety.state.alertType, SafetyAlertType.checkInGrace);

      safety.triggerSos();
      expect(safety.state.alertType, SafetyAlertType.sos);

      safety.stopSharing();
      expect(safety.state.isSharingLocation, isFalse);
      expect(safety.state.isLinkExpired, isTrue);
      expect(safety.state.shareUrl, isEmpty);

      safety.confirmReachedSafely();
      expect(safety.state.isTripActive, isFalse);
      expect(safety.state.tripEndedSafelyAt, isNotNull);

      safety.dispose();
    });

    test('LiveTrackPublicScreen marks expired links as expired', () {
      final expiredUri = Uri.parse(
        'https://sathchalo-safe.web.app/?track=sc_demo&d=eyJyIjoiVGVzdCBSb3V0ZSIsImV4cCI6MTAwMH0=',
      );
      final screen = LiveTrackPublicScreen.fromUri(expiredUri);
      expect(screen.isExpired, isTrue);
    });
  });

  group('Aadhaar OTP KYC (open to everyone)', () {
    test('requests OTP for 12-digit Aadhaar and fetches user details on 123456',
        () async {
      final kyc = KycService();
      final challenge = await kyc.requestAadhaarOtp('4829 1038 5512');
      expect(challenge['last_four'], '5512');
      expect(challenge['aadhaar_masked'], 'XXXX XXXX 5512');
      expect(challenge['masked_phone'], '+91 ••••••5112');

      final profile = await kyc.verifyAadhaarOtp(
        referenceId: challenge['reference_id'] as String,
        otp: '123456',
        aadhaarNumber: '482910385512',
      );
      expect(profile['is_verified'], isTrue);
      expect(profile['name'], 'Rohan Sharma');
      expect(profile['gender'], 'Male');
      expect(profile['last_four'], '5512');
    });

    test('rejects invalid Aadhaar length or wrong OTP', () async {
      final kyc = KycService();
      expect(() => kyc.requestAadhaarOtp('12345'), throwsException);
      expect(
        () => kyc.verifyAadhaarOtp(
          referenceId: 'uidai_1',
          otp: '000000',
          aadhaarNumber: '482910385512',
        ),
        throwsException,
      );
    });
  });

  group('SearchNotifier pickup/dropoff pin state', () {
    test('setPickupPin, setDropoffPin, and clearDropoff/clearPickup work properly', () {
      final notifier = SearchNotifier(MapsService());
      expect(notifier.state.isComplete, isFalse);

      notifier.setPickupPin(
          const LatLng(26.9124, 75.7438), 'Vaishali Nagar, Jaipur');
      notifier.setDropoffPin(
          const LatLng(26.9196, 75.7880), 'Jaipur Junction Railway Station');
      expect(notifier.state.isComplete, isTrue);

      notifier.clearDropoff();
      expect(notifier.state.dropoffLatLng, isNull);
      expect(notifier.state.dropoffAddress, isEmpty);
      expect(notifier.state.isComplete, isFalse);

      notifier.clearPickup();
      expect(notifier.state.pickupLatLng, isNull);
      expect(notifier.state.pickupAddress, isEmpty);

      notifier.dispose();
    });
  });

  group('Google Maps Places New & Routes v2 parsing', () {
    test('parses PlaceSuggestion.fromGooglePrediction cleanly', () {
      final s = PlaceSuggestion.fromGooglePrediction({
        'placePrediction': {
          'placeId': 'ChIJabc123',
          'structuredFormat': {
            'mainText': {'text': 'World Trade Park'},
            'secondaryText': {'text': 'Malviya Nagar, Jaipur'},
          },
        },
      });
      expect(s.placeId, 'gplace:ChIJabc123');
      expect(s.mainText, 'World Trade Park');
      expect(s.secondaryText, 'Malviya Nagar, Jaipur');
      expect(s.fullText, 'World Trade Park, Malviya Nagar, Jaipur');
    });

    test('parses RouteOption.fromGoogleRoute cleanly', () {
      final encoded = RouteOption.encodePolyline([
        const LatLng(26.9124, 75.7438),
        const LatLng(26.8639, 75.8108),
      ]);
      final route = RouteOption.fromGoogleRoute({
        'distanceMeters': 8450,
        'duration': '960s',
        'description': 'JLN Marg',
        'polyline': {'encodedPolyline': encoded},
      }, 0);
      expect(route.distanceValue, 8450);
      expect(route.distance, '8.4 km');
      expect(route.durationValue, 960);
      expect(route.duration, '16 min');
      expect(route.summary, 'JLN Marg');
      expect(route.polylinePoints.length, 2);
    });

    test('formatGoogleGeocodeResults strips Plus Codes and picks street/premise',
        () {
      final clean = MapsService.formatGoogleGeocodeResults([
        {
          'types': ['plus_code'],
          'formatted_address': 'RVMX+4W2, Sitapura, Jaipur, Rajasthan, India',
        },
        {
          'types': ['street_address'],
          'formatted_address':
              'RVMX+4W2, Plot 14, Mahal Road, Sitapura, Jaipur, India',
        },
      ]);
      expect(clean, 'Plot 14, Mahal Road, Sitapura');
      expect(
        MapsService.cleanGoogleAddress(
            'QVHG+M77 Poornima University, Vidhani, Jaipur, India'),
        'Poornima University, Vidhani, Jaipur',
      );
    });
  });

  group('Women-Only Mode verification & two-way matching', () {
    test('blocks male Aadhaar user from enabling Women-Only Mode with friendly message', () {
      final maleProfile = ProfileModel(
        id: 'male_1',
        fullName: 'Rohan Sharma',
        phone: '+91 9829045112',
        gender: 'Male',
        isAadhaarVerified: true,
        isWomenVerified: false,
        createdAt: DateTime(2026),
      );
      final notifier = SearchNotifier(MapsService());
      final error = notifier.trySetWomenOnlyMode(true, maleProfile);
      expect(error, isNotNull);
      expect(error!.toLowerCase(), contains('not available for males'));
      expect(notifier.state.womenOnlyMode, isFalse);
      notifier.dispose();
    });

    test('allows female Aadhaar user to toggle Women-Only Mode cleanly', () {
      final femaleProfile = ProfileModel(
        id: 'female_1',
        fullName: 'Priya Verma',
        phone: '+91 9784123841',
        gender: 'Female',
        isAadhaarVerified: true,
        isWomenVerified: true,
        createdAt: DateTime(2026),
      );
      final notifier = SearchNotifier(MapsService());
      final error = notifier.trySetWomenOnlyMode(true, femaleProfile);
      expect(error, isNull);
      expect(notifier.state.womenOnlyMode, isTrue);
      notifier.dispose();
    });

    test('enforces Women-Only Mode symmetrically across rider and driver matching', () async {
      final storage = LocalStorageService();
      final repo = RideRepositoryImpl(
        supabase: SupabaseDataSource(),
        mapsService: MapsService(),
        storage: storage,
      );

      // Male passenger searching Mahal Rd -> WTP gets only open (non-women-only) rides
      final maleMatches = await repo.findMatchingRides(
        pickupLat: 26.7758,
        pickupLng: 75.8772,
        dropoffLat: 26.8549,
        dropoffLng: 75.8049,
        womenOnly: false,
        requesterIsFemale: false,
      );
      expect(maleMatches, isNotEmpty);
      expect(maleMatches.every((r) => !r.isWomenOnly), isTrue);

      // Female passenger with Women-Only Mode ON gets only verified women-only rides
      final femaleWomenOnlyMatches = await repo.findMatchingRides(
        pickupLat: 26.7758,
        pickupLng: 75.8772,
        dropoffLat: 26.8549,
        dropoffLng: 75.8049,
        womenOnly: true,
        requesterIsFemale: true,
      );
      expect(femaleWomenOnlyMatches, isNotEmpty);
      expect(femaleWomenOnlyMatches.every((r) => r.isWomenOnly), isTrue);
      expect(
        femaleWomenOnlyMatches.every((r) => r.driver?.isFemaleVerified ?? false),
        isTrue,
      );
    });
  });
}

