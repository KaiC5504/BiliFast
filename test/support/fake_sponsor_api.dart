import 'package:bili_core/api.dart';

/// Answers each lookup from [byPart] (keyed `bvid/cid`) and records every call; [failing] throws instead.
class FakeSponsorApi implements SponsorApi {
  FakeSponsorApi({Map<String, List<SkipSegment>>? byPart}) : byPart = byPart ?? {};

  final Map<String, List<SkipSegment>> byPart;
  final lookups = <String>[];
  final reported = <String>[];
  bool failing = false;

  @override
  Future<List<SkipSegment>> segments(String bvid, int cid) async {
    lookups.add('$bvid/$cid');
    if (failing) throw StateError('no node answered');
    return byPart['$bvid/$cid'] ?? const [];
  }

  @override
  Future<void> reportViewed(String uuid) async => reported.add(uuid);
}
