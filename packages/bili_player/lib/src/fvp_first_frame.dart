import 'dart:async';

/// A renderer callback from before a source was bound cannot confirm it.
final class FvpFirstVideoFrame {
  final _rendered = Completer<bool>();

  Future<bool> ready() => _rendered.future;

  void rendered(bool success) {
    if (!_rendered.isCompleted) _rendered.complete(success);
  }
}
