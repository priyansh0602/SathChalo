import 'package:latlong2/latlong.dart';
import '../../domain/entities/entities.dart';

/// Masks phone numbers (e.g. "+91 9876543210" -> "••••••3210") until a match
/// is accepted.
String maskPhoneNumber(String? phone) {
  if (phone == null || phone.trim().isEmpty) return 'Hidden until accepted';
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 4) return '••••';
  return '••••••${digits.substring(digits.length - 4)}';
}

class TrustedContact {
  final String id;
  final String name;
  final String phone;
  final String relation;

  const TrustedContact({
    required this.id,
    required this.name,
    required this.phone,
    this.relation = 'Family',
  });

  factory TrustedContact.fromJson(Map<String, dynamic> json) {
    return TrustedContact(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      relation: json['relation']?.toString() ?? 'Family',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'relation': relation,
      };
}

class ProfileModel {
  final String id;
  final String fullName;
  final String phone;
  final String? avatarUrl;
  final String? vehicleNumber;
  final String? vehicleModel;
  final String? vehicleColor;
  final bool isDriver;
  final double rating;
  final int totalRides;
  final bool isAadhaarVerified;
  final String? aadhaarLastFour;
  final String? gender;
  final DateTime? dob;
  final String? institutionName;
  final String? institutionEmail;
  final String? institutionId;
  final String? communityDomain;
  final bool isInstitutionVerified;
  final bool isWomenVerified;
  final bool trustedCircleOnly;
  final List<String> circleTags;
  final List<TrustedContact> trustedContacts;
  final DateTime createdAt;

  const ProfileModel({
    required this.id,
    required this.fullName,
    required this.phone,
    this.avatarUrl,
    this.vehicleNumber,
    this.vehicleModel,
    this.vehicleColor,
    this.isDriver = false,
    this.rating = 5.0,
    this.totalRides = 0,
    this.isAadhaarVerified = false,
    this.aadhaarLastFour,
    this.gender,
    this.dob,
    this.institutionName,
    this.institutionEmail,
    this.institutionId,
    this.communityDomain,
    this.isInstitutionVerified = false,
    this.isWomenVerified = false,
    this.trustedCircleOnly = false,
    this.circleTags = const [],
    this.trustedContacts = const [],
    required this.createdAt,
  });

  factory ProfileModel.fromJson(Map<String, dynamic> json) {
    final rawContacts = json['trusted_contacts'] as List?;
    final rawTags = json['circle_tags'] as List?;
    return ProfileModel(
      id: json['id'] as String,
      fullName: json['full_name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      avatarUrl: json['avatar_url'] as String?,
      vehicleNumber: (json['vehicle_number'] ?? json['vehicle_plate']) as String?,
      vehicleModel: json['vehicle_model'] as String?,
      vehicleColor: json['vehicle_color'] as String?,
      isDriver: json['is_driver'] as bool? ?? false,
      rating: (json['rating'] as num?)?.toDouble() ?? 5.0,
      totalRides: json['total_rides'] as int? ?? 0,
      isAadhaarVerified: json['is_aadhaar_verified'] as bool? ?? false,
      aadhaarLastFour: json['aadhaar_last_four'] as String?,
      gender: json['gender'] as String?,
      dob: json['dob'] != null ? DateTime.tryParse(json['dob'] as String) : null,
      institutionName: json['institution_name'] as String?,
      institutionEmail: json['institution_email'] as String?,
      institutionId: json['institution_id'] as String?,
      communityDomain: json['community_domain'] as String?,
      isInstitutionVerified: json['is_institution_verified'] as bool? ?? false,
      isWomenVerified: json['is_women_verified'] as bool? ?? false,
      trustedCircleOnly: json['trusted_circle_only'] as bool? ?? false,
      circleTags: rawTags != null
          ? rawTags.map((e) => e.toString()).toList()
          : const [],
      trustedContacts: rawContacts != null
          ? rawContacts
              .map((e) => TrustedContact.fromJson(e as Map<String, dynamic>))
              .toList()
          : const [],
      createdAt: DateTime.tryParse(
            json['created_at'] as String? ?? '',
          ) ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'phone': phone,
      'avatar_url': avatarUrl,
      'vehicle_plate': vehicleNumber,
      'vehicle_model': vehicleModel,
      'vehicle_color': vehicleColor,
      'is_driver': isDriver,
      'rating': rating,
      'total_rides': totalRides,
      'is_aadhaar_verified': isAadhaarVerified,
      'aadhaar_last_four': aadhaarLastFour,
      'gender': gender,
      'dob': dob?.toIso8601String().split('T').first,
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Full serialization used by LocalStorageService.
  Map<String, dynamic> toLocalJson() {
    return {
      ...toJson(),
      'vehicle_number': vehicleNumber,
      'institution_name': institutionName,
      'institution_email': institutionEmail,
      'institution_id': institutionId,
      'community_domain': communityDomain,
      'is_institution_verified': isInstitutionVerified,
      'is_women_verified': isWomenVerified,
      'trusted_circle_only': trustedCircleOnly,
      'circle_tags': circleTags,
      'trusted_contacts': trustedContacts.map((c) => c.toJson()).toList(),
    };
  }

  ProfileModel copyWith({
    String? fullName,
    String? phone,
    String? avatarUrl,
    String? vehicleNumber,
    String? vehicleModel,
    String? vehicleColor,
    bool? isDriver,
    double? rating,
    int? totalRides,
    bool? isAadhaarVerified,
    String? aadhaarLastFour,
    String? gender,
    DateTime? dob,
    String? institutionName,
    String? institutionEmail,
    String? institutionId,
    String? communityDomain,
    bool? isInstitutionVerified,
    bool? isWomenVerified,
    bool? trustedCircleOnly,
    List<String>? circleTags,
    List<TrustedContact>? trustedContacts,
  }) {
    return ProfileModel(
      id: id,
      fullName: fullName ?? this.fullName,
      phone: phone ?? this.phone,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      vehicleNumber: vehicleNumber ?? this.vehicleNumber,
      vehicleModel: vehicleModel ?? this.vehicleModel,
      vehicleColor: vehicleColor ?? this.vehicleColor,
      isDriver: isDriver ?? this.isDriver,
      rating: rating ?? this.rating,
      totalRides: totalRides ?? this.totalRides,
      isAadhaarVerified: isAadhaarVerified ?? this.isAadhaarVerified,
      aadhaarLastFour: aadhaarLastFour ?? this.aadhaarLastFour,
      gender: gender ?? this.gender,
      dob: dob ?? this.dob,
      institutionName: institutionName ?? this.institutionName,
      institutionEmail: institutionEmail ?? this.institutionEmail,
      institutionId: institutionId ?? this.institutionId,
      communityDomain: communityDomain ?? this.communityDomain,
      isInstitutionVerified:
          isInstitutionVerified ?? this.isInstitutionVerified,
      isWomenVerified: isWomenVerified ?? this.isWomenVerified,
      trustedCircleOnly: trustedCircleOnly ?? this.trustedCircleOnly,
      circleTags: circleTags ?? this.circleTags,
      trustedContacts: trustedContacts ?? this.trustedContacts,
      createdAt: createdAt,
    );
  }

  bool get isFemaleVerified =>
      isAadhaarVerified && (gender?.trim().toLowerCase() == 'female');

  bool get isVerifiedCommunityMember =>
      isAadhaarVerified || isInstitutionVerified;

  String get initials {
    final parts = fullName.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return fullName.isNotEmpty ? fullName[0].toUpperCase() : 'U';
  }

  bool get hasVehicle =>
      vehicleNumber != null &&
      vehicleNumber!.isNotEmpty &&
      vehicleModel != null &&
      vehicleModel!.isNotEmpty;

  @override
  String toString() =>
      'ProfileModel(id: $id, fullName: $fullName, isDriver: $isDriver)';
}


// ─── Ride Model ──────────────────────────────────────────────────────────────
class RideModel {
  final String id;
  final String driverId;
  final String originAddress;
  final String destinationAddress;
  final double originLat;
  final double originLng;
  final double destinationLat;
  final double destinationLng;
  final String routePolyline;
  final int availableSeats;
  final int totalSeats;
  final DateTime departureTime;
  final String status;
  final double? pricePerSeat;
  final String? notes;
  final String vehicleType; // 'car' or 'bike'
  final bool isRecurring;
  final List<String> recurringDays;
  final String? communityDomain;
  final bool isWomenOnly;
  final ProfileModel? driver;
  final DateTime createdAt;

  const RideModel({
    required this.id,
    required this.driverId,
    required this.originAddress,
    required this.destinationAddress,
    required this.originLat,
    required this.originLng,
    required this.destinationLat,
    required this.destinationLng,
    required this.routePolyline,
    required this.availableSeats,
    required this.totalSeats,
    required this.departureTime,
    required this.status,
    this.pricePerSeat,
    this.notes,
    this.vehicleType = 'car',
    this.isRecurring = false,
    this.recurringDays = const [],
    this.communityDomain,
    this.isWomenOnly = false,
    this.driver,
    required this.createdAt,
  });

  factory RideModel.fromJson(Map<String, dynamic> json) {
    final rawDays = json['recurring_days'] as List?;
    return RideModel(
      id: json['id'] as String,
      driverId: json['driver_id'] as String,
      originAddress: json['origin_address'] as String? ?? '',
      destinationAddress: json['destination_address'] as String? ?? '',
      originLat: (json['origin_lat'] as num?)?.toDouble() ?? 0,
      originLng: (json['origin_lng'] as num?)?.toDouble() ?? 0,
      destinationLat: (json['destination_lat'] as num?)?.toDouble() ?? 0,
      destinationLng: (json['destination_lng'] as num?)?.toDouble() ?? 0,
      routePolyline: json['route_polyline'] as String? ?? '',
      availableSeats: json['available_seats'] as int? ?? 0,
      totalSeats: json['total_seats'] as int? ?? 1,
      departureTime: (DateTime.tryParse(
                json['departure_time'] as String? ?? '',
              ) ??
              DateTime.now())
          .toLocal(),
      status: json['status'] as String? ?? 'pending',
      pricePerSeat: (json['price_per_seat'] as num?)?.toDouble(),
      notes: json['notes'] as String?,
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      isRecurring: json['is_recurring'] as bool? ?? false,
      recurringDays: rawDays != null
          ? rawDays.map((e) => e.toString()).toList()
          : const [],
      communityDomain: json['community_domain'] as String?,
      isWomenOnly: (json['is_women_only'] as bool?) ??
          (json['notes']?.toString().contains('[WOMEN_ONLY]') ?? false),
      driver: json['driver'] != null
          ? ProfileModel.fromJson(json['driver'] as Map<String, dynamic>)
          : null,
      createdAt: (DateTime.tryParse(
                json['created_at'] as String? ?? '',
              ) ??
              DateTime.now())
          .toLocal(),
    );
  }

  RideModel copyWith({
    String? id,
    String? driverId,
    String? originAddress,
    String? destinationAddress,
    double? originLat,
    double? originLng,
    double? destinationLat,
    double? destinationLng,
    String? routePolyline,
    int? availableSeats,
    int? totalSeats,
    DateTime? departureTime,
    String? status,
    double? pricePerSeat,
    String? notes,
    String? vehicleType,
    bool? isRecurring,
    List<String>? recurringDays,
    String? communityDomain,
    bool? isWomenOnly,
    ProfileModel? driver,
    DateTime? createdAt,
  }) {
    return RideModel(
      id: id ?? this.id,
      driverId: driverId ?? this.driverId,
      originAddress: originAddress ?? this.originAddress,
      destinationAddress: destinationAddress ?? this.destinationAddress,
      originLat: originLat ?? this.originLat,
      originLng: originLng ?? this.originLng,
      destinationLat: destinationLat ?? this.destinationLat,
      destinationLng: destinationLng ?? this.destinationLng,
      routePolyline: routePolyline ?? this.routePolyline,
      availableSeats: availableSeats ?? this.availableSeats,
      totalSeats: totalSeats ?? this.totalSeats,
      departureTime: departureTime ?? this.departureTime,
      status: status ?? this.status,
      pricePerSeat: pricePerSeat ?? this.pricePerSeat,
      notes: notes ?? this.notes,
      vehicleType: vehicleType ?? this.vehicleType,
      isRecurring: isRecurring ?? this.isRecurring,
      recurringDays: recurringDays ?? this.recurringDays,
      communityDomain: communityDomain ?? this.communityDomain,
      isWomenOnly: isWomenOnly ?? this.isWomenOnly,
      driver: driver ?? this.driver,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'driver_id': driverId,
        'origin_address': originAddress,
        'destination_address': destinationAddress,
        'origin_lat': originLat,
        'origin_lng': originLng,
        'destination_lat': destinationLat,
        'destination_lng': destinationLng,
        'route_polyline': routePolyline,
        'available_seats': availableSeats,
        'total_seats': totalSeats,
        'departure_time': departureTime.toIso8601String(),
        'status': status,
        'price_per_seat': pricePerSeat,
        'notes': notes,
        'vehicle_type': vehicleType,
        'created_at': createdAt.toIso8601String(),
      };

  Map<String, dynamic> toLocalJson() => {
        ...toJson(),
        'is_recurring': isRecurring,
        'recurring_days': recurringDays,
        'community_domain': communityDomain,
        'is_women_only': isWomenOnly,
        if (driver != null) 'driver': driver!.toLocalJson(),
      };

  String get recurringScheduleLabel {
    if (!isRecurring || recurringDays.isEmpty) return departureTimeFormatted;
    final days = recurringDays.length == 5 &&
            recurringDays.contains('Mon') &&
            recurringDays.contains('Fri')
        ? 'Mon–Fri'
        : recurringDays.join(', ');
    return '$days • $departureTimeFormatted';
  }

  bool get isActive => status == 'in_progress';
  bool get isCompleted => status == 'completed';
  bool get hasSeats => availableSeats > 0;

  String get departureTimeFormatted {
    final h = departureTime.hour.toString().padLeft(2, '0');
    final m = departureTime.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Convert to domain entity
  Ride toDomain() => toEntity();

  Ride toEntity() {
    return Ride(
      id: id,
      driverId: driverId,
      driverName: driver?.fullName ?? 'Unknown Driver',
      driverRating: driver?.rating ?? 4.5,
      vehicleMake: driver?.vehicleModel?.split(' ').first,
      vehicleModel: driver?.vehicleModel,
      vehicleColor: driver?.vehicleColor,
      vehiclePlate: driver?.vehicleNumber,
      originAddress: originAddress,
      destinationAddress: destinationAddress,
      origin: LatLng(originLat, originLng),
      destination: LatLng(destinationLat, destinationLng),
      routePolyline: routePolyline,
      availableSeats: availableSeats,
      pricePerSeat: pricePerSeat ?? 0,
      departureTime: departureTime,
      status: _mapStatus(status),
    );
  }

  RideStatus _mapStatus(String s) {
    switch (s.toLowerCase()) {
      case 'active':
      case 'in_progress':
        return RideStatus.active;
      case 'completed':
        return RideStatus.completed;
      case 'cancelled':
        return RideStatus.cancelled;
      default:
        return RideStatus.scheduled;
    }
  }
}


// ─── Booking Model ───────────────────────────────────────────────────────────
class BookingModel {
  final String id;
  final String rideId;
  final String passengerId;
  final String pickupAddress;
  final String dropoffAddress;
  final double pickupLat;
  final double pickupLng;
  final double dropoffLat;
  final double dropoffLng;
  final String status;
  final String? otp;
  final bool otpVerified;
  final int seatsRequested;
  final String vehicleType; // 'car' or 'bike'
  final DateTime? requestedAt;
  final DateTime? acceptedAt;
  final DateTime? completedAt;
  final ProfileModel? passenger;
  final RideModel? ride;

  const BookingModel({
    required this.id,
    required this.rideId,
    required this.passengerId,
    required this.pickupAddress,
    required this.dropoffAddress,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoffLat,
    required this.dropoffLng,
    required this.status,
    this.otp,
    this.otpVerified = false,
    this.seatsRequested = 1,
    this.vehicleType = 'car',
    this.requestedAt,
    this.acceptedAt,
    this.completedAt,
    this.passenger,
    this.ride,
  });

  factory BookingModel.fromJson(Map<String, dynamic> json) {
    return BookingModel(
      id: json['id'] as String,
      rideId: json['ride_id'] as String,
      passengerId: json['passenger_id'] as String,
      pickupAddress: json['pickup_address'] as String? ?? '',
      dropoffAddress: json['dropoff_address'] as String? ?? '',
      pickupLat: (json['pickup_lat'] as num?)?.toDouble() ?? 0,
      pickupLng: (json['pickup_lng'] as num?)?.toDouble() ?? 0,
      dropoffLat: (json['dropoff_lat'] as num?)?.toDouble() ?? 0,
      dropoffLng: (json['dropoff_lng'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String? ?? 'pending',
      otp: (json['otp'] ?? json['otp_code']) as String?,
      otpVerified: json['otp_verified'] as bool? ?? false,
      seatsRequested: json['seats_requested'] as int? ?? 1,
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      requestedAt: json['requested_at'] != null
          ? DateTime.tryParse(json['requested_at'] as String)?.toLocal()
          : null,
      acceptedAt: json['accepted_at'] != null
          ? DateTime.tryParse(json['accepted_at'] as String)?.toLocal()
          : null,
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'] as String)?.toLocal()
          : null,
      passenger: json['passenger'] != null
          ? ProfileModel.fromJson(json['passenger'] as Map<String, dynamic>)
          : null,
      ride: json['ride'] != null
          ? RideModel.fromJson(json['ride'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ride_id': rideId,
        'passenger_id': passengerId,
        'pickup_address': pickupAddress,
        'dropoff_address': dropoffAddress,
        'pickup_lat': pickupLat,
        'pickup_lng': pickupLng,
        'dropoff_lat': dropoffLat,
        'dropoff_lng': dropoffLng,
        'status': status,
        'otp': otp,
        'otp_verified': otpVerified,
        'seats_requested': seatsRequested,
        'vehicle_type': vehicleType,
        'requested_at': requestedAt?.toIso8601String(),
        'accepted_at': acceptedAt?.toIso8601String(),
        'completed_at': completedAt?.toIso8601String(),
      };

  BookingModel copyWith({
    String? status,
    bool? otpVerified,
    DateTime? acceptedAt,
    DateTime? completedAt,
    ProfileModel? passenger,
    RideModel? ride,
  }) {
    return BookingModel(
      id: id,
      rideId: rideId,
      passengerId: passengerId,
      pickupAddress: pickupAddress,
      dropoffAddress: dropoffAddress,
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      dropoffLat: dropoffLat,
      dropoffLng: dropoffLng,
      status: status ?? this.status,
      otp: otp,
      otpVerified: otpVerified ?? this.otpVerified,
      seatsRequested: seatsRequested,
      vehicleType: vehicleType,
      requestedAt: requestedAt,
      acceptedAt: acceptedAt ?? this.acceptedAt,
      completedAt: completedAt ?? this.completedAt,
      passenger: passenger ?? this.passenger,
      ride: ride ?? this.ride,
    );
  }

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';
  bool get isActive => status == 'in_progress';
  bool get isInProgress => status == 'in_progress';
  bool get isCompleted => status == 'completed';
  bool get isCancelled => status == 'cancelled';
  bool get canCancel => isPending || isAccepted; // only cancel before OTP

  Booking toDomain() => toEntity();

  Booking toEntity() {
    return Booking(
      id: id,
      rideId: rideId,
      passengerId: passengerId,
      passengerName: passenger?.fullName,
      passengerPhone: passenger?.phone,
      passengerRating: passenger?.rating,
      pickupAddress: pickupAddress,
      dropoffAddress: dropoffAddress,
      pickupLocation: LatLng(pickupLat, pickupLng),
      dropoffLocation: LatLng(dropoffLat, dropoffLng),
      otpCode: otp ?? '',
      otpVerified: otpVerified,
      seatsRequested: seatsRequested,
      status: _mapStatus(status),
      createdAt: requestedAt ?? DateTime.now(),
    );
  }

  BookingStatus _mapStatus(String s) {
    switch (s.toLowerCase()) {
      case 'accepted':
        return BookingStatus.accepted;
      case 'rejected':
        return BookingStatus.rejected;
      case 'in_progress':
      case 'active':
        return BookingStatus.inProgress;
      case 'completed':
        return BookingStatus.completed;
      case 'cancelled':
        return BookingStatus.cancelled;
      default:
        return BookingStatus.pending;
    }
  }
}


// ─── Live Location Model ─────────────────────────────────────────────────────
class LiveLocationModel {
  final String driverId;
  final double latitude;
  final double longitude;
  final double? bearing;
  final double? speed;
  final DateTime updatedAt;

  const LiveLocationModel({
    required this.driverId,
    required this.latitude,
    required this.longitude,
    this.bearing,
    this.speed,
    required this.updatedAt,
  });

  factory LiveLocationModel.fromJson(Map<String, dynamic> json) {
    return LiveLocationModel(
      driverId: (json['driver_id'] ?? json['user_id']) as String,
      latitude: ((json['latitude'] ?? json['lat']) as num).toDouble(),
      longitude: ((json['longitude'] ?? json['lng']) as num).toDouble(),
      bearing: ((json['bearing'] ?? json['heading']) as num?)?.toDouble(),
      speed: (json['speed'] as num?)?.toDouble(),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        'driver_id': driverId,
        'latitude': latitude,
        'longitude': longitude,
        'bearing': bearing,
        'speed': speed,
        'updated_at': updatedAt.toIso8601String(),
      };

  LiveLocation toEntity() {
    return LiveLocation(
      userId: driverId,
      lat: latitude,
      lng: longitude,
      heading: bearing ?? 0,
      speed: speed ?? 0,
      updatedAt: updatedAt,
    );
  }
}