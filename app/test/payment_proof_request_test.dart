import 'package:farmmantra/services/api/http_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'payment submits every linked order and the camera attachment',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, endsWith('/franchise/payments'));
        expect(request.body, contains('name="order_ids[0]"'));
        expect(request.body, contains('name="order_ids[1]"'));
        expect(request.body, contains('name="proof_of_payment"'));
        expect(request.body, contains('filename="camera-proof.jpg"'));
        expect(request.body, contains('photo fixture'));
        return http.Response(
          '{"data":{"id":1,"amount":50000}}',
          201,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = HttpApiService(client: client);

      await api.submitPayment({
        'amount': 50000,
        'payment_method': 'bank_transfer',
        'order_ids': ['12', '36'],
        'proof_file_bytes': 'photo fixture'.codeUnits,
        'proof_file_name': 'camera-proof.jpg',
      });
    },
  );
}
