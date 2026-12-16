// ==========================================>>> lib/services/http_auth.dart
// Substitui o pacote http nas chamadas ao backend do CondoLogic:
// coloca automaticamente o token de login (Authorization: Bearer ...) em
// todas as requisições. Uso: import '../services/http_auth.dart' as http;
import 'package:http/http.dart' as http_original;
import 'package:shared_preferences/shared_preferences.dart';

export 'package:http/http.dart' hide get, post, put, delete, patch;

const String chaveToken = 'auth_token';

Future<void> salvarToken(String? token) async {
  final prefs = await SharedPreferences.getInstance();
  if (token == null || token.isEmpty) {
    await prefs.remove(chaveToken);
  } else {
    await prefs.setString(chaveToken, token);
  }
}

Future<Map<String, String>> _comToken(Map<String, String>? headers) async {
  final prefs = await SharedPreferences.getInstance();
  final token = prefs.getString(chaveToken);
  final h = <String, String>{...?headers};
  if (token != null && token.isNotEmpty) {
    h['Authorization'] = 'Bearer $token';
  }
  return h;
}

Future<http_original.Response> get(Uri url, {Map<String, String>? headers}) async =>
    http_original.get(url, headers: await _comToken(headers));

Future<http_original.Response> post(Uri url, {Map<String, String>? headers, Object? body, dynamic encoding}) async =>
    http_original.post(url, headers: await _comToken(headers), body: body, encoding: encoding);

Future<http_original.Response> put(Uri url, {Map<String, String>? headers, Object? body, dynamic encoding}) async =>
    http_original.put(url, headers: await _comToken(headers), body: body, encoding: encoding);

Future<http_original.Response> patch(Uri url, {Map<String, String>? headers, Object? body, dynamic encoding}) async =>
    http_original.patch(url, headers: await _comToken(headers), body: body, encoding: encoding);

Future<http_original.Response> delete(Uri url, {Map<String, String>? headers, Object? body, dynamic encoding}) async =>
    http_original.delete(url, headers: await _comToken(headers), body: body, encoding: encoding);
