import 'package:bili_player/src/fvp_network_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('negative reader, avio and http events are network read errors', () {
    for (final category in ['reader.error', 'avio.error', 'http.read']) {
      expect(
        isFvpNetworkReadError(error: -1, category: category, detail: ''),
        isTrue,
      );
    }
  });

  test('negative transport descriptions are network read errors', () {
    for (final detail in [
      'Network is unreachable',
      'Connection reset by peer',
      'Timed out',
      'read timeout',
    ]) {
      expect(
        isFvpNetworkReadError(error: -5, category: 'other', detail: detail),
        isTrue,
      );
    }
  });

  test('progress and non-network failures are not network read errors', () {
    expect(
      isFvpNetworkReadError(
        error: 0,
        category: 'reader.buffering',
        detail: '42%',
      ),
      isFalse,
    );
    expect(
      isFvpNetworkReadError(
        error: -1,
        category: 'decoder.video',
        detail: 'open',
      ),
      isFalse,
    );
  });
}
