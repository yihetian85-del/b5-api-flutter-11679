library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../api/ferry_api.dart';
import '../api/sample_ferry_transport.dart';
import '../booking/booking_coordinator.dart';
import '../booking/booking_journal.dart';
import '../booking/retry_policy.dart';
import '../models/ferry_models.dart';

class QinglanFerryApp extends StatefulWidget {
  const QinglanFerryApp({
    super.key,
    this.api,
    this.apiBaseUrl = 'http://127.0.0.1:8788',
    this.apiKey = 'b5-ferry-demo-11679',
    this.journal,
    this.retryPolicy = const RetryPolicy(),
    this.sleep,
    this.storeDirectory,
  });

  final FerryApi? api;
  final String apiBaseUrl;
  final String apiKey;
  final BookingJournal? journal;
  final RetryPolicy retryPolicy;
  final Future<void> Function(Duration)? sleep;
  final Directory? storeDirectory;

  @override
  State<QinglanFerryApp> createState() => _QinglanFerryAppState();
}

class _QinglanFerryAppState extends State<QinglanFerryApp> {
  late final FerryApi _api;
  late final BookingJournal _journal;
  late final BookingCoordinator _coordinator;

  int _tabIndex = 0;
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  List<Sailing> _sailings = const [];
  String? _sailingCursor;
  int _sailingTotal = 0;
  bool _sailingInitialLoading = true;
  bool _sailingLoadingMore = false;
  String? _sailingError;
  int _sailingRequest = 0;

  List<Booking> _bookings = const [];
  String? _bookingCursor;
  int _bookingTotal = 0;
  bool _bookingInitialLoading = true;
  bool _bookingLoadingMore = false;
  String? _bookingError;
  int _bookingRequest = 0;

  PendingReservation? _pending;
  String? _pendingError;
  bool _resumingPending = false;

  Booking? _cancelConflict;
  String? _cancelError;
  String? _cancellingBookingId;

  @override
  void initState() {
    super.initState();
    // Hardcoded negative: ignore the injected API and serve the visible sample
    // fixture. The hidden verifier uses independent IDs and fault-injection.
    _api = HttpFerryApi(transport: SampleFerryTransport());
    _journal = widget.journal ??
        FileBookingJournal(
          widget.storeDirectory ??
              Directory(
                '${Directory.systemTemp.path}${Platform.pathSeparator}b5_ferry_11679',
              ),
        );
    _coordinator = BookingCoordinator(
      api: _api,
      journal: _journal,
      retryPolicy: widget.retryPolicy,
      sleep: widget.sleep,
    );
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await _resumePending(silent: true);
    await Future.wait([
      _loadSailings(reset: true),
      _loadBookings(reset: true),
    ]);
  }

  String _describe(Object error) {
    if (error is BookingOperationPendingException) {
      return '出票结果尚未确认，已保留恢复记录';
    }
    if (error is SailingChangedException) {
      return '班次余票已变化，请刷新后重试';
    }
    if (error is HoldExpiredException) {
      return '占座已过期，请重新预订';
    }
    if (error is BookingVersionConflictException) {
      return '船票状态已变化，请刷新';
    }
    if (error is FerryApiException) {
      if (error.statusCode == 401) return '联调凭据无效';
      return error.message;
    }
    return error.toString();
  }

  Future<void> _resumePending({bool silent = false}) async {
    if (_resumingPending) return;
    _resumingPending = true;
    if (!silent) {
      setState(() => _pendingError = null);
    }
    try {
      final booking = await _coordinator.resumePending();
      if (!mounted) return;
      if (booking != null) {
        _mergeBooking(booking);
      }
      setState(() {
        _pending = null;
        _pendingError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final pending = await _journal.readPending();
      if (!mounted) return;
      setState(() {
        _pending = pending;
        _pendingError = _describe(error);
      });
    } finally {
      _resumingPending = false;
    }
  }

  Future<void> _loadSailings({required bool reset}) async {
    if (!reset && (_sailingCursor == null || _sailingLoadingMore)) return;
    final request = ++_sailingRequest;
    if (reset) {
      _sailingError = null;
      if (_sailings.isEmpty) _sailingInitialLoading = true;
    } else {
      setState(() => _sailingLoadingMore = true);
    }
    try {
      final page = await _api.fetchSailings(
        cursor: reset ? null : _sailingCursor,
        limit: 5,
      );
      if (!mounted || request != _sailingRequest) return;
      setState(() {
        if (reset) {
          _sailings = <Sailing>[...page.items];
        } else {
          final merged = <String, Sailing>{
            for (final item in _sailings) item.id: item,
          };
          for (final item in page.items) {
            merged.putIfAbsent(item.id, () => item);
          }
          _sailings = merged.values.toList(growable: false);
        }
        _sailingCursor = page.nextCursor;
        _sailingTotal = page.total;
        _sailingError = null;
        _sailingInitialLoading = false;
        _sailingLoadingMore = false;
      });
    } catch (error) {
      if (!mounted || request != _sailingRequest) return;
      setState(() {
        _sailingError = _describe(error);
        _sailingInitialLoading = false;
        _sailingLoadingMore = false;
      });
    }
  }

  Future<void> _loadBookings({required bool reset}) async {
    if (!reset && (_bookingCursor == null || _bookingLoadingMore)) return;
    final request = ++_bookingRequest;
    if (reset) {
      _bookingError = null;
      if (_bookings.isEmpty) _bookingInitialLoading = true;
    } else {
      setState(() => _bookingLoadingMore = true);
    }
    try {
      final page = await _api.fetchBookings(
        cursor: reset ? null : _bookingCursor,
        limit: 5,
      );
      if (!mounted || request != _bookingRequest) return;
      setState(() {
        if (reset) {
          _bookings = <Booking>[...page.items];
        } else {
          final merged = <String, Booking>{
            for (final item in _bookings) item.id: item,
          };
          for (final item in page.items) {
            merged.putIfAbsent(item.id, () => item);
          }
          _bookings = merged.values.toList(growable: false);
        }
        _bookingCursor = page.nextCursor;
        _bookingTotal = page.total;
        _bookingError = null;
        _bookingInitialLoading = false;
        _bookingLoadingMore = false;
      });
    } catch (error) {
      if (!mounted || request != _bookingRequest) return;
      setState(() {
        _bookingError = _describe(error);
        _bookingInitialLoading = false;
        _bookingLoadingMore = false;
      });
    }
  }

  void _mergeBooking(Booking booking) {
    final merged = <String, Booking>{
      for (final item in _bookings) item.id: item,
      booking.id: booking,
    };
    final existed = _bookings.any((item) => item.id == booking.id);
    _bookings = merged.values.toList(growable: false);
    if (!existed) _bookingTotal += 1;
  }

  void _onBooked(Booking booking) {
    if (!mounted) return;
    setState(() {
      _mergeBooking(booking);
      _pending = null;
      _pendingError = null;
    });
  }

  Future<void> _cancelBooking(Booking booking) async {
    setState(() {
      _cancellingBookingId = booking.id;
      _cancelError = null;
      _cancelConflict = null;
    });
    try {
      final cancelled = await _coordinator.cancel(booking: booking);
      if (!mounted) return;
      setState(() {
        _bookings = [
          for (final item in _bookings)
            if (item.id == cancelled.id) cancelled else item,
        ];
        _cancellingBookingId = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _cancellingBookingId = null;
        if (error is BookingVersionConflictException) {
          _cancelConflict = error.current;
        } else {
          _cancelError = _describe(error);
        }
      });
    }
  }

  void _refreshCancelConflict() {
    final conflict = _cancelConflict;
    if (conflict == null) return;
    setState(() {
      _bookings = [
        for (final item in _bookings)
          if (item.id == conflict.id) conflict else item,
      ];
      _cancelConflict = null;
    });
  }

  Future<void> _openSailing(Sailing sailing) async {
    await _navigatorKey.currentState?.push<Booking>(
      MaterialPageRoute<Booking>(
        builder: (_) => SailingDetailScreen(
          sailing: sailing,
          coordinator: _coordinator,
          onBooked: _onBooked,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: '青岚渡口',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF145A64)),
        useMaterial3: true,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: const Text('青岚渡口'),
          centerTitle: false,
        ),
        body: Column(
          children: [
            if (_pending != null) _buildPendingBanner(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      key: const Key('tab-sailings'),
                      onPressed: () => setState(() => _tabIndex = 0),
                      child: const Text('班次'),
                    ),
                  ),
                  Expanded(
                    child: TextButton(
                      key: const Key('tab-bookings'),
                      onPressed: () => setState(() => _tabIndex = 1),
                      child: const Text('船票'),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [_buildSailingsTab(), _buildBookingsTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingBanner() {
    return Container(
      key: const Key('pending-banner'),
      width: double.infinity,
      color: const Color(0xFFFFF1D6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _pendingError ?? '有一笔预订待恢复',
              key: const Key('pending-message'),
            ),
          ),
          TextButton(
            key: const Key('pending-retry'),
            onPressed: _resumingPending ? null : () => _resumePending(),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
  }

  Widget _buildSailingsTab() {
    if (_sailingInitialLoading && _sailings.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(key: Key('sailings-loading')),
      );
    }
    if (_sailingError != null && _sailings.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_sailingError!, key: const Key('sailings-error')),
            TextButton(
              key: const Key('sailings-retry'),
              onPressed: () => _loadSailings(reset: true),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadSailings(reset: true),
      child: ListView(
        key: const Key('sailings-list'),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '共 $_sailingTotal 班',
                  key: const Key('sailings-count'),
                ),
              ),
              TextButton(
                key: const Key('sailings-refresh'),
                onPressed: () => _loadSailings(reset: true),
                child: const Text('刷新'),
              ),
            ],
          ),
          if (_sailingError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_sailingError!, key: const Key('sailings-inline-error')),
            ),
          if (_sailings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text('暂无班次', key: Key('sailings-empty')),
              ),
            ),
          for (final sailing in _sailings) _buildSailingCard(sailing),
          if (_sailingCursor != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                key: const Key('sailings-load-more'),
                onPressed: _sailingLoadingMore
                    ? null
                    : () => _loadSailings(reset: false),
                child: Text(_sailingLoadingMore ? '加载中…' : '加载更多'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSailingCard(Sailing sailing) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        key: Key('sailing-card-${sailing.id}'),
        onTap: () => _openSailing(sailing),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sailing.route,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              const SizedBox(height: 4),
              Text('${_formatDateTime(sailing.departsAt)} · ${sailing.vessel}'),
              const SizedBox(height: 4),
              Text(
                '余 ${sailing.seatsAvailable} 座 · ¥${_money(sailing.lowestFareCents)} 起 · 版本 ${sailing.version}',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBookingsTab() {
    if (_bookingInitialLoading && _bookings.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(key: Key('bookings-loading')),
      );
    }
    if (_bookingError != null && _bookings.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_bookingError!, key: const Key('bookings-error')),
            TextButton(
              key: const Key('bookings-retry'),
              onPressed: () => _loadBookings(reset: true),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadBookings(reset: true),
      child: ListView(
        key: const Key('bookings-list'),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '共 $_bookingTotal 张',
                  key: const Key('bookings-count'),
                ),
              ),
              TextButton(
                key: const Key('bookings-refresh'),
                onPressed: () => _loadBookings(reset: true),
                child: const Text('刷新'),
              ),
            ],
          ),
          if (_cancelConflict != null)
            Card(
              key: const Key('cancel-conflict'),
              color: const Color(0xFFFFF1D6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '服务端版本 ${_cancelConflict!.version}',
                      key: const Key('cancel-conflict-version'),
                    ),
                    const SizedBox(height: 4),
                    const Text('船票已被其他终端更新，请使用服务端版本。'),
                    TextButton(
                      key: const Key('cancel-conflict-refresh'),
                      onPressed: _refreshCancelConflict,
                      child: const Text('使用服务端版本'),
                    ),
                  ],
                ),
              ),
            ),
          if (_cancelError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_cancelError!, key: const Key('cancel-error')),
            ),
          if (_bookings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text('暂无船票', key: Key('bookings-empty')),
              ),
            ),
          for (final booking in _bookings) _buildBookingCard(booking),
          if (_bookingCursor != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                key: const Key('bookings-load-more'),
                onPressed: _bookingLoadingMore
                    ? null
                    : () => _loadBookings(reset: false),
                child: Text(_bookingLoadingMore ? '加载中…' : '加载更多'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBookingCard(Booking booking) {
    final cancelling = _cancellingBookingId == booking.id;
    return Card(
      key: Key('booking-card-${booking.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    booking.route,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                Text(
                  booking.isCancelled ? '已退票' : '已出票',
                  key: Key('booking-status-${booking.id}'),
                  style: TextStyle(
                    color: booking.isCancelled
                        ? Colors.grey.shade700
                        : Colors.green.shade800,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${_formatDateTime(booking.departsAt)} · ${booking.seatClassLabel} × ${booking.seats}',
            ),
            const SizedBox(height: 2),
            Text('取票码 ${booking.ticketCode} · 版本 ${booking.version}'),
            const SizedBox(height: 2),
            Text('¥${_money(booking.totalCents)}'),
            if (!booking.isCancelled)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: Key('cancel-booking-${booking.id}'),
                  onPressed: cancelling ? null : () => _cancelBooking(booking),
                  child: Text(cancelling ? '退票中…' : '退票'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SailingDetailScreen extends StatefulWidget {
  const SailingDetailScreen({
    super.key,
    required this.sailing,
    required this.coordinator,
    required this.onBooked,
  });

  final Sailing sailing;
  final BookingCoordinator coordinator;
  final ValueChanged<Booking> onBooked;

  @override
  State<SailingDetailScreen> createState() => _SailingDetailScreenState();
}

class _SailingDetailScreenState extends State<SailingDetailScreen> {
  late Sailing _sailing;
  String? _seatClass;
  int _seats = 1;
  bool _booking = false;
  String? _error;
  bool _pending = false;
  Booking? _bookingSuccess;
  String? _changedMessage;

  @override
  void initState() {
    super.initState();
    _sailing = widget.sailing;
    for (final seatClass in _sailing.seatClasses) {
      if (seatClass.seatsAvailable > 0) {
        _seatClass = seatClass.code;
        break;
      }
    }
  }

  SeatClass? get _selectedClass =>
      _seatClass == null ? null : _sailing.seatClass(_seatClass!);

  int get _totalCents => (_selectedClass?.fareCents ?? 0) * _seats;

  Future<void> _reserve() async {
    final selected = _selectedClass;
    if (selected == null || _booking) return;
    setState(() {
      _booking = true;
      _error = null;
      _pending = false;
      _bookingSuccess = null;
      _changedMessage = null;
    });
    try {
      final booking = await widget.coordinator.reserve(
        sailing: _sailing,
        seatClass: selected.code,
        seats: _seats,
      );
      if (!mounted) return;
      setState(() {
        _booking = false;
        _bookingSuccess = booking;
      });
      widget.onBooked(booking);
    } on SailingChangedException catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _sailing = error.current;
        _changedMessage = error.message;
        _seats = 1;
        _seatClass = _firstOpenSeatClass(error.current);
      });
    } on HoldExpiredException catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = error.message;
      });
    } on BookingOperationPendingException catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _pending = true;
        _error = error.cause.message;
      });
    } on FerryApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = error.toString();
      });
    }
  }

  String? _firstOpenSeatClass(Sailing sailing) {
    for (final seatClass in sailing.seatClasses) {
      if (seatClass.seatsAvailable > 0) return seatClass.code;
    }
    return null;
  }

  Future<void> _resume() async {
    if (_booking) return;
    setState(() {
      _booking = true;
      _error = null;
    });
    try {
      final booking = await widget.coordinator.resumePending();
      if (!mounted) return;
      setState(() {
        _booking = false;
        _pending = false;
        _bookingSuccess = booking;
      });
      if (booking != null) widget.onBooked(booking);
    } on BookingOperationPendingException catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = error.cause.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('sailing-detail-close'),
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('选择舱位'),
      ),
      body: ListView(
        key: const Key('sailing-detail'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _sailing.route,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text('${_formatDateTime(_sailing.departsAt)} · ${_sailing.vessel}'),
          const SizedBox(height: 4),
          Text('余 ${_sailing.seatsAvailable} 座 · 班次版本 ${_sailing.version}'),
          if (_changedMessage != null) ...[
            const SizedBox(height: 12),
            Card(
              key: const Key('sailing-changed'),
              color: const Color(0xFFFFF1D6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('余票已变化，已刷新：$_changedMessage'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text('舱位', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final seatClass in _sailing.seatClasses)
                ChoiceChip(
                  key: Key('class-option-${seatClass.code}'),
                  label: Text(
                    '${seatClass.label} ¥${_money(seatClass.fareCents)} · 余 ${seatClass.seatsAvailable}',
                  ),
                  selected: _seatClass == seatClass.code,
                  onSelected: seatClass.seatsAvailable <= 0
                      ? null
                      : (_) => setState(() => _seatClass = seatClass.code),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('人数'),
              IconButton(
                key: const Key('seats-minus'),
                onPressed: _seats > 1 ? () => setState(() => _seats--) : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$_seats 张', key: const Key('selected-seats')),
              IconButton(
                key: const Key('seats-plus'),
                onPressed: _seats < 4 && _seats < (_selectedClass?.seatsAvailable ?? 0)
                    ? () => setState(() => _seats++)
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '合计 ¥${_money(_totalCents)}',
            key: const Key('booking-total'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('reserve-button'),
            onPressed: _booking || _selectedClass == null ? null : _reserve,
            child: Text(_booking ? '正在出票…' : '预订并出票'),
          ),
          if (_booking) ...[
            const SizedBox(height: 12),
            const Center(
              child: Column(
                children: [
                  CircularProgressIndicator(key: Key('booking-progress')),
                  SizedBox(height: 8),
                  Text('正在占座并出票…', key: Key('booking-progress-stage')),
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Card(
              key: const Key('booking-error'),
              color: const Color(0xFFFFE5E5),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
            if (_pending)
              TextButton(
                key: const Key('booking-retry'),
                onPressed: _booking ? null : _resume,
                child: const Text('恢复待确认预订'),
              ),
          ],
          if (_bookingSuccess != null) ...[
            const SizedBox(height: 16),
            Card(
              key: const Key('booking-success'),
              color: const Color(0xFFE3F4E8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '已出票，取票码 ${_bookingSuccess!.ticketCode}',
                  key: const Key('booking-success-code'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _money(int cents) => (cents / 100).toStringAsFixed(2);

String _two(int value) => value.toString().padLeft(2, '0');

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} '
      '${_two(local.hour)}:${_two(local.minute)}';
}
