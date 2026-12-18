import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/signaling/request_failure.dart';

void main() {
  test('terminal request errors release the connecting state', () {
    expect(isTerminalRequestError(const {'code': 'invalid_link_key'}), isTrue);
    expect(isTerminalRequestError(const {'code': 'device_offline'}), isTrue);
    expect(isTerminalRequestError(const {'code': 'unknown_message'}), isFalse);
  });

  test('link-key errors explain the trusted-device fallback', () {
    final message = requestErrorMessage(const {'code': 'invalid_link_key'});

    expect(message, contains('链接密钥无效'));
    expect(message, contains('首次信任'));
  });
}
