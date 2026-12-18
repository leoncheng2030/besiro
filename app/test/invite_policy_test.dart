import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/signaling/invite_policy.dart';

void main() {
  test('auto accept requires both local policy and server account match', () {
    expect(
      shouldAutoAcceptInvite(
        payload: const {'same_account': true},
        autoAcceptSameAccount: true,
      ),
      isTrue,
    );
    expect(
      shouldAutoAcceptInvite(
        payload: const {'same_account': false},
        autoAcceptSameAccount: true,
      ),
      isFalse,
    );
    expect(
      shouldAutoAcceptInvite(
        payload: const {'same_account': true},
        autoAcceptSameAccount: false,
      ),
      isFalse,
    );
    expect(
      shouldAutoAcceptInvite(payload: const {}, autoAcceptSameAccount: true),
      isFalse,
    );
    expect(
      shouldAutoAcceptInvite(
        payload: const {'same_account': true, 'trusted': true},
        autoAcceptSameAccount: false,
      ),
      isTrue,
    );
  });
}
