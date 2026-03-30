import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

//Marker - XSon
class _MapScreenState extends State<MapScreen> {
  static const LatLng _initialCenter = LatLng(10.806302, 106.628617);
  static const double _initialZoom = 14.0;
  String _address = "";

  GoogleMapController? _mapController;

  LatLng? _currentLocation;
  LatLng? _searchLocationResult;

  List<LatLng> _routePoints = [];
  final TextEditingController _searchController = TextEditingController();

  // 🚗 phương tiện
  String _vehicle = "driving";

  // ⭐ database
  Database? _db;
  List<Map<String, dynamic>> _savedRoutes = [];

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
    _initDB();
  }

  // ================== LOCATION ==================
  // ================== 4.2.3 TÍCH HỢP MAP (Qua) ==================
  // Lấy vị trí GPS hiện tại bằng Geolocator

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    setState(() {
      _currentLocation = LatLng(position.latitude, position.longitude);
    });

    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(_currentLocation!, 16),
    );
  }

  // ================== SEARCH ==================
  //4.2.4.Tuấn

  Future<LatLng?> _searchLocation(String query) async {
    final url = Uri.parse(
      "https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=1",
    );

    final response = await http.get(
      url,
      headers: {'User-Agent': 'FlutterMapApp'},
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data.isNotEmpty) {
        return LatLng(
          double.parse(data[0]['lat']),
          double.parse(data[0]['lon']),
        );
      }
    }
    return null;
  }

  // ================== ROUTE ==================
  // ================== 4.2.4 SỬ DỤNG MAP API (Hoài Sơn, Tuấn) ==================
  // Sử dụng OSRM API để:
  // - Tìm đường đi giữa 2 điểm
  // - Hỗ trợ nhiều phương tiện (driving, walking, cycling)
  // - Vẽ đường đi bằng Polyline trên bản đồ

  //Hoài Sơn
  Future<void> _getRoute(LatLng start, LatLng end) async {
    final url = Uri.parse(
      "http://router.project-osrm.org/route/v1/$_vehicle/"
      "${start.longitude},${start.latitude};${end.longitude},${end.latitude}"
      "?overview=full&geometries=geojson",
    );

    final response = await http.get(url);

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final coords = data['routes'][0]['geometry']['coordinates'];

      setState(() {
        _routePoints = coords.map<LatLng>((c) => LatLng(c[1], c[0])).toList();
      });
    }
  }

  // ================== API: REVERSE GEOCODING ==================
  // Lấy tên địa điểm từ tọa độ (lat, lng)
  // Tuấn
  Future<String?> _getAddressFromLatLng(LatLng position) async {
    final url = Uri.parse(
      "https://nominatim.openstreetmap.org/reverse?"
      "lat=${position.latitude}&lon=${position.longitude}&format=json",
    );

    final response = await http.get(
      url,
      headers: {'User-Agent': 'FlutterMapApp'},
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['display_name'];
    }

    return null;
  }

  // ================== HANDLE SEARCH ==================
  //4.2.4. Tuan
  // Di chuyển camera đến vị trí tìm được
  Future<void> _handleSearch() async {
    final location = await _searchLocation(_searchController.text);

    if (location != null) {
      setState(() {
        _searchLocationResult = location;
      });

      _mapController?.animateCamera(CameraUpdate.newLatLngZoom(location, 15));

      if (_currentLocation != null) {
        _getRoute(_currentLocation!, location);
      }
    }
  }

  // ================== DATABASE ==================
  Future<void> _initDB() async {
    final pathDB = await getDatabasesPath();

    _db = await openDatabase(
      join(pathDB, "routes.db"),
      onCreate: (db, version) {
        return db.execute(
          "CREATE TABLE routes(id INTEGER PRIMARY KEY, startLat REAL, startLng REAL, endLat REAL, endLng REAL, vehicle TEXT)",
        );
      },
      version: 1,
    );

    _loadSavedRoutes();
  }

  Future<void> _saveRoute() async {
    if (_currentLocation == null || _searchLocationResult == null) return;

    await _db!.insert("routes", {
      "startLat": _currentLocation!.latitude,
      "startLng": _currentLocation!.longitude,
      "endLat": _searchLocationResult!.latitude,
      "endLng": _searchLocationResult!.longitude,
      "vehicle": _vehicle,
    });

    _loadSavedRoutes();
  }

  Future<void> _loadSavedRoutes() async {
    final data = await _db!.query("routes");

    setState(() {
      _savedRoutes = data;
    });
  }

  void _loadRoute(Map<String, dynamic> route) {
    LatLng start = LatLng(route['startLat'], route['startLng']);
    LatLng end = LatLng(route['endLat'], route['endLng']);

    _getRoute(start, end);
  }

  // ================== MARKER ==================
  // ================== 4.2.2 TẠO MARKER (Sơn) ==================
  // Hiển thị các marker:
  // - Marker cố định (_initialCenter)
  // - Marker vị trí hiện tại (_currentLocation)
  // - Marker kết quả tìm kiếm (_searchLocationResult)
  Set<Marker> _buildMarkers() {
    final markers = <Marker>{};

    markers.add(
      Marker(markerId: const MarkerId("initial"), position: _initialCenter),
    );

    if (_currentLocation != null) {
      markers.add(
        Marker(
          markerId: const MarkerId("current"),
          position: _currentLocation!,
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueAzure, // 🔵 xanh dương
          ),
          infoWindow: const InfoWindow(title: "Vị trí của bạn"),
        ),
      );
    }

    if (_searchLocationResult != null) {
      markers.add(
        Marker(
          markerId: const MarkerId("search"),
          position: _searchLocationResult!,
        ),
      );
    }

    return markers;
  }

  // ================== POLYLINE ==================
  /// 4.2.4 - Hoài Sơn
  /// Hiển thị đường đi
  Set<Polyline> _buildPolylines() {
    if (_routePoints.isEmpty) return {};

    return {
      Polyline(
        polylineId: const PolylineId("route"),
        points: _routePoints,
        width: 5,
        color: Colors.blue,
      ),
    };
  }

  Widget _buildCircleButton(IconData icon, VoidCallback onPressed) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 6),
        ],
      ),
      child: IconButton(icon: Icon(icon), onPressed: onPressed),
    );
  }

  // ================== UI ==================
  //4.2.1 - Tài
  // Sử dụng GoogleMap để hiển thị bản đồ
  // Thiết lập vị trí ban đầu và zoom
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: const CameraPosition(
              target: _initialCenter,
              zoom: _initialZoom,
            ),
            onMapCreated: (controller) {
              _mapController = controller;
            },
            //4.2.2 -Xuân Sơn
            markers: _buildMarkers(),
            polylines: _buildPolylines(),
            onTap: (LatLng point) async {
              setState(() {
                _searchLocationResult = point;
              });

              // ⭐ gọi API lấy địa chỉ
              String? address = await _getAddressFromLatLng(point);

              setState(() {
                _address = address ?? "Không tìm thấy địa chỉ";
              });

              if (_currentLocation != null) {
                _getRoute(_currentLocation!, point);
              }
            },
          ),

          Positioned(
            top: 110,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Text(
                _address.isEmpty ? "Chưa chọn địa điểm" : _address,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),

          // SEARCH + VEHICLE
          Positioned(
            top: 50,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                children: [
                  DropdownButton<String>(
                    value: _vehicle,
                    underline: Container(),
                    items: const [
                      DropdownMenuItem(value: "driving", child: Text("🚗")),
                      DropdownMenuItem(value: "walking", child: Text("🚶")),
                      DropdownMenuItem(value: "cycling", child: Text("🚴")),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _vehicle = value!;
                      });

                      // ⭐ GỌI LẠI ROUTE
                      if (_currentLocation != null &&
                          _searchLocationResult != null) {
                        _getRoute(_currentLocation!, _searchLocationResult!);
                      }
                    },
                  ),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        hintText: "Tìm địa điểm...",
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _handleSearch,
                  ),
                ],
              ),
            ),
          ),

          // BUTTON
          Positioned(
            right: 16,
            bottom: 120,
            child: Column(
              children: [
                _buildCircleButton(
                  Icons.add,
                  () => _mapController?.animateCamera(CameraUpdate.zoomIn()),
                ),
                const SizedBox(height: 10),
                _buildCircleButton(
                  Icons.remove,
                  () => _mapController?.animateCamera(CameraUpdate.zoomOut()),
                ),
                const SizedBox(height: 10),
                _buildCircleButton(Icons.my_location, _getCurrentLocation),
                const SizedBox(height: 10),
                _buildCircleButton(Icons.favorite, _saveRoute),
              ],
            ),
          ),

          // LIST ROUTE
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 120,
              color: Colors.white,
              child: ListView.builder(
                itemCount: _savedRoutes.length,
                itemBuilder: (context, index) {
                  final route = _savedRoutes[index];

                  return ListTile(
                    title: Text("Route ${index + 1} (${route['vehicle']})"),
                    onTap: () => _loadRoute(route),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
