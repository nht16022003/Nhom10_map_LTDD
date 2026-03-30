import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

//Thành Tài: 4.2.1 Giao Diện  build
//Xuân Sơn: 4.2.2. Marker: _MapScreenState,  markers: _buildMarkers(),

//Văn Qua: 4.2.3. Tích hợp MAP (GoogleMap), _getCurrentLocation,
//Tuấn, Hoài Sơn: 4.2.4. MAP API
//_handleSearch - Tuan
//_searchLocation - Tuan
//_getAddressFromLatLng - Tuan
//_getRoute - Hoài Sơn
//_buildPolylines - Hoài Sơn

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
  // Tạo State cho widget MapScreen
  // Vì đây là StatefulWidget nên cần State để lưu dữ liệu thay đổi (location, route...)
}

//Marker - XSon
class _MapScreenState extends State<MapScreen> {
  // Tọa độ trung tâm ban đầu của bản đồ
  // static const → giá trị cố định, không thay đổi, tối ưu hiệu năng
  static const LatLng _initialCenter = LatLng(10.806302, 106.628617);
  // Mức zoom ban đầu của map
  static const double _initialZoom = 14.0;
  String _address = "";

  // Controller của Google Map
  // Dùng để điều khiển map (zoom, di chuyển camera...)
  GoogleMapController? _mapController;

  LatLng? _currentLocation; //Lưu vị trí hiện tại của người dùng
  LatLng? _searchLocationResult; //Lưu vị trí mà người dùng chọn hoặc tìm kiếm

  List<LatLng> _routePoints = [];
  final TextEditingController _searchController = TextEditingController();

  // phương tiện
  // Lưu loại phương tiện hiện tại (mặc định là ô tô)
  String _vehicle = "driving";

  // database
  // Đối tượng database SQLite
  // Dùng để lưu các tuyến đường yêu thích
  Database? _db;
  List<Map<String, dynamic>> _savedRoutes = [];

  @override
  void initState() {
    super.initState();
    // Lấy vị trí hiện tại khi app mở
    // → để hiển thị marker và làm điểm bắt đầu
    _getCurrentLocation();

    // Khởi tạo database
    // → tạo bảng và load dữ liệu đã lưu
    _initDB();
  }

  // ================== LOCATION ==================
  // ================== 4.2.3 TÍCH HỢP MAP (Qua) ==================

  // Lấy vị trí GPS hiện tại bằng Geolocator
  Future<void> _getCurrentLocation() async {
    // Kiểm tra xem dịch vụ định vị (GPS) trên thiết bị có đang bật không
    // Nếu người dùng tắt GPS thì không thể lấy vị trí
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();

    // Nếu GPS chưa bật → dừng hàm luôn để tránh lỗi phía sau
    if (!serviceEnabled) return;

    // Kiểm tra quyền truy cập vị trí của ứng dụng (user đã cho phép chưa)
    LocationPermission permission = await Geolocator.checkPermission();

    // Nếu quyền bị từ chối → yêu cầu user cấp quyền
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    // Lấy vị trí hiện tại của người dùng
    // desiredAccuracy: high → lấy vị trí chính xác nhất (GPS)
    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    // Cập nhật lại giao diện (UI)
    // Lưu vị trí vào biến _currentLocation để dùng cho marker, route...
    setState(() {
      _currentLocation = LatLng(position.latitude, position.longitude);
    });

    // Di chuyển camera của bản đồ đến vị trí hiện tại
    // zoom = 16 → zoom gần để nhìn rõ vị trí
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(_currentLocation!, 16),
    );
  }

  // ================== SEARCH ==================
  //4.2.4.Tuấn

  //Chuyển đổi địa chỉ người dùng nhập thành tọa độ (Geocoding).
  Future<LatLng?> _searchLocation(String query) async {
    // Tạo URL để gọi API Nominatim (OpenStreetMap)
    // q = nội dung tìm kiếm (địa chỉ người dùng nhập)
    // encodeComponent để tránh lỗi ký tự đặc biệt (dấu cách, tiếng Việt...)
    // format=json → yêu cầu trả dữ liệu dạng JSON
    // limit=1 → chỉ lấy 1 kết quả đầu tiên (nhanh hơn, đủ dùng)
    final url = Uri.parse(
      "https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=1",
    );

    // Gửi request GET đến API
    // headers User-Agent là bắt buộc với Nominatim (nếu thiếu có thể bị chặn)
    final response = await http.get(
      url,
      headers: {'User-Agent': 'FlutterMapApp'},
    );

    // Kiểm tra API gọi thành công hay không (200 = OK)
    if (response.statusCode == 200) {
      // Chuyển dữ liệu JSON (string) thành object Dart
      final data = jsonDecode(response.body);

      // Kiểm tra có kết quả trả về không
      if (data.isNotEmpty) {
        // Lấy kết quả đầu tiên (data[0])
        // lat, lon là dạng String → cần chuyển sang double
        // Tạo đối tượng LatLng để dùng cho Google Map
        return LatLng(
          double.parse(data[0]['lat']),
          double.parse(data[0]['lon']),
        );
      }
    }

    // Nếu không có dữ liệu hoặc lỗi → trả về null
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
    // Tạo URL gọi API OSRM để tìm đường đi
    // /route/v1/ → API tìm route
    // $_vehicle → loại phương tiện (driving, walking, cycling)
    // start;end → tọa độ điểm đi và điểm đến
    // OSRM dùng thứ tự: longitude, latitude (ngược với LatLng)
    // overview=full → lấy toàn bộ đường đi (chi tiết)
    // geometries=geojson → trả về danh sách tọa độ dạng GeoJSON
    final url = Uri.parse(
      "http://router.project-osrm.org/route/v1/$_vehicle/"
      "${start.longitude},${start.latitude};${end.longitude},${end.latitude}"
      "?overview=full&geometries=geojson",
    );

    // Gửi request đến server OSRM để tính toán đường đi
    final response = await http.get(url);

    // Kiểm tra request thành công (200 = OK)
    if (response.statusCode == 200) {
      // Chuyển dữ liệu JSON (string) thành object Dart
      final data = jsonDecode(response.body);

      // Lấy danh sách tọa độ của tuyến đường
      // routes[0] → tuyến đường đầu tiên
      // geometry.coordinates → mảng các điểm [lng, lat]
      final coords = data['routes'][0]['geometry']['coordinates'];

      // Cập nhật UI (vẽ lại đường)
      setState(() {
        // Convert từng điểm từ [lng, lat] → LatLng(lat, lng)
        // Vì GoogleMap dùng (latitude, longitude)
        _routePoints = coords.map<LatLng>((c) => LatLng(c[1], c[0])).toList();
      });
    }
  }

  // ================== API: REVERSE GEOCODING ==================
  // Lấy tên địa điểm từ tọa độ (lat, lng)
  // Tuấn
  Future<String?> _getAddressFromLatLng(LatLng position) async {
    // Tạo URL gọi API Reverse Geocoding (Nominatim)
    // lat, lon → tọa độ cần chuyển thành địa chỉ
    // format=json → yêu cầu dữ liệu trả về dạng JSON
    final url = Uri.parse(
      "https://nominatim.openstreetmap.org/reverse?"
      "lat=${position.latitude}&lon=${position.longitude}&format=json",
    );

    // Gửi request GET đến API
    // Header User-Agent là bắt buộc với Nominatim (nếu thiếu có thể bị chặn)
    final response = await http.get(
      url,
      headers: {'User-Agent': 'FlutterMapApp'},
    );

    // Kiểm tra request thành công (200 = OK)
    if (response.statusCode == 200) {
      // Chuyển dữ liệu JSON (string) thành object Dart
      final data = jsonDecode(response.body);

      // Lấy trường 'display_name'
      // Đây là chuỗi chứa địa chỉ đầy đủ (đường, quận, thành phố...)
      return data['display_name'];
    }

    // Nếu lỗi hoặc không có dữ liệu → trả về null
    return null;
  }

  // ================== HANDLE SEARCH ==================
  //4.2.4. Tuan
  // Di chuyển camera đến vị trí tìm được
  // Di chuyển camera đến vị trí tìm được
  Future<void> _handleSearch() async {
    // Gọi hàm _searchLocation để chuyển địa chỉ (text user nhập)
    // thành tọa độ LatLng
    // _searchController.text là nội dung trong ô TextField
    final location = await _searchLocation(
      _searchController.text,
    ); //_searchController -> TextField -> _searchController.text

    // Kiểm tra xem có tìm được vị trí không
    // Nếu null nghĩa là API không trả kết quả
    if (location != null) {
      // Cập nhật UI
      // Lưu tọa độ tìm được vào biến _searchLocationResult
      // → dùng để hiển thị marker và làm điểm đến
      setState(() {
        _searchLocationResult = location;
      });

      // Di chuyển camera của bản đồ đến vị trí vừa tìm được
      // zoom = 15 → zoom gần để nhìn rõ địa điểm
      _mapController?.animateCamera(CameraUpdate.newLatLngZoom(location, 15));

      // Nếu đã có vị trí hiện tại (GPS)
      if (_currentLocation != null) {
        // Gọi hàm tìm đường
        // từ vị trí hiện tại → vị trí vừa tìm
        _getRoute(_currentLocation!, location);
      }
    }
  }

  // ================== DATABASE ==================
  Future<void> _initDB() async {
    // Lấy đường dẫn lưu database trên thiết bị
    // (Android/iOS sẽ có thư mục riêng)
    final pathDB = await getDatabasesPath();

    // Mở database (nếu chưa có sẽ tạo mới)
    _db = await openDatabase(
      // Tạo đường dẫn đầy đủ: .../routes.db
      join(pathDB, "routes.db"),

      // Hàm này chỉ chạy khi database được tạo lần đầu
      onCreate: (db, version) {
        // Tạo bảng "routes" để lưu dữ liệu tuyến đường
        return db.execute(
          "CREATE TABLE routes(id INTEGER PRIMARY KEY, startLat REAL, startLng REAL, endLat REAL, endLng REAL, vehicle TEXT)",
        );
      },

      // version database (dùng để nâng cấp sau này)
      version: 1,
    );

    // Sau khi tạo xong → load dữ liệu đã lưu
    _loadSavedRoutes();
  }

  Future<void> _saveRoute() async {
    // Nếu chưa có điểm đi hoặc điểm đến → không lưu
    if (_currentLocation == null || _searchLocationResult == null) return;

    // Thêm dữ liệu vào bảng "routes"
    await _db!.insert("routes", {
      // Tọa độ điểm bắt đầu (vị trí hiện tại)
      "startLat": _currentLocation!.latitude,
      "startLng": _currentLocation!.longitude,

      // Tọa độ điểm kết thúc (điểm tìm kiếm)
      "endLat": _searchLocationResult!.latitude,
      "endLng": _searchLocationResult!.longitude,

      // Phương tiện (driving, walking, cycling)
      "vehicle": _vehicle,
    });

    // Sau khi lưu → load lại để cập nhật UI
    _loadSavedRoutes();
  }

  Future<void> _loadSavedRoutes() async {
    // Lấy toàn bộ dữ liệu từ bảng "routes"
    final data = await _db!.query("routes");

    // Cập nhật UI
    setState(() {
      // Lưu vào biến _savedRoutes để hiển thị ListView
      _savedRoutes = data;
    });
  }

  void _loadRoute(Map<String, dynamic> route) {
    LatLng start = LatLng(route['startLat'], route['startLng']);
    LatLng end = LatLng(route['endLat'], route['endLng']);

    setState(() {
      _currentLocation = start;
      _searchLocationResult = end; // 🔥 FIX CHÍNH
      _vehicle = route['vehicle'];
    });

    // Di chuyển map
    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(end, 15));

    // Vẽ lại đường
    _getRoute(start, end);
  }

  // ================== MARKER ==================
  // ================== 4.2.2 TẠO MARKER (Sơn) ==================
  // Hiển thị các marker:
  // - Marker cố định (_initialCenter)
  // - Marker vị trí hiện tại (_currentLocation)
  // - Marker kết quả tìm kiếm (_searchLocationResult)
  Set<Marker> _buildMarkers() {
    // Tạo một tập hợp (Set) để chứa các marker
    // Dùng Set thay vì List để tránh trùng marker
    final markers = <Marker>{};

    // Thêm marker cố định (mặc định khi mở app)
    // _initialCenter là tọa độ ban đầu của bản đồ
    markers.add(
      Marker(
        markerId: const MarkerId("initial"), // id duy nhất cho marker
        position: _initialCenter, // vị trí marker
      ),
    );

    // Nếu đã lấy được vị trí hiện tại của người dùng
    if (_currentLocation != null) {
      // Thêm marker vị trí hiện tại
      markers.add(
        Marker(
          markerId: const MarkerId("current"), // id marker
          position: _currentLocation!, // vị trí GPS hiện tại
          // Đổi màu marker (màu xanh dương để phân biệt)
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueAzure,
          ),

          // Hiển thị popup khi bấm vào marker
          infoWindow: const InfoWindow(title: "Vị trí của bạn"),
        ),
      );
    }

    // Nếu có vị trí tìm kiếm hoặc click map
    if (_searchLocationResult != null) {
      // Thêm marker điểm đến
      markers.add(
        Marker(
          markerId: const MarkerId("search"), // id marker
          position: _searchLocationResult!, // vị trí điểm đến
        ),
      );
    }

    // Trả về toàn bộ marker để hiển thị trên GoogleMap
    return markers;
  }

  // ================== POLYLINE ==================
  /// 4.2.4 - Hoài Sơn
  /// Hiển thị đường đi
  Set<Polyline> _buildPolylines() {
    // Nếu chưa có dữ liệu đường đi (chưa gọi API hoặc chưa tìm route)
    // thì không vẽ gì → trả về rỗng
    if (_routePoints.isEmpty) return {};

    // Trả về một tập hợp (Set) chứa Polyline
    return {
      // Tạo một đường (Polyline) để hiển thị tuyến đường
      Polyline(
        polylineId: const PolylineId("route"),

        // id duy nhất để phân biệt polyline
        points: _routePoints,

        // danh sách các điểm (LatLng) tạo thành đường đi
        // dữ liệu này lấy từ API _getRoute
        width: 5,

        // độ dày của đường (pixel)
        color: Colors.blue,
        // màu của đường (xanh dương)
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
  // ================== UI ==================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Scaffold là khung chính của màn hình
      body: Stack(
        // Stack dùng để chồng nhiều widget lên nhau (map + UI nổi)
        children: [
          // ================== GOOGLE MAP ==================
          GoogleMap(
            // Thiết lập vị trí ban đầu của map
            initialCameraPosition: const CameraPosition(
              target: _initialCenter, // tọa độ ban đầu
              zoom: _initialZoom, // mức zoom
            ),

            // Lấy controller để điều khiển map (zoom, di chuyển...)
            onMapCreated: (controller) {
              _mapController = controller;
            },

            // Hiển thị marker (vị trí)
            markers: _buildMarkers(),

            // Hiển thị đường đi
            polylines: _buildPolylines(),

            // Khi user click vào map
            onTap: (LatLng point) async {
              // Lưu vị trí click → dùng làm điểm đến
              setState(() {
                _searchLocationResult = point;
              });

              // Gọi API lấy địa chỉ từ tọa độ
              String? address = await _getAddressFromLatLng(point);

              // Cập nhật địa chỉ lên UI
              setState(() {
                _address = address ?? "Không tìm thấy địa chỉ";
              });

              // Nếu có vị trí hiện tại → tìm đường
              if (_currentLocation != null) {
                _getRoute(_currentLocation!, point);
              }
            },
          ),

          // ================== HIỂN THỊ ĐỊA CHỈ ==================
          Positioned(
            top: 110,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.all(12),

              // Trang trí box (bo góc + bóng)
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

              // Hiển thị địa chỉ lấy từ API
              child: Text(_address.isEmpty ? "Chưa chọn địa điểm" : _address),
            ),
          ),

          // ================== SEARCH + VEHICLE ==================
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
                  // Dropdown chọn phương tiện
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

                      // Khi đổi phương tiện → gọi lại API route
                      if (_currentLocation != null &&
                          _searchLocationResult != null) {
                        _getRoute(_currentLocation!, _searchLocationResult!);
                      }
                    },
                  ),

                  // Ô nhập địa điểm
                  Expanded(
                    child: TextField(
                      controller: _searchController, // lấy text user nhập
                      decoration: const InputDecoration(
                        hintText: "Tìm địa điểm...",
                        border: InputBorder.none,
                      ),
                    ),
                  ),

                  // Nút gửi → gọi search
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _handleSearch,
                  ),
                ],
              ),
            ),
          ),

          // ================== BUTTON ==================
          Positioned(
            right: 16,
            bottom: 120,
            child: Column(
              children: [
                // Zoom in
                _buildCircleButton(
                  Icons.add,
                  () => _mapController?.animateCamera(CameraUpdate.zoomIn()),
                ),

                const SizedBox(height: 10),

                // Zoom out
                _buildCircleButton(
                  Icons.remove,
                  () => _mapController?.animateCamera(CameraUpdate.zoomOut()),
                ),

                const SizedBox(height: 10),

                // Lấy lại vị trí hiện tại
                _buildCircleButton(Icons.my_location, _getCurrentLocation),

                const SizedBox(height: 10),

                // Lưu route vào database
                _buildCircleButton(Icons.favorite, _saveRoute),
              ],
            ),
          ),

          // ================== LIST ROUTE ==================
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 120,
              color: Colors.white,

              // Danh sách các route đã lưu
              child: ListView.builder(
                itemCount: _savedRoutes.length,

                itemBuilder: (context, index) {
                  final route = _savedRoutes[index];

                  return ListTile(
                    title: Text("Route ${index + 1} (${route['vehicle']})"),

                    // Click → load lại route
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
