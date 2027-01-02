const _bvAlphabet = 'FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf';
const _bvXor = 23442827791579;

/// The aid's BV id by Bilibili's published conversion, for answers that leave `bvid` out (the official feed's
/// cards, the own space's 投币/点赞 previews).
String avToBv(int aid) {
  final chars = 'BV1000000000'.split('');
  var value = ((1 << 51) | aid) ^ _bvXor;
  for (var index = chars.length - 1; value > 0; index--) {
    chars[index] = _bvAlphabet[value % 58];
    value ~/= 58;
  }
  void swap(int a, int b) {
    final kept = chars[a];
    chars[a] = chars[b];
    chars[b] = kept;
  }

  swap(3, 9);
  swap(4, 7);
  return chars.join();
}

/// [avToBv] the other way; null when [bvid] isn't one.
int? bvToAv(String bvid) {
  if (bvid.length != 12 || !bvid.startsWith('BV1')) return null;
  final chars = bvid.split('');
  void swap(int a, int b) {
    final kept = chars[a];
    chars[a] = chars[b];
    chars[b] = kept;
  }

  swap(3, 9);
  swap(4, 7);
  var value = 0;
  for (final char in chars.skip(3)) {
    final digit = _bvAlphabet.indexOf(char);
    if (digit < 0) return null;
    value = value * 58 + digit;
  }
  final aid = (value & ((1 << 51) - 1)) ^ _bvXor;
  return aid > 0 && avToBv(aid) == bvid ? aid : null;
}
