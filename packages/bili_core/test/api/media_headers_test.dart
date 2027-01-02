import 'package:bili_core/api.dart';
import 'package:test/test.dart';

void main() {
  Map<String, String> sent(String query) =>
      BiliClient.mediaHeadersFor(Uri.parse('https://upos-sz-mirrorcos.bilivideo.com/p/1.m4s?$query'));

  test('a file signed for the iPhone app is fetched as its player, with no Referer', () {
    expect(sent('deadline=1&platform=iphone&upsig=a'), {'User-Agent': 'Bilibili Freedoooooom/MarkII'});
  });

  test('any other file is fetched as the website does', () {
    for (final query in ['platform=pc&upsig=a', 'upsig=a', 'platform=']) {
      expect(sent(query), {'User-Agent': BiliClient.userAgent, 'Referer': BiliClient.referer});
    }
    expect(BiliClient.mediaHeadersFor(null), BiliClient.mediaHeaders);
  });
}
