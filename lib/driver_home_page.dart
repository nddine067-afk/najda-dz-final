import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import 'auth/driver_login_page.dart';
import 'driver_service_area_picker_page.dart';
import 'service_progress_page.dart';

class DriverHomePage extends StatefulWidget {
  const DriverHomePage({super.key});

  @override
  State<DriverHomePage> createState() => _DriverHomePageState();
}

class _DriverHomePageState extends State<DriverHomePage> {
  final String? currentDriverId = FirebaseAuth.instance.currentUser?.uid;

  bool _isLoadingDriverData = true;
  bool _isUpdatingCoverageCenter = false;

  String _driverName = 'Driver';
  String _username = '';
  String _phone = '';
  String _wilaya = '';
  String _truckType = '';
  String _truckPlate = '';
  String _approvalStatus = '';
  String _truckPhotoUrl = '';
  String _documentsPhotoUrl = '';

  String _serviceAreaMode = 'live';
  String _coverageAddress = 'Coverage center not set';

  double? _serviceCenterLat;
  double? _serviceCenterLng;
  double _serviceRadiusKm = 20;

  late final Stream<QuerySnapshot> _requestsStream;

  @override
  void initState() {
    super.initState();

    _requestsStream = FirebaseFirestore.instance
        .collection('requests')
        .orderBy('createdAt', descending: true)
        .snapshots();

    _loadDriverProfile();
  }

  Future<void> _loadDriverProfile() async {
    if (currentDriverId == null) return;

    try {
      final driverDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentDriverId)
          .get();

      final data = driverDoc.data();

      if (data != null) {
        final fullName = (data['fullName'] ?? 'Driver').toString().trim();

        if (!mounted) return;
        setState(() {
          _driverName = fullName.isEmpty ? 'Driver' : fullName;
          _username = (data['username'] ?? '').toString().trim();
          _phone = (data['phone'] ?? '').toString().trim();
          _wilaya = (data['wilaya'] ?? '').toString().trim();
          _truckType = (data['truckType'] ?? '').toString().trim();
          _truckPlate = (data['truckPlate'] ?? '').toString().trim();
          _approvalStatus = (data['approvalStatus'] ?? '').toString().trim();
          _truckPhotoUrl = (data['truckPhotoUrl'] ?? '').toString().trim();
          _documentsPhotoUrl = (data['documentsPhotoUrl'] ?? '')
              .toString()
              .trim();

          final savedMode = (data['serviceAreaMode'] ?? 'live')
              .toString()
              .trim();
          _serviceAreaMode = savedMode.isEmpty ? 'live' : savedMode;

          final savedAddress =
              (data['coverageAddress'] ?? 'Coverage center not set')
                  .toString()
                  .trim();
          _coverageAddress = savedAddress.isEmpty
              ? 'Coverage center not set'
              : savedAddress;

          _serviceCenterLat = (data['serviceCenterLat'] as num?)?.toDouble();
          _serviceCenterLng = (data['serviceCenterLng'] as num?)?.toDouble();
          _serviceRadiusKm =
              (data['serviceRadiusKm'] as num?)?.toDouble() ?? 20;

          _isLoadingDriverData = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _isLoadingDriverData = false;
        });
      }
    } catch (e) {
      debugPrint('Failed to load driver profile: $e');
      if (!mounted) return;
      setState(() {
        _isLoadingDriverData = false;
      });
    }
  }

  Future<void> _saveCoverageZone({
    required String mode,
    double? lat,
    double? lng,
    required String address,
    required double radiusKm,
    bool showSuccess = false,
  }) async {
    if (currentDriverId == null) return;

    try {
      final payload = <String, dynamic>{
        'serviceAreaMode': mode,
        'coverageAddress': address,
        'serviceRadiusKm': radiusKm,
        'locationUpdatedAt': FieldValue.serverTimestamp(),
      };

      if (lat != null) {
        payload['serviceCenterLat'] = lat;
      }
      if (lng != null) {
        payload['serviceCenterLng'] = lng;
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentDriverId)
          .set(payload, SetOptions(merge: true));

      if (showSuccess) {
        _showSnackBar('Coverage zone updated');
      }
    } catch (e) {
      _showSnackBar('Failed to save coverage zone');
    }
  }

  Future<void> _saveRadiusOnlySilently(double radiusKm) async {
    if (currentDriverId == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentDriverId)
          .set({'serviceRadiusKm': radiusKm}, SetOptions(merge: true));
    } catch (e) {
      _showSnackBar('Failed to update radius');
    }
  }

  Future<void> _updateRadius(double radiusKm) async {
    if (_serviceRadiusKm == radiusKm) return;

    if (!mounted) return;
    setState(() {
      _serviceRadiusKm = radiusKm;
    });

    await _saveRadiusOnlySilently(radiusKm);
  }

  Future<void> _setAllZoneMode() async {
    if (_serviceAreaMode == 'all') return;

    if (!mounted) return;
    setState(() {
      _serviceAreaMode = 'all';
      _coverageAddress = 'All zones';
    });

    await _saveCoverageZone(
      mode: 'all',
      lat: _serviceCenterLat,
      lng: _serviceCenterLng,
      address: 'All zones',
      radiusKm: _serviceRadiusKm,
      showSuccess: true,
    );
  }

  Future<void> _setCenterZoneMode() async {
    if (_serviceAreaMode == 'custom' || _serviceAreaMode == 'live') {
      if (_coverageAddress.trim().isNotEmpty &&
          _coverageAddress.trim() != 'All zones') {
        return;
      }
    }

    if (_serviceCenterLat == null || _serviceCenterLng == null) {
      await _useMyCurrentLocationAsCoverageCenter();
      return;
    }

    final newMode = _serviceAreaMode == 'live' ? 'live' : 'custom';

    if (!mounted) return;
    setState(() {
      _serviceAreaMode = newMode;
      if (_coverageAddress == 'All zones') {
        _coverageAddress =
            'Lat ${_serviceCenterLat!.toStringAsFixed(5)}, Lng ${_serviceCenterLng!.toStringAsFixed(5)}';
      }
    });

    await _saveCoverageZone(
      mode: newMode,
      lat: _serviceCenterLat,
      lng: _serviceCenterLng,
      address: _coverageAddress,
      radiusKm: _serviceRadiusKm,
      showSuccess: true,
    );
  }

  Future<void> _useMyCurrentLocationAsCoverageCenter() async {
    if (currentDriverId == null) return;

    setState(() {
      _isUpdatingCoverageCenter = true;
    });

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _showSnackBar('Location services are disabled');
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _showSnackBar('Location permission is required');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      final address =
          'Lat ${position.latitude.toStringAsFixed(5)}, Lng ${position.longitude.toStringAsFixed(5)}';

      if (!mounted) return;
      setState(() {
        _serviceAreaMode = 'live';
        _serviceCenterLat = position.latitude;
        _serviceCenterLng = position.longitude;
        _coverageAddress = address;
      });

      await _saveCoverageZone(
        mode: 'live',
        lat: position.latitude,
        lng: position.longitude,
        address: address,
        radiusKm: _serviceRadiusKm,
        showSuccess: true,
      );
    } catch (e) {
      _showSnackBar('Failed to get your current location');
    } finally {
      if (mounted) {
        setState(() {
          _isUpdatingCoverageCenter = false;
        });
      }
    }
  }

  Future<void> _pickCoverageCenterOnMap() async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const DriverServiceAreaPickerPage()),
    );

    if (result == null) return;

    final lat = (result['lat'] as num?)?.toDouble();
    final lng = (result['lng'] as num?)?.toDouble();
    final address = (result['address'] ?? 'Custom selected area').toString();

    if (lat == null || lng == null) return;

    setState(() {
      _isUpdatingCoverageCenter = true;
      _serviceAreaMode = 'custom';
      _serviceCenterLat = lat;
      _serviceCenterLng = lng;
      _coverageAddress = address;
    });

    try {
      await _saveCoverageZone(
        mode: 'custom',
        lat: lat,
        lng: lng,
        address: address,
        radiusKm: _serviceRadiusKm,
        showSuccess: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isUpdatingCoverageCenter = false;
        });
      }
    }
  }

  Future<void> _saveDriverInfo({
    required String fullName,
    required String username,
    required String phone,
    required String wilaya,
    required String truckType,
    required String truckPlate,
  }) async {
    if (currentDriverId == null) return;

    await FirebaseFirestore.instance
        .collection('users')
        .doc(currentDriverId)
        .set({
          'fullName': fullName.trim(),
          'username': username.trim().toLowerCase(),
          'phone': phone.trim(),
          'wilaya': wilaya.trim(),
          'truckType': truckType.trim(),
          'truckPlate': truckPlate.trim(),
        }, SetOptions(merge: true));

    if (!mounted) return;
    setState(() {
      _driverName = fullName.trim().isEmpty ? 'Driver' : fullName.trim();
      _username = username.trim().toLowerCase();
      _phone = phone.trim();
      _wilaya = wilaya.trim();
      _truckType = truckType.trim();
      _truckPlate = truckPlate.trim();
    });

    _showSnackBar('Driver information updated');
  }

  Future<void> _showDriverProfileSheet() async {
    final fullNameController = TextEditingController(text: _driverName);
    final usernameController = TextEditingController(text: _username);
    final phoneController = TextEditingController(text: _phone);
    final wilayaController = TextEditingController(text: _wilaya);
    final truckTypeController = TextEditingController(text: _truckType);
    final truckPlateController = TextEditingController(text: _truckPlate);

    bool isEditing = false;
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final bottomInset = MediaQuery.of(context).viewInsets.bottom;

            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFFF7F6FB),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 16),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 46,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade400,
                            borderRadius: BorderRadius.circular(40),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Colors.deepPurple, Color(0xFF8E24AA)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 30,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.16,
                                ),
                                backgroundImage:
                                    _truckPhotoUrl.trim().isNotEmpty
                                    ? NetworkImage(_truckPhotoUrl)
                                    : null,
                                child: _truckPhotoUrl.trim().isEmpty
                                    ? const Icon(
                                        Icons.local_shipping_outlined,
                                        color: Colors.white,
                                        size: 28,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _driverName,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _truckType.isEmpty
                                          ? 'Driver profile'
                                          : _truckType,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        _sheetBadge(
                                          text: _approvalStatus.isEmpty
                                              ? 'Driver'
                                              : _approvalStatus,
                                          bg: Colors.white.withValues(
                                            alpha: 0.16,
                                          ),
                                          fg: Colors.white,
                                        ),
                                        if (_wilaya.trim().isNotEmpty)
                                          _sheetBadge(
                                            text: _wilaya,
                                            bg: Colors.white.withValues(
                                              alpha: 0.16,
                                            ),
                                            fg: Colors.white,
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  setSheetState(() {
                                    isEditing = !isEditing;
                                  });
                                },
                                icon: Icon(
                                  isEditing
                                      ? Icons.visibility_outlined
                                      : Icons.edit_outlined,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _sheetInfoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sheetSectionTitle('Driver information'),
                              const SizedBox(height: 14),
                              if (!isEditing) ...[
                                _sheetLine(
                                  Icons.person_outline,
                                  'Full Name',
                                  _driverName,
                                ),
                                _sheetLine(
                                  Icons.alternate_email,
                                  'Username',
                                  _username,
                                ),
                                _sheetLine(
                                  Icons.phone_outlined,
                                  'Phone',
                                  _phone,
                                ),
                                _sheetLine(
                                  Icons.map_outlined,
                                  'Wilaya',
                                  _wilaya,
                                ),
                                _sheetLine(
                                  Icons.local_shipping_outlined,
                                  'Truck Type',
                                  _truckType,
                                ),
                                _sheetLine(
                                  Icons.pin_outlined,
                                  'Truck Plate',
                                  _truckPlate,
                                ),
                              ] else ...[
                                _profileField(
                                  controller: fullNameController,
                                  label: 'Full Name',
                                  icon: Icons.person_outline,
                                ),
                                const SizedBox(height: 12),
                                _profileField(
                                  controller: usernameController,
                                  label: 'Username',
                                  icon: Icons.alternate_email,
                                ),
                                const SizedBox(height: 12),
                                _profileField(
                                  controller: phoneController,
                                  label: 'Phone',
                                  icon: Icons.phone_outlined,
                                ),
                                const SizedBox(height: 12),
                                _profileField(
                                  controller: wilayaController,
                                  label: 'Wilaya',
                                  icon: Icons.map_outlined,
                                ),
                                const SizedBox(height: 12),
                                _profileField(
                                  controller: truckTypeController,
                                  label: 'Truck Type',
                                  icon: Icons.local_shipping_outlined,
                                ),
                                const SizedBox(height: 12),
                                _profileField(
                                  controller: truckPlateController,
                                  label: 'Truck Plate',
                                  icon: Icons.pin_outlined,
                                ),
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: isSaving
                                        ? null
                                        : () async {
                                            if (fullNameController.text
                                                    .trim()
                                                    .isEmpty ||
                                                usernameController.text
                                                    .trim()
                                                    .isEmpty ||
                                                phoneController.text
                                                    .trim()
                                                    .isEmpty ||
                                                wilayaController.text
                                                    .trim()
                                                    .isEmpty ||
                                                truckTypeController.text
                                                    .trim()
                                                    .isEmpty ||
                                                truckPlateController.text
                                                    .trim()
                                                    .isEmpty) {
                                              _showSnackBar(
                                                'Please fill in all fields',
                                              );
                                              return;
                                            }

                                            setSheetState(() {
                                              isSaving = true;
                                            });

                                            try {
                                              await _saveDriverInfo(
                                                fullName:
                                                    fullNameController.text,
                                                username:
                                                    usernameController.text,
                                                phone: phoneController.text,
                                                wilaya: wilayaController.text,
                                                truckType:
                                                    truckTypeController.text,
                                                truckPlate:
                                                    truckPlateController.text,
                                              );
                                              if (context.mounted) {
                                                setSheetState(() {
                                                  isEditing = false;
                                                });
                                              }
                                            } catch (e) {
                                              _showSnackBar(
                                                'Failed to update driver information',
                                              );
                                            } finally {
                                              if (context.mounted) {
                                                setSheetState(() {
                                                  isSaving = false;
                                                });
                                              }
                                            }
                                          },
                                    icon: isSaving
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.2,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    Colors.white,
                                                  ),
                                            ),
                                          )
                                        : const Icon(
                                            Icons.save_outlined,
                                            color: Colors.white,
                                          ),
                                    label: const Text(
                                      'Save Changes',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.deepPurple,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _sheetInfoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sheetSectionTitle('Driver documents'),
                              const SizedBox(height: 12),
                              _sheetMiniDocumentTile(
                                icon: Icons.local_shipping_outlined,
                                title: 'Truck photo',
                                value: _truckPhotoUrl.trim().isEmpty
                                    ? 'Not uploaded'
                                    : 'Uploaded',
                              ),
                              const SizedBox(height: 10),
                              _sheetMiniDocumentTile(
                                icon: Icons.description_outlined,
                                title: 'Documents photo',
                                value: _documentsPhotoUrl.trim().isEmpty
                                    ? 'Not uploaded'
                                    : 'Uploaded',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    fullNameController.dispose();
    usernameController.dispose();
    phoneController.dispose();
    wilayaController.dispose();
    truckTypeController.dispose();
    truckPlateController.dispose();
  }

  Future<void> _logout(BuildContext context) async {
    await FirebaseAuth.instance.signOut();

    if (!context.mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const DriverLoginPage()),
      (_) => false,
    );
  }

  Future<void> _callClient(String phone) async {
    final cleanedPhone = phone.replaceAll(' ', '').trim();

    if (cleanedPhone.isEmpty) {
      _showSnackBar('Client phone number is not available');
      return;
    }

    final uri = Uri.parse('tel:$cleanedPhone');

    final success = await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!success) {
      _showSnackBar('Could not open phone dialer on this device');
    }
  }

  Future<void> _openMission({
    required BuildContext context,
    required String docId,
  }) async {
    try {
      final currentDriver = FirebaseAuth.instance.currentUser;

      if (currentDriver == null) {
        _showSnackBar('Driver not logged in');
        return;
      }

      final currentDriverId = currentDriver.uid;

      final requestRef = FirebaseFirestore.instance
          .collection('requests')
          .doc(docId);

      // 🔥 Use transaction to avoid multiple drivers taking same request
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final snapshot = await transaction.get(requestRef);

        if (!snapshot.exists) {
          throw Exception("Request not found");
        }

        final data = snapshot.data() as Map<String, dynamic>;

        final existingDriver = data['driverId'];
        final status = (data['status'] ?? 'Request Sent').toString();

        // 🚫 Already taken by another driver
        if (existingDriver != null && existingDriver != currentDriverId) {
          throw Exception("This request has already been taken");
        }

        // ✅ Assign driver if not yet assigned
        if (status == 'Request Sent' && existingDriver == null) {
          final driverDoc = await FirebaseFirestore.instance
              .collection('users')
              .doc(currentDriverId)
              .get();

          final driverData = driverDoc.data();

          final driverName =
    (driverData?['fullName'] as String?)?.trim() ?? 'Driver';

final driverEmail = (driverData?['email'] as String?)?.trim() ?? '';
final driverPhone = (driverData?['phone'] as String?)?.trim() ?? '';
final driverTruckType = (driverData?['truckType'] as String?)?.trim() ?? '';

transaction.update(requestRef, {
  'status': 'Driver Assigned',
  'driverId': currentDriverId,
  'driverName': driverName.isEmpty ? 'Driver' : driverName,
  'driverEmail': driverEmail,
  'driverPhone': driverPhone,
  'driverTruckType': driverTruckType,
});
        }
      });

      if (!context.mounted) return;

      // ✅ Navigate after successful assignment
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ServiceProgressPage(requestId: docId),
        ),
      );
    } catch (e) {
      debugPrint("OPEN MISSION ERROR: $e");

      if (context.mounted) {
        _showSnackBar(e.toString());
      }
    }
  }

  double? _distanceKmToRequest(Map<String, dynamic> data) {
    if (_serviceAreaMode == 'all') return 0;

    if (_serviceCenterLat == null || _serviceCenterLng == null) return null;

    final requestLat = (data['latitude'] as num?)?.toDouble();
    final requestLng = (data['longitude'] as num?)?.toDouble();

    if (requestLat == null || requestLng == null) return null;

    final meters = Geolocator.distanceBetween(
      _serviceCenterLat!,
      _serviceCenterLng!,
      requestLat,
      requestLng,
    );

    return meters / 1000;
  }

  bool _isInsideCoverage(Map<String, dynamic> data) {
    if (_serviceAreaMode == 'all') return true;

    final distance = _distanceKmToRequest(data);
    if (distance == null) return false;
    return distance <= _serviceRadiusKm;
  }

  String _modeLabel() {
    switch (_serviceAreaMode) {
      case 'all':
        return 'All zones';
      case 'custom':
        return 'Center zone';
      default:
        return 'Live';
    }
  }

  String _compactAddress(String value) {
    final text = value.trim();
    if (text.isEmpty) return 'Coverage center not set';
    if (text.length <= 55) return text;
    return '${text.substring(0, 55)}...';
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // Add this method to show driver's own reviews
  void _showMyReviews(BuildContext context) {
    final driverId = FirebaseAuth.instance.currentUser?.uid;

    if (driverId == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.8,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('reviews')
              .where('driverId', isEqualTo: driverId)
              .orderBy('timestamp', descending: true)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final reviews = snapshot.data?.docs ?? [];

            // Calculate average rating
            double totalRating = 0;
            for (var doc in reviews) {
              final review = doc.data() as Map<String, dynamic>;
              totalRating += (review['rating'] as num).toDouble();
            }
            final avgRating = reviews.isEmpty
                ? 0
                : totalRating / reviews.length;

            return Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: Colors.deepPurple,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'My Reviews',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            avgRating.toStringAsFixed(1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.star, color: Colors.amber, size: 28),
                          const SizedBox(width: 8),
                          Text(
                            '(${reviews.length} review${reviews.length != 1 ? 's' : ''})',
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: reviews.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.rate_review_outlined,
                                size: 48,
                                color: Colors.grey,
                              ),
                              SizedBox(height: 12),
                              Text('No reviews yet'),
                              SizedBox(height: 4),
                              Text(
                                'Reviews from clients will appear here',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          controller: scrollController,
                          itemCount: reviews.length,
                          itemBuilder: (context, index) {
                            final review =
                                reviews[index].data() as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        ...List.generate(5, (starIndex) {
                                          return Icon(
                                            starIndex <
                                                    (review['rating'] as num)
                                                        .toInt()
                                                ? Icons.star
                                                : Icons.star_border,
                                            color: Colors.amber,
                                            size: 18,
                                          );
                                        }),
                                        const Spacer(),
                                        Text(
                                          _formatReviewDate(
                                            review['timestamp'],
                                          ),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'By: ${review['clientName'] ?? 'Client'}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (review['comment'] != null &&
                                        review['comment'].isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(review['comment']),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // Add this method to get driver's rating from Firestore
  Widget _buildRatingPreview() {
    final driverId = FirebaseAuth.instance.currentUser?.uid;

    if (driverId == null) return const SizedBox.shrink();

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(driverId)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data == null) {
          return const SizedBox.shrink();
        }

        final data = snapshot.data!.data() as Map<String, dynamic>?;
        final avgRating = (data?['averageRating'] ?? 0.0) as double;
        final totalReviews = data?['totalReviews'] ?? 0;

        return Container(
          margin: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              ...List.generate(5, (index) {
                return Icon(
                  index < avgRating.round() ? Icons.star : Icons.star_border,
                  color: Colors.amber,
                  size: 14,
                );
              }),
              const SizedBox(width: 6),
              Text(
                avgRating > 0 ? avgRating.toStringAsFixed(1) : 'No ratings',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              if (totalReviews > 0)
                Text(
                  ' ($totalReviews)',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
            ],
          ),
        );
      },
    );
  }

  // Add this helper method to format dates
  String _formatReviewDate(Timestamp? timestamp) {
    if (timestamp == null) return '';
    final date = timestamp.toDate();
    return '${date.day}/${date.month}/${date.year}';
  }

  Widget _metricPill({required IconData icon, required String text}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12.8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetBadge({
    required String text,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
  }

  Widget _sheetInfoCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: child,
    );
  }

  Widget _sheetSectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
    );
  }

  Widget _sheetLine(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.deepPurple, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(color: Colors.black87, fontSize: 13.5),
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: value.isEmpty ? '-' : value),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetMiniDocumentTile({
    required IconData icon,
    required String title,
    required String value,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.deepPurple),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: value == 'Uploaded'
                  ? Colors.green.shade700
                  : Colors.grey.shade700,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
  }) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        filled: true,
        fillColor: Colors.grey.shade50,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Colors.deepPurple, width: 1.4),
        ),
      ),
    );
  }

  Widget _buildMiniStat({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.2, color: Colors.grey.shade700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopCard({
    required int nearbyCount,
    required int myMissionCount,
  }) {
    final zoneText = _serviceAreaMode == 'all'
        ? (_wilaya.isEmpty ? 'All zones' : 'All zones • $_wilaya')
        : (_wilaya.isEmpty ? _compactAddress(_coverageAddress) : _wilaya);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Colors.deepPurple, Color(0xFF8E24AA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: Colors.deepPurple.withValues(alpha: 0.20),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Driver workspace',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              InkWell(
                onTap: _showDriverProfileSheet,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: const Icon(
                    Icons.badge_outlined,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Hello, $_driverName',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          _buildRatingPreview(),
          const SizedBox(height: 4),
          Text(
            zoneText,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 13.2,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metricPill(icon: Icons.radar_outlined, text: _modeLabel()),
              _metricPill(
                icon: Icons.straighten_outlined,
                text: _serviceAreaMode == 'all'
                    ? 'No limit'
                    : '${_serviceRadiusKm.toStringAsFixed(0)} km',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _buildMiniStat(
                icon: Icons.notifications_active_outlined,
                value: '$nearbyCount',
                label: 'Nearby requests',
                color: Colors.deepPurple,
              ),
              const SizedBox(width: 10),
              _buildMiniStat(
                icon: Icons.local_shipping_outlined,
                value: '$myMissionCount',
                label: 'Active missions',
                color: Colors.green,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSafeRadiusSection() {
    final double safeRadius = _serviceRadiusKm.isNaN
        ? 20
        : _serviceRadiusKm.clamp(5, 200).toDouble();
    final bool isAllZone = _serviceAreaMode == 'all';

    return Container(
      key: ValueKey('radius_section_${_serviceAreaMode}_${safeRadius.round()}'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Service radius',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isAllZone
                      ? Colors.grey.shade100
                      : Colors.deepPurple.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  isAllZone ? 'Unlimited' : '${safeRadius.round()} km',
                  style: TextStyle(
                    color: isAllZone ? Colors.grey.shade700 : Colors.deepPurple,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          IgnorePointer(
            ignoring: isAllZone,
            child: Opacity(
              opacity: isAllZone ? 0.45 : 1,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 9,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 18,
                  ),
                ),
                child: Slider(
                  key: ValueKey(
                    'slider_${_serviceAreaMode}_${safeRadius.round()}',
                  ),
                  value: safeRadius,
                  min: 5,
                  max: 200,
                  divisions: 39,
                  label: '${safeRadius.round()} km',
                  onChanged: (value) {
                    setState(() {
                      _serviceRadiusKm = value.roundToDouble();
                    });
                  },
                  onChangeEnd: (value) async {
                    await _updateRadius(value.roundToDouble());
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoverageCard() {
    final hasCenter = _serviceCenterLat != null && _serviceCenterLng != null;
    final isAllZone = _serviceAreaMode == 'all';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.radar_outlined,
                  color: Colors.deepPurple,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Coverage Zone',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (_isUpdatingCoverageCenter)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAllZone
                ? 'You can receive requests from all zones.'
                : 'Use a center point and radius to filter nearby requests.',
            style: TextStyle(
              color: Colors.grey.shade700,
              fontSize: 12.8,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _zoneModeButton(
                  title: 'All Zone',
                  selected: isAllZone,
                  onTap: _setAllZoneMode,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _zoneModeButton(
                  title: 'Center Zone',
                  selected: !isAllZone,
                  onTap: _setCenterZoneMode,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.grey.shade50,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAllZone
                      ? 'All zones'
                      : hasCenter
                      ? _coverageAddress
                      : 'No coverage center selected yet',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  isAllZone
                      ? 'Requests are not restricted by distance.'
                      : hasCenter
                      ? '${_serviceCenterLat!.toStringAsFixed(5)}, ${_serviceCenterLng!.toStringAsFixed(5)}'
                      : 'Use GPS or choose a point on the map',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12.6),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildSafeRadiusSection(),
          const SizedBox(height: 16),
          if (!isAllZone)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isUpdatingCoverageCenter
                        ? null
                        : _useMyCurrentLocationAsCoverageCenter,
                    icon: const Icon(Icons.my_location),
                    label: const Text('My Location'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isUpdatingCoverageCenter
                        ? null
                        : _pickCoverageCenterOnMap,
                    icon: const Icon(Icons.map_outlined, color: Colors.white),
                    label: const Text(
                      'Pick on Map',
                      style: TextStyle(color: Colors.white),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.deepPurple,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _zoneModeButton({
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _isUpdatingCoverageCenter ? null : onTap,
      borderRadius: BorderRadius.circular(15),
      child: Ink(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: selected
              ? Colors.deepPurple.withValues(alpha: 0.12)
              : Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected ? Colors.deepPurple : Colors.grey.shade300,
          ),
        ),
        child: Center(
          child: Text(
            title,
            style: TextStyle(
              color: selected ? Colors.deepPurple : Colors.black87,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: color, size: 21),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12.8),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Icon(icon, size: 36, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.grey.shade600,
              height: 1.35,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoLine(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.deepPurple),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text.isEmpty ? '-' : text,
              style: const TextStyle(fontSize: 13.7, height: 1.28),
            ),
          ),
        ],
      ),
    );
  }

  Widget _smallBadge({
    required String text,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
  }

  Widget _statusBadge(String status) {
    switch (status) {
      case 'Request Sent':
        return _smallBadge(
          text: status,
          bg: Colors.orange.withValues(alpha: 0.12),
          fg: Colors.orange.shade800,
        );
      case 'Driver Assigned':
        return _smallBadge(
          text: status,
          bg: Colors.blue.withValues(alpha: 0.12),
          fg: Colors.blue.shade800,
        );
      case 'Arrived at Client':
        return _smallBadge(
          text: status,
          bg: Colors.teal.withValues(alpha: 0.12),
          fg: Colors.teal.shade800,
        );
      case 'Completed':
        return _smallBadge(
          text: status,
          bg: Colors.green.withValues(alpha: 0.12),
          fg: Colors.green.shade800,
        );
      default:
        return _smallBadge(
          text: status,
          bg: Colors.grey.withValues(alpha: 0.12),
          fg: Colors.grey.shade800,
        );
    }
  }

  Widget _distanceBadge(double distanceKm) {
    return _smallBadge(
      text: _serviceAreaMode == 'all'
          ? 'All zone'
          : '${distanceKm.toStringAsFixed(1)} km',
      bg: Colors.green.withValues(alpha: 0.12),
      fg: Colors.green.shade800,
    );
  }

  Widget _requestCard({
    required BuildContext context,
    required String docId,
    required Map<String, dynamic> data,
    required bool isMyMission,
    required double? distanceKm,
  }) {
    final currentStatus = (data['status'] ?? 'Request Sent').toString();
    final fullName = (data['fullName'] ?? 'Unknown Client').toString();
    final problem = (data['problem'] ?? '').toString();
    final address = (data['address'] ?? 'Unknown location').toString();
    final phone = (data['phone'] ?? '').toString();
    final carType = (data['carType'] ?? '').toString();
    final description = (data['description'] ?? '').toString();

    final mainButtonText = currentStatus == 'Request Sent'
        ? 'Accept'
        : 'Continue';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.person_outline,
                  color: Colors.deepPurple,
                  size: 24,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  fullName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statusBadge(currentStatus),
              if (distanceKm != null) _distanceBadge(distanceKm),
              if (problem.trim().isNotEmpty)
                _smallBadge(
                  text: problem,
                  bg: Colors.deepPurple.withValues(alpha: 0.10),
                  fg: Colors.deepPurple,
                ),
            ],
          ),
          const SizedBox(height: 12),
          _infoLine(Icons.location_on_outlined, address),
          _infoLine(Icons.phone_outlined, phone),
          _infoLine(Icons.directions_car_outlined, carType),
          if (description.trim().isNotEmpty)
            _infoLine(Icons.notes_outlined, description),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: phone.trim().isEmpty
                      ? null
                      : () => _callClient(phone),
                  icon: const Icon(Icons.call_outlined, size: 18),
                  label: const Text('Call'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.green.shade700,
                    side: BorderSide(color: Colors.green.shade300),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _openMission(context: context, docId: docId),
                  icon: Icon(
                    isMyMission
                        ? Icons.route_outlined
                        : Icons.flash_on_outlined,
                    color: Colors.white,
                    size: 18,
                  ),
                  label: Text(
                    mainButtonText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.deepPurple,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (currentDriverId == null) {
      return const Scaffold(
        body: Center(child: Text('Driver is not authenticated')),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7F6FB),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: const Color(0xFFF7F6FB),
        foregroundColor: Colors.black87,
        centerTitle: true,
        title: const Text(
          'Driver Dashboard',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),

        actions: [
          // Add the reviews button
          IconButton(
            tooltip: 'My Reviews',
            icon: const Icon(Icons.rate_review),
            onPressed: () => _showMyReviews(context),
          ),
          IconButton(
            tooltip: 'Logout',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => _logout(context),
          ),
        ],
      ),
      body: _isLoadingDriverData
          ? const Center(child: CircularProgressIndicator())
          : StreamBuilder<QuerySnapshot>(
              stream: _requestsStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Error loading requests: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                if (!snapshot.hasData &&
                    snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = snapshot.data?.docs ?? [];

                final allRequestItems = docs.map((doc) {
                  final data = doc.data() as Map<String, dynamic>;
                  final distanceKm = _distanceKmToRequest(data);

                  return {'doc': doc, 'data': data, 'distanceKm': distanceKm};
                }).toList();

                final nearbyAvailableItems =
                    allRequestItems.where((item) {
                      final data = item['data'] as Map<String, dynamic>;
                      final status = (data['status'] ?? 'Request Sent')
                          .toString();
                      final assignedDriverId = data['driverId'];

                      return _isInsideCoverage(data) &&
                          status == 'Request Sent' &&
                          assignedDriverId == null;
                    }).toList()..sort((a, b) {
                      final da = (a['distanceKm'] as double?) ?? 999999;
                      final db = (b['distanceKm'] as double?) ?? 999999;
                      return da.compareTo(db);
                    });

                final myMissionItems =
                    allRequestItems.where((item) {
                      final data = item['data'] as Map<String, dynamic>;
                      final assignedDriverId = data['driverId'];
                      final status = (data['status'] ?? '').toString();

                      return assignedDriverId == currentDriverId &&
                          status != 'Completed';
                    }).toList()..sort((a, b) {
                      final da = (a['distanceKm'] as double?) ?? 999999;
                      final db = (b['distanceKm'] as double?) ?? 999999;
                      return da.compareTo(db);
                    });

                final hasCoverageCenter =
                    _serviceCenterLat != null && _serviceCenterLng != null;

                return RefreshIndicator(
                  onRefresh: _loadDriverProfile,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    children: [
                      _buildTopCard(
                        nearbyCount: nearbyAvailableItems.length,
                        myMissionCount: myMissionItems.length,
                      ),
                      const SizedBox(height: 14),
                      _buildCoverageCard(),
                      const SizedBox(height: 18),
                      _buildSectionHeader(
                        icon: Icons.notifications_active_outlined,
                        color: Colors.deepPurple,
                        title: 'Nearby Requests',
                        subtitle: _serviceAreaMode == 'all'
                            ? 'Open requests from all zones'
                            : hasCoverageCenter
                            ? 'Open requests inside your coverage zone'
                            : 'Set your coverage center first',
                      ),
                      const SizedBox(height: 12),
                      if (_serviceAreaMode != 'all' && !hasCoverageCenter)
                        _buildEmptyState(
                          icon: Icons.radar_outlined,
                          title: 'Coverage center not set',
                          subtitle:
                              'Choose your location or pick a point on the map to start filtering nearby requests.',
                        )
                      else if (nearbyAvailableItems.isEmpty)
                        _buildEmptyState(
                          icon: Icons.inbox_outlined,
                          title: 'No nearby requests',
                          subtitle: _serviceAreaMode == 'all'
                              ? 'There are no open requests available right now.'
                              : 'Try increasing the radius or moving the coverage center.',
                        )
                      else
                        ...nearbyAvailableItems.map((item) {
                          final doc = item['doc'] as QueryDocumentSnapshot;
                          final data = item['data'] as Map<String, dynamic>;
                          final distanceKm = item['distanceKm'] as double?;

                          return _requestCard(
                            context: context,
                            docId: doc.id,
                            data: data,
                            isMyMission: false,
                            distanceKm: distanceKm,
                          );
                        }),
                      const SizedBox(height: 18),
                      _buildSectionHeader(
                        icon: Icons.local_shipping_outlined,
                        color: Colors.green,
                        title: 'My Active Missions',
                        subtitle: 'Requests currently assigned to you',
                      ),
                      const SizedBox(height: 12),
                      if (myMissionItems.isEmpty)
                        _buildEmptyState(
                          icon: Icons.route_outlined,
                          title: 'No active missions',
                          subtitle:
                              'Accepted and ongoing missions will appear here.',
                        )
                      else
                        ...myMissionItems.map((item) {
                          final doc = item['doc'] as QueryDocumentSnapshot;
                          final data = item['data'] as Map<String, dynamic>;
                          final distanceKm = item['distanceKm'] as double?;

                          return _requestCard(
                            context: context,
                            docId: doc.id,
                            data: data,
                            isMyMission: true,
                            distanceKm: distanceKm,
                          );
                        }),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
