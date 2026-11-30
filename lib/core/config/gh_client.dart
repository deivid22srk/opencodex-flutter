/// GitHub device-flow auth + minimal REST client — ported conceptually from
/// `GitHubAuth.kt`/`GitHubClient.kt` (non-visual logic). Enables the
/// Settings > GitHub surface (login, status, repos) and the GITHUB_TOKEN
/// env for the runtime child.
library;

import 'package:dio/dio.dart';

class GhDeviceFlow {
  GhDeviceFlow({
    required this.verificationUrl,
    required this.userCode,
    required this.deviceCode,
    required this.interval,
  });
  final String verificationUrl;
  final String userCode;
  final String deviceCode;
  final int interval;
}

class GhClient {
  GhClient({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const String _deviceEndpoint = 'https://github.com/login/device/code';
  static const String _tokenEndpoint =
      'https://github.com/login/oauth/access_token';
  static const String _clientId = 'Ov23liOpenCodexFlutter';

  /// Starts the device flow. The user opens [GhDeviceFlow.verificationUrl]
  /// and enters the code.
  Future<GhDeviceFlow> startDeviceFlow() async {
    final Response<Map<String, dynamic>> r = await _dio
        .post<Map<String, dynamic>>(
          _deviceEndpoint,
          options: Options(
            headers: <String, String>{'Accept': 'application/json'},
          ),
          data: <String, dynamic>{
            'client_id': _clientId,
            'scope': 'repo read:user',
          },
        );
    return GhDeviceFlow(
      verificationUrl:
          r.data?['verification_uri'] as String? ??
          'https://github.com/login/device',
      userCode: r.data?['user_code'] as String? ?? '',
      deviceCode: r.data?['device_code'] as String? ?? '',
      interval: (r.data?['interval'] as num?)?.toInt() ?? 5,
    );
  }

  /// Polls for the token; returns null while pending.
  Future<String?> pollToken(GhDeviceFlow flow) async {
    final Response<Map<String, dynamic>> r = await _dio
        .post<Map<String, dynamic>>(
          _tokenEndpoint,
          options: Options(
            headers: <String, String>{'Accept': 'application/json'},
          ),
          data: <String, dynamic>{
            'client_id': _clientId,
            'device_code': flow.deviceCode,
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          },
        );
    final String? token = r.data?['access_token'] as String?;
    if (token != null) return token;
    final String error = r.data?['error'] as String? ?? '';
    if (error == 'authorization_pending' || error == 'slow_down') return null;
    throw StateError('GitHub device flow: $error');
  }

  /// `GET /user` — validates a token and returns the login.
  Future<String?> userLogin(String token) async {
    try {
      final Response<Map<String, dynamic>> r = await _dio
          .get<Map<String, dynamic>>(
            'https://api.github.com/user',
            options: Options(
              headers: <String, String>{
                'Authorization': 'Bearer $token',
                'Accept': 'application/vnd.github+json',
              },
            ),
          );
      return r.data?['login'] as String?;
    } on DioException {
      return null;
    }
  }

  /// `GET /user/repos?sort=updated` — repository list for the projects pane.
  Future<List<String>> listRepos(String token, {int limit = 20}) async {
    try {
      final Response<List<dynamic>> r = await _dio.get<List<dynamic>>(
        'https://api.github.com/user/repos',
        queryParameters: <String, dynamic>{
          'sort': 'updated',
          'per_page': limit,
        },
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $token',
            'Accept': 'application/vnd.github+json',
          },
        ),
      );
      return (r.data ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((Map<String, dynamic> e) => e['full_name'] as String? ?? '')
          .where((String s) => s.isNotEmpty)
          .toList();
    } on DioException {
      return const <String>[];
    }
  }
}
