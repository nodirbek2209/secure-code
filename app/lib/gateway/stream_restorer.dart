import 'masker.dart';

/// Restores placeholders in streamed text where a placeholder may be split
/// across chunks, e.g. "[PER" + "SON_" + "1]". Only a possible placeholder
/// prefix at the end of the buffer is held back, so delay is minimal.
class StreamRestorer {
  final Vault vault;
  final bool jsonEscaped;
  String _buf = '';
  static const _maxPlaceholderLen = 48;
  static final _partial = RegExp(r'^\[[A-Z_0-9]*$');

  StreamRestorer(this.vault, {this.jsonEscaped = false});

  String push(String chunk) {
    _buf += chunk;
    var holdFrom = _buf.length;
    final lb = _buf.lastIndexOf('[');
    if (lb >= 0) {
      final tail = _buf.substring(lb);
      if (tail.length < _maxPlaceholderLen && _partial.hasMatch(tail)) holdFrom = lb;
    }
    final ready = _buf.substring(0, holdFrom);
    _buf = _buf.substring(holdFrom);
    return vault.restore(ready, jsonEscaped: jsonEscaped);
  }

  String flush() {
    final out = vault.restore(_buf, jsonEscaped: jsonEscaped);
    _buf = '';
    return out;
  }
}
