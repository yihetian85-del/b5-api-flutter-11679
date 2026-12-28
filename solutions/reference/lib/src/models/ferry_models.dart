library;

int _intValue(Object? value, String field) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  throw FormatException('Expected integer for $field, got $value');
}

String _stringValue(Object? value, String field) {
  if (value is String) return value;
  throw FormatException('Expected string for $field, got $value');
}

DateTime _dateValue(Object? value, String field) {
  final text = _stringValue(value, field);
  final parsed = DateTime.tryParse(text);
  if (parsed == null) throw FormatException('Invalid date for $field: $text');
  return parsed;
}

class SeatClass {
  const SeatClass({
    required this.code,
    required this.label,
    required this.fareCents,
    required this.seatsAvailable,
  });

  final String code;
  final String label;
  final int fareCents;
  final int seatsAvailable;

  factory SeatClass.fromJson(Map<String, dynamic> json) => SeatClass(
        code: _stringValue(json['code'], 'seatClass.code'),
        label: _stringValue(json['label'], 'seatClass.label'),
        fareCents: _intValue(json['fareCents'], 'seatClass.fareCents'),
        seatsAvailable: _intValue(json['seatsAvailable'], 'seatClass.seatsAvailable'),
      );
}

class Sailing {
  const Sailing({
    required this.id,
    required this.route,
    required this.vessel,
    required this.departsAt,
    required this.status,
    required this.version,
    required this.lowestFareCents,
    required this.seatsAvailable,
    required this.seatClasses,
  });

  final String id;
  final String route;
  final String vessel;
  final DateTime departsAt;
  final String status;
  final int version;
  final int lowestFareCents;
  final int seatsAvailable;
  final List<SeatClass> seatClasses;

  bool get isBookable => status == 'scheduled' && seatsAvailable > 0;

  SeatClass? seatClass(String code) {
    for (final item in seatClasses) {
      if (item.code == code) return item;
    }
    return null;
  }

  factory Sailing.fromJson(Map<String, dynamic> json) => Sailing(
        id: _stringValue(json['id'], 'sailing.id'),
        route: _stringValue(json['route'], 'sailing.route'),
        vessel: _stringValue(json['vessel'], 'sailing.vessel'),
        departsAt: _dateValue(json['departsAt'], 'sailing.departsAt'),
        status: _stringValue(json['status'], 'sailing.status'),
        version: _intValue(json['version'], 'sailing.version'),
        lowestFareCents: _intValue(json['lowestFareCents'], 'sailing.lowestFareCents'),
        seatsAvailable: _intValue(json['seatsAvailable'], 'sailing.seatsAvailable'),
        seatClasses: ((json['seatClasses'] as List<dynamic>?) ?? const [])
            .map((item) => SeatClass.fromJson((item as Map).cast<String, dynamic>()))
            .toList(growable: false),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'route': route,
        'vessel': vessel,
        'departsAt': departsAt.toIso8601String(),
        'status': status,
        'version': version,
        'lowestFareCents': lowestFareCents,
        'seatsAvailable': seatsAvailable,
        'seatClasses': [
          for (final seatClass in seatClasses)
            {
              'code': seatClass.code,
              'label': seatClass.label,
              'fareCents': seatClass.fareCents,
              'seatsAvailable': seatClass.seatsAvailable,
            },
        ],
      };
}

class SailingPage {
  const SailingPage({required this.items, required this.nextCursor, required this.total});

  final List<Sailing> items;
  final String? nextCursor;
  final int total;

  factory SailingPage.fromJson(Map<String, dynamic> json) => SailingPage(
        items: ((json['items'] as List<dynamic>?) ?? const [])
            .map((item) => Sailing.fromJson((item as Map).cast<String, dynamic>()))
            .toList(growable: false),
        nextCursor: json['nextCursor'] as String?,
        total: _intValue(json['total'], 'sailingPage.total'),
      );
}

class Hold {
  const Hold({
    required this.id,
    required this.sailingId,
    required this.seatClass,
    required this.seatClassLabel,
    required this.seats,
    required this.totalCents,
    required this.expiresAt,
  });

  final String id;
  final String sailingId;
  final String seatClass;
  final String seatClassLabel;
  final int seats;
  final int totalCents;
  final DateTime expiresAt;

  factory Hold.fromJson(Map<String, dynamic> json) => Hold(
        id: _stringValue(json['id'], 'hold.id'),
        sailingId: _stringValue(json['sailingId'], 'hold.sailingId'),
        seatClass: _stringValue(json['seatClass'], 'hold.seatClass'),
        seatClassLabel: _stringValue(json['seatClassLabel'], 'hold.seatClassLabel'),
        seats: _intValue(json['seats'], 'hold.seats'),
        totalCents: _intValue(json['totalCents'], 'hold.totalCents'),
        expiresAt: _dateValue(json['expiresAt'], 'hold.expiresAt'),
      );
}

class Booking {
  const Booking({
    required this.id,
    required this.sailingId,
    required this.route,
    required this.vessel,
    required this.departsAt,
    required this.seatClass,
    required this.seatClassLabel,
    required this.seats,
    required this.totalCents,
    required this.status,
    required this.version,
    required this.ticketCode,
    required this.createdAt,
    required this.cancelledAt,
  });

  final String id;
  final String sailingId;
  final String route;
  final String vessel;
  final DateTime departsAt;
  final String seatClass;
  final String seatClassLabel;
  final int seats;
  final int totalCents;
  final String status;
  final int version;
  final String ticketCode;
  final DateTime createdAt;
  final DateTime? cancelledAt;

  bool get isCancelled => status == 'cancelled';

  factory Booking.fromJson(Map<String, dynamic> json) => Booking(
        id: _stringValue(json['id'], 'booking.id'),
        sailingId: _stringValue(json['sailingId'], 'booking.sailingId'),
        route: _stringValue(json['route'], 'booking.route'),
        vessel: _stringValue(json['vessel'], 'booking.vessel'),
        departsAt: _dateValue(json['departsAt'], 'booking.departsAt'),
        seatClass: _stringValue(json['seatClass'], 'booking.seatClass'),
        seatClassLabel: _stringValue(json['seatClassLabel'], 'booking.seatClassLabel'),
        seats: _intValue(json['seats'], 'booking.seats'),
        totalCents: _intValue(json['totalCents'], 'booking.totalCents'),
        status: _stringValue(json['status'], 'booking.status'),
        version: _intValue(json['version'], 'booking.version'),
        ticketCode: _stringValue(json['ticketCode'], 'booking.ticketCode'),
        createdAt: _dateValue(json['createdAt'], 'booking.createdAt'),
        cancelledAt: json['cancelledAt'] == null
            ? null
            : _dateValue(json['cancelledAt'], 'booking.cancelledAt'),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'sailingId': sailingId,
        'route': route,
        'vessel': vessel,
        'departsAt': departsAt.toIso8601String(),
        'seatClass': seatClass,
        'seatClassLabel': seatClassLabel,
        'seats': seats,
        'totalCents': totalCents,
        'status': status,
        'version': version,
        'ticketCode': ticketCode,
        'createdAt': createdAt.toIso8601String(),
        'cancelledAt': cancelledAt?.toIso8601String(),
      };
}

class BookingPage {
  const BookingPage({required this.items, required this.nextCursor, required this.total});

  final List<Booking> items;
  final String? nextCursor;
  final int total;

  factory BookingPage.fromJson(Map<String, dynamic> json) => BookingPage(
        items: ((json['items'] as List<dynamic>?) ?? const [])
            .map((item) => Booking.fromJson((item as Map).cast<String, dynamic>()))
            .toList(growable: false),
        nextCursor: json['nextCursor'] as String?,
        total: _intValue(json['total'], 'bookingPage.total'),
      );
}
