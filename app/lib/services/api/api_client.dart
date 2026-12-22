import 'package:http/http.dart' as http;

import '../../core/constants/api_endpoints.dart';
import 'api_client_web.dart' if (dart.library.io) 'api_client_io.dart';

http.Client createApiClient() =>
    _FarmmantraApiClient(createPlatformApiClient());

class _FarmmantraApiClient extends http.BaseClient {
  _FarmmantraApiClient(this._client);

  final http.Client _client;
  final Uri _base = Uri.parse(ApiEndpoints.baseUrl);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final url = request.url;
    if (!ApiEndpoints.isSiteUri(url) ||
        !url.path.startsWith('${_base.path}/')) {
      throw ArgumentError.value(
        url,
        'url',
        'Outside the configured Farmmantra API',
      );
    }
    request.followRedirects = false;
    return _client.send(request);
  }

  @override
  void close() => _client.close();
}
