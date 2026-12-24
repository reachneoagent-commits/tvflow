import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// One message of the Google Cast protocol (a small protobuf, written out by hand).
class CastFrame {
  const CastFrame({required this.from, required this.to, required this.namespace, required this.payload});
  final String from, to, namespace;
  final Map<String, dynamic> payload;

  Uint8List encode() {
    final b = BytesBuilder();
    void varint(int v) {
      while (v > 0x7f) {
        b.addByte(v & 0x7f | 0x80);
        v >>= 7;
      }
      b.addByte(v);
    }

    void text(int field, String s) {
      final bytes = utf8.encode(s);
      b.addByte(field << 3 | 2);
      varint(bytes.length);
      b.add(bytes);
    }

    b.add([1 << 3, 0]); // protocol 2.1.0
    text(2, from);
    text(3, to);
    text(4, namespace);
    b.add([5 << 3, 0]); // text payload
    text(6, jsonEncode(payload));
    final body = b.takeBytes();
    return (BytesBuilder()
          ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
          ..add(body))
        .takeBytes();
  }

  /// Null when the message is not one we can read (binary payloads).
  static CastFrame? decode(Uint8List d) {
    var i = 0;
    int varint() {
      var v = 0, shift = 0;
      while (true) {
        final c = d[i++];
        v |= (c & 0x7f) << shift;
        if (c < 0x80) return v;
        shift += 7;
      }
    }

    final f = <int, String>{};
    try {
      while (i < d.length) {
        final tag = varint();
        switch (tag & 7) {
          case 0:
            varint();
          case 2:
            final n = varint();
            f[tag >> 3] = utf8.decode(Uint8List.sublistView(d, i, i + n), allowMalformed: true);
            i += n;
          default:
            return null;
        }
      }
      final p = jsonDecode(f[6] ?? '');
      return p is Map<String, dynamic>
          ? CastFrame(from: f[2] ?? '', to: f[3] ?? '', namespace: f[4] ?? '', payload: p)
          : null;
    } catch (_) {
      return null;
    }
  }
}

/// Puts messages back together: the network delivers them split up or several at a time.
class CastFrameReader {
  final _buf = BytesBuilder();

  Iterable<CastFrame> add(List<int> data) sync* {
    _buf.add(data);
    var d = _buf.takeBytes();
    while (d.length >= 4) {
      final n = ByteData.sublistView(d).getUint32(0);
      if (d.length < 4 + n) break;
      final m = CastFrame.decode(Uint8List.sublistView(d, 4, 4 + n));
      if (m != null) yield m;
      d = Uint8List.sublistView(d, 4 + n);
    }
    _buf.add(d);
  }
}

/// An open connection to a Chromecast.
class CastChannel {
  CastChannel._(this._socket) {
    final reader = CastFrameReader();
    _socket.listen(
      (d) {
        _heard = DateTime.now();
        for (final m in reader.add(d)) {
          if (m.namespace == heartbeat) {
            if (m.payload['type'] == 'PING') send(heartbeat, {'type': 'PONG'}, to: m.from);
          } else if (!_messages.isClosed) {
            _messages.add(m);
          }
        }
      },
      onError: (_) => close(),
      onDone: close,
      cancelOnError: true,
    );
    _beat = Timer.periodic(const Duration(seconds: 5), (_) {
      if (DateTime.now().difference(_heard) > const Duration(seconds: 20)) {
        close();
      } else {
        send(heartbeat, {'type': 'PING'});
      }
    });
  }

  static const connection = 'urn:x-cast:com.google.cast.tp.connection';
  static const heartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const receiver = 'urn:x-cast:com.google.cast.receiver';
  static const media = 'urn:x-cast:com.google.cast.media';

  final Socket _socket;
  final _messages = StreamController<CastFrame>.broadcast();
  final _me = 'sender-${DateTime.now().microsecondsSinceEpoch}';
  late final Timer _beat;
  DateTime _heard = DateTime.now();
  bool closed = false;

  Stream<CastFrame> get messages => _messages.stream;

  static Future<CastChannel> connect(String host, int port) async {
    final s = await SecureSocket.connect(host, port,
        timeout: const Duration(seconds: 6), onBadCertificate: (_) => true); // Chromecasts sign their own
    s.setOption(SocketOption.tcpNoDelay, true);
    return CastChannel._(s).._hello('receiver-0');
  }

  void _hello(String to) => send(connection, {'type': 'CONNECT'}, to: to);
  void join(String transport) => _hello(transport);

  void send(String namespace, Map<String, dynamic> payload, {String to = 'receiver-0'}) {
    if (closed) return;
    try {
      _socket.add(CastFrame(from: _me, to: to, namespace: namespace, payload: payload).encode());
    } catch (_) {
      close();
    }
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    _beat.cancel();
    unawaited(_messages.close());
    try {
      await _socket.flush().timeout(const Duration(seconds: 1));
    } catch (_) {}
    _socket.destroy();
  }
}
