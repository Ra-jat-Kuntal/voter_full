import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiError implements Exception {
  final int status;
  final String message;
  final dynamic details;
  ApiError(this.status, this.message, [this.details]);
  @override
  String toString() => message;
}

/// Thin JSON client for the Voter CRM backend.
class Api {
  Api._();
  static final Api i = Api._();

  /// Set at build time: flutter build apk --dart-define=API_URL=https://your-api.onrender.com
  static const defaultUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:8080');

  String baseUrl = defaultUrl;
  String? token;
  void Function()? onUnauthorized;
  final _client = http.Client();

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    baseUrl = sp.getString('api_url') ?? defaultUrl;
    token = sp.getString('token');
  }

  Future<void> setBaseUrl(String url) async {
    baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    (await SharedPreferences.getInstance()).setString('api_url', baseUrl);
  }

  Future<void> setToken(String? t) async {
    token = t;
    final sp = await SharedPreferences.getInstance();
    t == null ? sp.remove('token') : sp.setString('token', t);
  }

  Uri uri(String path, [Map<String, dynamic>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (k.startsWith('_') || v == null || v == '' || (v is List && v.isEmpty)) return; // _keys are UI-only
      q[k] = v is List ? v.join(',') : '$v';
    });
    return Uri.parse('$baseUrl/api$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Map<String, String> get _headers => {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      };

  Future<dynamic> get(String path, [Map<String, dynamic>? q]) => _send(() => _client.get(uri(path, q), headers: _headers));
  Future<dynamic> post(String path, [Object? body]) => _send(() => _client.post(uri(path), headers: _headers, body: jsonEncode(body ?? {})));
  Future<dynamic> patch(String path, Object body) => _send(() => _client.patch(uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> put(String path, Object body) => _send(() => _client.put(uri(path), headers: _headers, body: jsonEncode(body)));
  // No body, so no content-type: the server rejects an empty JSON body.
  Future<dynamic> delete(String path) => _send(() => _client.delete(uri(path), headers: {..._headers}..remove('content-type')));

  Future<dynamic> upload(String path, Uint8List bytes, String filename, {Map<String, String> fields = const {}}) async {
    final req = http.MultipartRequest('POST', uri(path))
      ..headers.addAll({if (token != null) 'authorization': 'Bearer $token'})
      ..fields.addAll(fields)
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename, contentType: _mime(filename)));
    return _send(() async => http.Response.fromStream(await _client.send(req)));
  }

  static MediaType _mime(String name) {
    final ext = name.split('.').last.toLowerCase();
    return switch (ext) {
      'jpg' || 'jpeg' => MediaType('image', 'jpeg'),
      'png' => MediaType('image', 'png'),
      'webp' => MediaType('image', 'webp'),
      'csv' => MediaType('text', 'csv'),
      'xlsx' => MediaType('application', 'vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
      _ => MediaType('application', 'octet-stream'),
    };
  }

  /// Raw GET (e.g. CSV export).
  Future<Uint8List> download(String path, [Map<String, dynamic>? q]) async {
    final r = await _client.get(uri(path, q), headers: _headers);
    if (r.statusCode >= 400) _throw(r);
    return r.bodyBytes;
  }

  Future<dynamic> _send(Future<http.Response> Function() f) async {
    http.Response r;
    try {
      r = await f().timeout(const Duration(seconds: 40));
    } catch (_) {
      throw ApiError(0, 'Cannot reach the server. Check your internet connection.');
    }
    if (r.statusCode >= 400) _throw(r);
    if (r.body.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  Never _throw(http.Response r) {
    String msg = 'Something went wrong';
    dynamic details;
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      msg = j['error'] ?? msg;
      details = j['details'];
      if (details is List && details.isNotEmpty && details.first is Map && details.first['message'] != null) {
        msg = '$msg: ${details.map((d) => d['message']).join(', ')}';
      }
    } catch (_) {}
    if (r.statusCode == 401 && token != null) onUnauthorized?.call();
    throw ApiError(r.statusCode, msg, details);
  }
}
