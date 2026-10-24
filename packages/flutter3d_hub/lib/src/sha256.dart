import 'dart:typed_data';

/// The SHA-256 of [bytes], as 64 lowercase hexadecimal digits: the form a
/// reference's checksum and a `resolve` answer's `sha256` are written in.
///
/// **Here rather than a dependency**, so the package the renderer's core
/// names a reference through still depends on the foundation alone. FIPS
/// 180-4, on 32-bit words masked after every sum, which the web's numbers
/// hold exactly as the VM's do; tested against the standard's vectors and a
/// second implementation.
String sha256Hex(Uint8List bytes) {
  final state = Uint32List.fromList(_initial);
  final w = Uint32List(64);
  final length = bytes.length;
  // The message, a 1 bit, zeros, and its length in bits as 64 bits: a
  // whole number of 64-byte blocks.
  final padded = ((length + 9 + 63) ~/ 64) * 64;
  final tail = Uint8List(padded - (length - length % 64))
    ..setRange(0, length % 64, bytes, length - length % 64);
  tail[length % 64] = 0x80;
  final bits = length * 8;
  final tailView = ByteData.sublistView(tail)
    ..setUint32(tail.length - 8, (bits ~/ 0x100000000) & 0xffffffff)
    ..setUint32(tail.length - 4, bits & 0xffffffff);
  final whole = ByteData.sublistView(bytes);
  final wholeBlocks = length ~/ 64;
  for (var block = 0; block < padded ~/ 64; block++) {
    final (view, offset) = block < wholeBlocks
        ? (whole, block * 64)
        : (tailView, (block - wholeBlocks) * 64);
    for (var i = 0; i < 16; i++) {
      w[i] = view.getUint32(offset + i * 4);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & _mask;
    }
    var a = state[0], b = state[1], c = state[2], d = state[3];
    var e = state[4], f = state[5], g = state[6], h = state[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final choice = (e & f) ^ (~e & _mask & g);
      final t1 = (h + s1 + choice + _k[i] + w[i]) & _mask;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final majority = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + majority) & _mask;
      h = g;
      g = f;
      f = e;
      e = (d + t1) & _mask;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & _mask;
    }
    state[0] = (state[0] + a) & _mask;
    state[1] = (state[1] + b) & _mask;
    state[2] = (state[2] + c) & _mask;
    state[3] = (state[3] + d) & _mask;
    state[4] = (state[4] + e) & _mask;
    state[5] = (state[5] + f) & _mask;
    state[6] = (state[6] + g) & _mask;
    state[7] = (state[7] + h) & _mask;
  }
  return <String>[
    for (final word in state) word.toRadixString(16).padLeft(8, '0'),
  ].join();
}

const int _mask = 0xffffffff;

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & _mask;

const List<int> _initial = <int>[
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, //
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
];

const List<int> _k = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, //
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];
