import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'client_rate_driver_page.dart';
import 'package:flutter/services.dart';

class ClientRequestStatusPage extends StatefulWidget {
  final String requestId;

  const ClientRequestStatusPage({super.key, required this.requestId});

  @override
  State<ClientRequestStatusPage> createState() =>
      _ClientRequestStatusPageState();
}

class _ClientRequestStatusPageState extends State<ClientRequestStatusPage> {
  final MapController _mapController = MapController();

  static const String _mapTilerKey = 'UbJoSlbVblnENorlRy1z';

  List<LatLng> _routePoints = [];
  LatLng? _lastRouteStart;
  LatLng? _lastRouteEnd;

  double? _routeDistanceKm;
  double? _routeDurationMin;

  final Distance _distance = const Distance();

  Timer? _routeThrottle;
  Future<void>? _routeFuture;
  LatLng? _lastAutoCenteredClient;
  bool _didAutoCenterClient = false;

  bool _isDone(String currentStatus, String step) {
    const order = <String>[
      'Request Sent',
      'Driver Assigned',
      'Heading to Client',
      'Arrived at Client',
      'Vehicle Loaded',
      'Heading to Destination',
      'Destination Reached',
      'Awaiting Payment Confirmation', // ← ADD THIS
      'Payment Received',
      'Completed',
    ];

    return order.indexOf(currentStatus) >= order.indexOf(step);
  }

 

  bool _isLocationClose(LatLng a, LatLng b, {double meters = 10}) {
    return _distance.as(LengthUnit.Meter, a, b) < meters;
  }

  Future<void> _loadRoute(LatLng start, LatLng end) {
    if (_routeFuture != null) return _routeFuture!;

    _routeFuture = _fetchRoute(start, end);
    return _routeFuture!;
  }

  Future<void> _fetchRoute(LatLng start, LatLng end) async {
    final url =
        'https://router.project-osrm.org/route/v1/driving/'
        '${start.longitude},${start.latitude};'
        '${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson';

    try {
      final response = await http.get(Uri.parse(url));

      if (response.statusCode != 200) return;

      final data = json.decode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List<dynamic>?;

      if (routes == null || routes.isEmpty) return;

      final firstRoute = routes.first as Map<String, dynamic>;
      final geometry = firstRoute['geometry'] as Map<String, dynamic>?;
      final coordinates = geometry?['coordinates'] as List<dynamic>?;

      if (coordinates == null || coordinates.isEmpty) return;

      final distanceMeters = (firstRoute['distance'] as num?)?.toDouble();
      final durationSeconds = (firstRoute['duration'] as num?)?.toDouble();

      final points = coordinates.map<LatLng>((dynamic coord) {
        final pair = coord as List<dynamic>;
        return LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble());
      }).toList();

      if (!mounted) return;

      setState(() {
        _routePoints = points;
        _lastRouteStart = start;
        _lastRouteEnd = end;
        _routeDistanceKm = distanceMeters != null
            ? distanceMeters / 1000
            : null;
        _routeDurationMin = durationSeconds != null
            ? durationSeconds / 60
            : null;
      });
    } catch (e) {
      debugPrint("Route error: $e");
    } finally {
      _routeFuture = null;
    }
  }

  void _maybeLoadRoute(LatLng? start, LatLng end) {
    if (start == null) return;

    if (_lastRouteStart != null &&
        _lastRouteEnd != null &&
        _isLocationClose(_lastRouteStart!, start) &&
        _isLocationClose(_lastRouteEnd!, end)) {
      return;
    }

    _routeThrottle?.cancel();

    _routeThrottle = Timer(const Duration(seconds: 3), () {
      _loadRoute(start, end);
    });
  }


  Future<void> _callDriver(String phone) async {
    if (phone.trim().isEmpty) return;

    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.parse('tel:$phone');
    final launched = await launchUrl(uri);

    if (!launched) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open phone dialer')),
      );
    }
  }


  Future<void> _copyValue(String value, String message) async {
    if (value.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _syncLiveTracking({
    required LatLng clientLocation,
    required LatLng? driverLocation,
    required LatLng? destinationLocation,
    required String status,
  }) {
    final shouldCenterClient = !_didAutoCenterClient ||
        _lastAutoCenteredClient == null ||
        !_isLocationClose(_lastAutoCenteredClient!, clientLocation, meters: 8);

    if (shouldCenterClient) {
      _didAutoCenterClient = true;
      _lastAutoCenteredClient = clientLocation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mapController.move(clientLocation, 13.6);
      });
    }

    if (driverLocation != null) {
      final target =
          status == 'Heading to Destination' && destinationLocation != null
              ? destinationLocation
              : clientLocation;
      _maybeLoadRoute(driverLocation, target);
    } else if (destinationLocation != null &&
        (status == 'Destination Reached' ||
            status == 'Awaiting Payment Confirmation' ||
            status == 'Payment Received' ||
            status == 'Completed')) {
      _maybeLoadRoute(clientLocation, destinationLocation);
    }
  }

  Widget _driverInfoTile({
    required IconData icon,
    required String title,
    required String value,
    Widget? trailing,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.deepPurple, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[trailing],
        ],
      ),
    );
  }


  Widget _buildAssignedDriverCard({
    required String status,
    required String clientName,
    required String problem,
    required String pickupAddress,
    required String destinationAddress,
    required String driverName,
    required String driverEmail,
    required String driverPhone,
    required String driverCcp,
    String driverTruckType = '',
    String driverVehicleNumber = '',
  }) {
    final normalizedClient = clientName.trim();
    final normalizedProblem = problem.trim().isEmpty
        ? 'Roadside assistance request'
        : problem.trim();
    final normalizedDriverName = driverName.trim();
    final normalizedDriverEmail =
        driverEmail.trim() == 'No email provided' ? '' : driverEmail.trim();
    final normalizedDriverPhone = driverPhone.trim();
    final normalizedCcp = driverCcp.trim();
    final normalizedTruckType = driverTruckType.trim();
    final normalizedVehicleNumber = driverVehicleNumber.trim();

    final hasDriver = status != 'Request Sent' && normalizedDriverName.isNotEmpty;

    final phaseText = status == 'Completed'
        ? 'Service completed successfully'
        : status == 'Awaiting Payment Confirmation'
            ? 'Waiting for payment confirmation'
            : status == 'Destination Reached'
                ? 'Driver reached the destination'
                : status == 'Heading to Destination'
                    ? 'Heading to destination'
                    : status == 'Heading to Client'
                        ? 'Your driver is on the way'
                        : status == 'Driver Assigned'
                            ? 'Driver assigned successfully'
                            : 'We are matching your request';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF5A2DFF), Color(0xFFC225FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.deepPurple.withValues(alpha: 0.20),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        status,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timelapse_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              phaseText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.local_shipping_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (normalizedClient.isNotEmpty)
            Text(
              normalizedClient,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 4),
          Text(
            normalizedProblem,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.person_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasDriver ? 'Assigned Driver' : 'Driver Information',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        hasDriver ? normalizedDriverName : 'Waiting for assignment',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (normalizedDriverPhone.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          normalizedDriverPhone,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _topInfoRow(Icons.location_on_outlined, pickupAddress),
          const SizedBox(height: 10),
          _topInfoRow(Icons.flag_outlined, destinationAddress),
          if (hasDriver) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (normalizedDriverPhone.isNotEmpty)
                  Expanded(
                    child: InkWell(
                      onTap: () => _callDriver(normalizedDriverPhone),
                      borderRadius: BorderRadius.circular(16),
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.call_rounded,
                              color: Colors.green.shade700,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Call Driver',
                              style: TextStyle(
                                color: Colors.green.shade700,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (normalizedDriverPhone.isNotEmpty &&
                    (normalizedDriverEmail.isNotEmpty ||
                        normalizedCcp.isNotEmpty ||
                        normalizedTruckType.isNotEmpty ||
                        normalizedVehicleNumber.isNotEmpty))
                  const SizedBox(width: 10),
                if (normalizedDriverEmail.isNotEmpty ||
                    normalizedCcp.isNotEmpty ||
                    normalizedTruckType.isNotEmpty ||
                    normalizedVehicleNumber.isNotEmpty)
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) {
                            return Container(
                              padding: const EdgeInsets.fromLTRB(
                                18,
                                18,
                                18,
                                24,
                              ),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(28),
                                ),
                              ),
                              child: SafeArea(
                                top: false,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Center(
                                      child: Container(
                                        width: 44,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade300,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    const Text(
                                      'Driver Details',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    if (normalizedDriverPhone.isNotEmpty)
                                      _driverInfoTile(
                                        icon: Icons.phone_outlined,
                                        title: 'Phone Number',
                                        value: normalizedDriverPhone,
                                        trailing: IconButton(
                                          icon: const Icon(
                                            Icons.call,
                                            color: Colors.green,
                                          ),
                                          onPressed: () => _callDriver(
                                            normalizedDriverPhone,
                                          ),
                                        ),
                                      ),
                                    if (normalizedDriverEmail.isNotEmpty)
                                      _driverInfoTile(
                                        icon: Icons.email_outlined,
                                        title: 'Email Address',
                                        value: normalizedDriverEmail,
                                        trailing: IconButton(
                                          icon: const Icon(
                                            Icons.copy,
                                            color: Colors.deepPurple,
                                          ),
                                          onPressed: () => _copyValue(
                                            normalizedDriverEmail,
                                            'Email copied!',
                                          ),
                                        ),
                                      ),
                                    if (normalizedTruckType.isNotEmpty)
                                      _driverInfoTile(
                                        icon: Icons.local_shipping_outlined,
                                        title: 'Truck Type',
                                        value: normalizedTruckType,
                                      ),
                                    if (normalizedVehicleNumber.isNotEmpty)
                                      _driverInfoTile(
                                        icon: Icons.pin_outlined,
                                        title: 'Vehicle Number',
                                        value: normalizedVehicleNumber,
                                      ),
                                    if (normalizedCcp.isNotEmpty)
                                      _driverInfoTile(
                                        icon: Icons.account_balance_wallet_outlined,
                                        title: 'CCP Number',
                                        value: normalizedCcp,
                                        trailing: IconButton(
                                          icon: const Icon(
                                            Icons.copy,
                                            color: Colors.deepPurple,
                                          ),
                                          onPressed: () => _copyValue(
                                            normalizedCcp,
                                            'CCP copied!',
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'More Details',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    _routeThrottle?.cancel();
    super.dispose();
  }

  void _centerOnClient(LatLng clientLocation) {
    _mapController.move(clientLocation, 15);
  }

  void _centerOnDriver(LatLng? driverLocation) {
    if (driverLocation != null) {
      _mapController.move(driverLocation, 15);
    }
  }

  void _centerOnDestination(LatLng? destinationLocation) {
    if (destinationLocation != null) {
      _mapController.move(destinationLocation, 15);
    }
  }

  void _zoomIn() {
    _mapController.move(
      _mapController.camera.center,
      _mapController.camera.zoom + 1,
    );
  }

  void _zoomOut() {
    _mapController.move(
      _mapController.camera.center,
      _mapController.camera.zoom - 1,
    );
  }


  Widget _routeInfoCard() {
    if (_routeDistanceKm == null && _routeDurationMin == null) {
      return const SizedBox.shrink();
    }

    final distanceText = _routeDistanceKm != null
        ? '${_routeDistanceKm!.toStringAsFixed(1)} km'
        : '--';

    final etaText = _routeDurationMin != null
        ? '${_routeDurationMin!.round()} min'
        : '--';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                const Icon(Icons.route, color: Colors.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    distanceText,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                const Icon(Icons.access_time, color: Colors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    etaText,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep(String text, bool active) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(
            active ? Icons.check_circle : Icons.radio_button_unchecked,
            color: active ? Colors.green : Colors.grey,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
        ],
      ),
    );
  }

  Widget _topInfoRow(IconData icon, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapCircleButton({
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Ink(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            icon,
            color: onTap == null ? Colors.grey : Colors.deepPurple,
            size: 22,
          ),
        ),
      ),
    );
  }
// 👇 هنا تحط الدالة
Future<void> _deleteRequest() async {
  final confirm = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Cancel Request'),
      content: const Text(
        'Are you sure you want to cancel this request?\nThis action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('No'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Yes, Cancel'),
        ),
      ],
    ),
  );

  if (confirm == true) {
    await FirebaseFirestore.instance
        .collection('requests')
        .doc(widget.requestId)
        .delete();

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Request cancelled successfully'),
        backgroundColor: Colors.red,
      ),
    );

    Navigator.pop(context);
  }
}

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: const Text('Request Status'),
        backgroundColor: Colors.grey.shade100,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: true,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('requests')
            .doc(widget.requestId)
            .snapshots(),
        builder: (context, snapshot) {
          // ✅ Handle connection state
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          // ✅ Handle errors
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 16),
                  Text('Error: ${snapshot.error}'),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    child: const Text('Go Back'),
                  ),
                ],
              ),
            );
          }

          // ✅ Handle no data
          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(child: Text('Request not found'));
          }

          // ✅ Safe data extraction with null checks
          final data = snapshot.data!.data();
          if (data == null) {
            return const Center(child: Text('Request data is null'));
          }

          final status = (data['status'] as String?) ?? 'Unknown';
          final hasReviewed = (data['hasReviewed'] as bool?) ?? false;
          final driverId = data['driverId'] as String?;
          final driverName = data['driverName'] as String? ?? 'Driver';
          final paymentMethod = data['paymentMethod'] as String?;
          final driverCcp = data['driverCcp'] as String? ?? '';
          final driverEmail =
              (data['driverEmail'] as String?) ?? 'No email provided';
          final driverPhone = (data['driverPhone'] as String?) ?? '';
          final driverTruckType = (data['driverTruckType'] as String?) ??
              (data['truckType'] as String?) ??
              '';
          final driverVehicleNumber =
              (data['driverVehicleNumber'] as String?) ??
              (data['vehicleNumber'] as String?) ??
              '';

          // Rest of your code...

          final latitude = (data['latitude'] is num)
              ? (data['latitude'] as num).toDouble()
              : 36.75;
          final longitude = (data['longitude'] is num)
              ? (data['longitude'] as num).toDouble()
              : 3.06;

          final driverLat = (data['driverLat'] is num)
              ? (data['driverLat'] as num).toDouble()
              : null;
          final driverLng = (data['driverLng'] is num)
              ? (data['driverLng'] as num).toDouble()
              : null;

          final destinationLat = (data['destinationLat'] is num)
              ? (data['destinationLat'] as num).toDouble()
              : null;
          final destinationLng = (data['destinationLng'] is num)
              ? (data['destinationLng'] as num).toDouble()
              : null;

          final address = (data['address'] as String?) ?? 'Unknown location';
          final destinationAddress =
              (data['destinationAddress'] as String?) ?? 'No destination';

          final LatLng clientLocation = LatLng(latitude, longitude);
          final LatLng? driverLocation = (driverLat != null && driverLng != null)
              ? LatLng(driverLat, driverLng)
              : null;
          final LatLng? destinationLocation =
              (destinationLat != null && destinationLng != null)
              ? LatLng(destinationLat, destinationLng)
              : null;
          _syncLiveTracking(
            clientLocation: clientLocation,
            driverLocation: driverLocation,
            destinationLocation: destinationLocation,
            status: status,
          );

          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(
              children: [
                _buildAssignedDriverCard(
                  status: status,
                  clientName: (data['fullName'] as String?) ?? '',
                  problem: (data['problem'] as String?) ?? '',
                  pickupAddress: address,
                  destinationAddress: destinationAddress,
                  driverName: driverName,
                  driverEmail: driverEmail,
                  driverPhone: driverPhone,
                  driverCcp: driverCcp,
                  driverTruckType: driverTruckType,
                  driverVehicleNumber: driverVehicleNumber,
                ),
                const SizedBox(height: 18),

                Container(
                  height: 320,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: clientLocation,
                          initialZoom: 15,
                          interactionOptions: const InteractionOptions(
                            flags: InteractiveFlag.all,
                          ),
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://api.maptiler.com/maps/streets/{z}/{x}/{y}.png?key=$_mapTilerKey',
                            userAgentPackageName: 'com.example.app',
                          ),
                          if (_routePoints.isNotEmpty)
                            PolylineLayer(
                              polylines: [
                                Polyline(
                                  points: _routePoints,
                                  strokeWidth: 5,
                                  color: Colors.blue,
                                ),
                              ],
                            ),
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: clientLocation,
                                width: 60,
                                height: 60,
                                child: const Icon(
                                  Icons.location_pin,
                                  color: Colors.red,
                                  size: 42,
                                ),
                              ),
                              if (driverLocation != null)
                                Marker(
                                  point: driverLocation,
                                  width: 56,
                                  height: 56,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.blue,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.18,
                                          ),
                                          blurRadius: 8,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      '🚚',
                                      style: TextStyle(fontSize: 24),
                                    ),
                                  ),
                                ),
                              if (destinationLocation != null)
                                Marker(
                                  point: destinationLocation,
                                  width: 52,
                                  height: 52,
                                  child: const Icon(
                                    Icons.flag_circle,
                                    color: Colors.green,
                                    size: 32,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Column(
                          children: [
                            _mapCircleButton(
                              icon: Icons.my_location,
                              onTap: () => _centerOnClient(clientLocation),
                            ),
                            const SizedBox(height: 10),
                            _mapCircleButton(
                              icon: Icons.local_shipping,
                              onTap: driverLocation == null
                                  ? null
                                  : () => _centerOnDriver(driverLocation),
                            ),
                            const SizedBox(height: 10),
                            _mapCircleButton(
                              icon: Icons.flag,
                              onTap: destinationLocation == null
                                  ? null
                                  : () => _centerOnDestination(
                                      destinationLocation,
                                    ),
                            ),
                            const SizedBox(height: 10),
                            _mapCircleButton(icon: Icons.add, onTap: _zoomIn),
                            const SizedBox(height: 10),
                            _mapCircleButton(
                              icon: Icons.remove,
                              onTap: _zoomOut,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

// ✅ زر حذف الطلب قبل قبول أي Driver
if (status == 'Request Sent')
  Align(
    alignment: Alignment.centerRight,
    child: IconButton(
      icon: const Icon(
        Icons.delete_outline,
        color: Colors.red,
        size: 30,
      ),
      onPressed: _deleteRequest,
    ),
  ),

_routeInfoCard(),
                const SizedBox(height: 16),
                if (status != 'Completed')
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: driverLocation != null
                          ? Colors.blue.withValues(alpha: 0.08)
                          : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          driverLocation != null
                              ? Icons.local_shipping
                              : Icons.info_outline,
                          color: driverLocation != null
                              ? Colors.blue
                              : Colors.grey,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            driverLocation != null
                                ? 'Your assistance truck is being tracked live.'
                                : 'Waiting for driver location...',
                            style: TextStyle(
                              color: driverLocation != null
                                  ? Colors.blue
                                  : Colors.grey.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 16),

                // Review Section - Show when service is completed
                // ========== PAYMENT CONFIRMATION SECTION ==========
                if (status == 'Destination Reached' ||
                    status == 'Awaiting Payment Confirmation')
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.orange.shade300),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.payment, color: Colors.orange.shade700),
                            const SizedBox(width: 12),
                            const Text(
                              'Payment Required',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.brown,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // Payment info for Baridimob
                        if (paymentMethod == 'baridimob')
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Column(
                              children: [
                                // CCP Row
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Driver\'s CCP Number:',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            driverCcp.isNotEmpty ? driverCcp : 'No CCP provided',
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.copy,
                                        color: Colors.deepPurple,
                                      ),
                                      onPressed: () async {
                                        if (driverCcp.isNotEmpty) {
                                          await _copyValue(
                                            driverCcp,
                                            'CCP copied!',
                                          );
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Divider(),
                                const SizedBox(height: 12),
                                // Email Row
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Driver\'s Email:',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            driverEmail,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.copy,
                                        color: Colors.deepPurple,
                                      ),
                                      onPressed: () async {
                                        await _copyValue(
                                          driverEmail,
                                          'Email copied!',
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        else
                          const Text(
                            'Please pay cash to the driver',
                            style: TextStyle(fontSize: 14),
                          ),

                        const SizedBox(height: 16),

                        // Confirm Payment Button
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (dialogContext) => AlertDialog(
                                  title: const Text('Confirm Payment'),
                                  content: Text(
                                    paymentMethod == 'baridimob'
                                        ? 'Have you sent the payment to CCP: $driverCcp?'
                                        : 'Have you paid the driver in cash?',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, false),
                                      child: const Text('No'),
                                    ),
                                    ElevatedButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, true),
                                      child: const Text('Yes, I Paid'),
                                    ),
                                  ],
                                ),
                              );

                              if (confirmed == true) {
                                
                                await FirebaseFirestore.instance
                                    .collection('requests')
                                    .doc(widget.requestId)
                                    .update({
                                      'clientPaymentConfirmed': true,
                                      'clientPaymentConfirmedAt':
                                          FieldValue.serverTimestamp(),
                                    });
                                if (!context.mounted) return;
                                final messenger =
                                    ScaffoldMessenger.of(context);

                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Payment confirmed! Waiting for driver to verify receipt.',
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                              }
                            },
                            child: const Text(
                              'I Have Made the Payment',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // ========== EXISTING REVIEW SECTION (DO NOT DELETE) ==========
                // Review Section - Show when service is completed
                if (status == 'Completed' && !hasReviewed && driverId != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.amber.shade100, Colors.orange.shade50],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.amber.shade300),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => ClientRateDriverPage(
                                driverId: driverId,
                                requestId: widget.requestId,
                                driverName: driverName,
                              ),
                            ),
                          );

                          if (mounted) {
                            setState(() {});
                          }
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.amber,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.star_rate,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Rate Your Driver',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.brown,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Help other clients by sharing your experience with $driverName',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.brown.shade700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios,
                                color: Colors.brown.shade700,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                // Show thank you message if already reviewed
                if (status == 'Completed' && hasReviewed)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.green.shade200),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.thumb_up, color: Colors.green.shade700),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Thank you for reviewing your driver!',
                            style: TextStyle(
                              color: Colors.green.shade800,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                Theme(
                  data: Theme.of(
                    context,
                  ).copyWith(dividerColor: Colors.transparent),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: ExpansionTile(
                      title: const Text(
                        'Service Timeline',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('Tap to view progress steps'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      children: [
                        _buildStep(
                          'Request Sent',
                          _isDone(status, 'Request Sent'),
                        ),
                        _buildStep(
                          'Driver Assigned',
                          _isDone(status, 'Driver Assigned'),
                        ),
                        _buildStep(
                          'Heading to Client',
                          _isDone(status, 'Heading to Client'),
                        ),
                        _buildStep(
                          'Arrived at Client',
                          _isDone(status, 'Arrived at Client'),
                        ),
                        _buildStep(
                          'Vehicle Loaded',
                          _isDone(status, 'Vehicle Loaded'),
                        ),
                        _buildStep(
                          'Heading to Destination',
                          _isDone(status, 'Heading to Destination'),
                        ),
                        _buildStep(
                          // ← NEW
                          'Destination Reached',
                          _isDone(status, 'Destination Reached'),
                        ),
                        _buildStep(
                          'Awaiting Payment Confirmation',
                          _isDone(status, 'Awaiting Payment Confirmation'),
                        ), // ← ADD THIS
                        _buildStep(
                          // ← NEW
                          'Payment Received',
                          _isDone(status, 'Payment Received'),
                        ),
                        _buildStep('Completed', _isDone(status, 'Completed')),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
