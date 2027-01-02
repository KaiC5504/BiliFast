# The official iPhone app's calls

What the official iPhone app sends, read from its own traffic: 9.18.0 on 2026-11-12 and 9.23.1 (build 92301100) on
2027-01-02. Field names, fixed values and timing; where the two differ, this is 9.23.1. Ids, tokens and anything per
account or per device are left out; where one is needed its form is given. BiliFast's iPhone identity
(`OfficialIdentity.iphone`) sends these.

## Signing

`appkey=27eb53fc9058f8c3`; `sign` is the MD5 of the sorted, percent-encoded fields followed by the pair's secret
(`AppSigner.iphone`), the same rule as the Android pair. A token only works with the pair that issued it: Bilibili
answers -663 for another's. The TV QR login (`/x/passport-tv-login/qrcode/auth_code` and `/poll`) issues a token
under this pair when its two calls are signed with it; `auth_code` is asked with `local_id=0`, `mobi_app=iphone`,
`platform=ios`.

## Sent with every call

Fields:

| Field | Value |
|---|---|
| `actionKey` | `appkey` |
| `build` | `92301100` |
| `c_locale` | `zh-Hans_CN` |
| `s_locale` | `zh-Hans_CN`, or the phone's own locale on the newer calls (below) |
| `device` | `phone` |
| `mobi_app` | `iphone` |
| `platform` | `ios` |
| `disable_rcmd` | `0` |
| `statistics` | `{"appId":1,"platform":1,"version":"9.23.1"}` (the feed), `{"appId":1,"version":"9.23.1","abtest":"","platform":1}` (reports) |
| `access_key` | the token, on account calls |
| `appkey`, `ts`, `sign` | as above |

Headers:

| Header | Value |
|---|---|
| `User-Agent` | `bili-universal/92301100 CFNetwork/1.0 Darwin/<kernel release> os/ios model/<model> mobi_app/iphone build/92301100 osVer/<iOS version> network/2 channel/<channel>`, then ` request_type/ktor` on the newer calls |
| `app-key` | `iphone` |
| `env` | `prod` |
| `buvid` | the device id: `Y`, then three characters, then 32 upper-case hex characters (36 in all), the Android id's rule with a one-letter prefix: an MD5 in upper case, preceded by its characters 2, 12 and 22 |
| `session_id` | 7 or 8 lower-case hex characters, one per launch (BiliFast's are 8) |
| `Accept` | `*/*`; like (`/x/v2/view/like`) `application/json` |
| `engine`, `Accept-Charset` | `ignet_http`, `UTF-8`, on the newer calls only |
| `Content-Type`, on a form | `application/x-www-form-urlencoded`, then `; charset=UTF-8` on the newer calls |

No call BiliFast makes had a `Referer`, an `Origin` or a cookie, but for a space's video list, which comes from a web container; BiliFast
leaves them out there too: two logins never go in one call.

`<model>` is the marketing name (`iPhone 17 Pro Max`), `<channel>` the store channel (`pink_overseas` on the App
Store outside China), `<iOS version>` the full one (`27.2.1`). `network/2` was read on Wi-Fi; mobile data's value is not
known. The app also sends `x-bili-ticket` and `x-bili-mid` (below), and `x-bili-trace-id`, `x-bili-aurora-eid`, `guestid`,
region headers and `x-bili-locale-bin`, which BiliFast doesn't.

On an iPad BiliFast names the iPad's own model, system and screen in these places and keeps every other label, `device`
included: no iPad's requests have been read.

### The newer calls

The app's calls leave through two networking stacks. The newer one's carry ` request_type/ktor`, the `engine` and
`Accept-Charset` headers and the phone's own locale in `s_locale` (`<language>_<region>`): 推荐, like, a comment's like, a
space and its videos. The others (nearly all heartbeats, history reports, 竖屏's feed, 不感兴趣, coin, favourites, search) have none of
these and a fixed `s_locale`. A few heartbeats left by the newer stack; BiliFast sends all of them as the older one does.

## The ticket: `bilibili.api.ticket.v1.Ticket/GetTicket`

`x-bili-ticket` is a JWT (HS256; `exp`, `iat`, `plt`, `buvid`) good for about 8 hours, sent with nearly every call, and
`x-bili-mid` the account's id beside it. 推荐 answers without them. A call refused while it carried a ticket (-101, -2,
HTTP 401 or 403) BiliFast sends once more without it. One refused by risk control (-352, -412, HTTP 412) it doesn't
send again. Either way the ticket is dropped and no new one asked for within the hour.

gRPC over `grpc.biliapi.net`: `application/grpc`, a 5-byte header, a gzip body, `te: trailers`. The request:

| Field | Value |
|---|---|
| 1, twice | the context, a key (1) and its value (2): `x-exbadbasket`, empty, then `x-fingerprint`, a protobuf of the phone's facts |
| 2 | the key id, `ec01` |
| 3 | HMAC-SHA256 over the decoded `x-bili-device-bin` header, then each context key and value in order |

The HMAC key is the same for everyone and known from several open projects. The answer: 1 the ticket, 2 `created_at`,
3 `ttl`, 4 an empty context.

Its headers: `authorization: identify_v1 <token>`, `buvid`, `x-bili-mid`, and protobufs in base64:
- `x-bili-device-bin`: 1 `1`, 2 the build, 3 the buvid, 4 `iphone`, 5 `ios`, 6 `phone`, 7 the channel, 8 `Apple`, 9 the
  model, 10 the iOS version, 13 the app version, 14 a 64-character device fingerprint id.
- `x-bili-metadata-bin`: 1 the token, 2 `iphone`, 3 `phone`, 4 the build, 5 the channel, 6 the buvid, 7 `ios`.
- `x-bili-fawkes-req-bin`: 1 `iphone`, 2 `prod`, 3 the session id. `x-bili-locale-bin`: 1 the app's locale, 2 the phone's,
  4 the time zone, 5 its offset. `x-bili-network-bin`: 1 `1` on Wi-Fi.

`x-fingerprint`, the fields that could be told apart: 1 `iOS`, 2 `1`, 3 the iOS version, 4 the time in ms, 5 a zero IDFA,
6 the IDFV, 7 the model, 8 `Apple`, 12 and 22 `false`, 14 `zh-Hans-CN`, 16 `WIFI`, 17 the region, 18 `Darwin`, 19 the memory,
20 `localhost`, 23 `1`, 24 and 25 the app's version and build, 26 the account, 27 the channel, 30 the fingerprint id. BiliFast
sends these and leaves the rest out, with field 16 of `x-bili-device-bin` (the `guestid`) and the `x-bili-restriction-bin`
header.

The fingerprint id: 32 upper-case hex characters, the local time it was made (`yyyyMMddHHmmss`), 16 more hex characters, and
the sum of the 31 bytes before it, modulo 256.

## Opening a video

gRPC on `grpc.biliapi.net`, with the ticket call's headers plus `x-bili-ticket`. Every answer was HTTP 200 with a gzip message and its
`grpc-status` in the trailer. BiliFast asks these first and the website's call when one fails (`bili_client_phone.dart`). The field
names are the public definitions'; the numbers are what the recording holds. `spmid` is the page the video plays on, `from_spmid`
the page before.

`View/View` and `PlayViewUnite` went out only for the video page (`spmid` `united.player-video-detail.0.0`), never for 竖屏 nor for
推荐's card playing in place; `DmSegMobile` went out for all three, each with its own `spmid`. BiliFast does the same and asks the
website for the other two's page and streams; with no source (离线缓存) it asks the website for the danmaku too.

The files themselves are signed with `platform=iphone`. The app fetches them with the User-Agent `Bilibili Freedoooooom/MarkII`
and no Referer. With a browser's headers a node answers 403, unless it already holds a copy (seen on Akamai), so
`BiliClient.mediaHeadersFor` picks the headers by the address.

Risk control refuses with HTTP 412 or the code -352 or -412, in `grpc-status`, `grpc-message`, `grpc-status-details-bin` or the
View's own error (8); `PlayViewUnite` has no such field. BiliFast then makes none of these calls until the next launch, and nothing it
was refused is asked of the website by itself. One of these calls still out at the refusal keeps its answer if that comes, but one that
fails after it, or leaves the video to the website, is given up with the same refusal. A refused View ends the open and its related
list, a refused stream the open (one asked for to renew the addresses only that renewal), a refused segment the fetching of danmaku until
the next open, a refused number the asking for it until another part; the rest of the page asks the website. So does 重试, and after a
refused stream a quality picked. After one that timed out (4 s) or couldn't connect it asks the website alone for a minute, then tries one; the
third timeout in a row ends them all until the next launch, as the third failure in a row ends one call.

`bilibili.app.viewunite.v1.View/View`, one call for what the website answers in five:

| Field | Value |
| --- | --- |
| 1 | aid (the definitions' 2 is the BV id, never sent beside it) |
| 3, 4, 5 | `from`, `spmid`, `from_spmid`, as the watch reports name them |
| 6 | 32 hex characters, new for each open |
| 7 | the player: 1 the quality asked (BiliFast sends `80`), 3 `17364`, 5 `1`, 7 `1`, 8 two pairs `short_edge` and `long_edge`, the screen in pixels |
| 8 | the feed card's `track_id`, only for a card that has one |
| 9 | pairs: `autoplay` `0` |
| 14 | `normal` |

The answer: 2 the video (1 aid, 2 cid, 3 seconds, 4 counts, 5 BV id, 6 copyright, 8 cover, 10 title), 3 what the account did (1 favourite,
2 like, 3 coins, 6 dislike; an absent one is 0, but without the message nothing is known), 4 the uploader (3 name, 4 fans as text,
5 videos as text, 6 and 7 the follow, 11 face, 12 mid), 5.1 the tabs, whose introduction holds modules by type (the definitions' `ModuleType`), 6 an `Any` of `ViewUgcAny` with the parts
(5). A module's data: 3 the description, tags and publish time (and 9.2, the 争议 notice), 22 the related list, 16 the season, 9 the staff,
7 the honour, 28 the 话题 and BGM chips (3 the name, 7 the kind, 10 the id). A season's episode gives its date as text (6, `2025年1月9日` or
`3天前`) and its length in seconds (13). A related
card's `basic_info` carries its own `track_id`.

`bilibili.app.playerunite.v1.Player/PlayViewUnite`:

| Field | Value |
| --- | --- |
| 1 | 1 aid, 2 cid, 3 the quality asked, 5 `17364`, 8 `1`, 10 `1` |
| 2, 3 | `spmid`, `from_spmid` |
| 4 | pairs: `short_edge`, `long_edge`, `is_need_view_info` `true`, `is_preview` `0`, `room_id` `0` |
| 8 | `normal` |

The answer's 1 is the stream: 1 the quality given, 3 milliseconds, 5 a stream for each quality with one codec, 6 the sound, 7 Dolby, 9
Hi-Res; a quality the account can't have comes without an address. 8.1 is where the account stopped: 1 seconds, 2 the part. 6.9 is `1` for a preview of a 充电
or paid video, which BiliFast leaves to the website. No stream says
where its init segment and index are, nor its full codec text: both are in the file's first bytes.

`bilibili.community.service.dm.v1.DM/DmSegMobile`: 1 aid, 2 cid, 3 `1`, 4 the segment from 1, 8 `1`, 10 `spmid`. The answer is the website's own
segment. `bilibili.app.playeronline.v1.PlayerOnline/PlayerOnline`: 1 aid, 2 cid, 3 `1` while it plays; the answer's 7 is the number as text.

Chapters, 人像防挡's mask and the seek preview stay on the website's calls: no video of the recording had the first two.

## The event log: `POST dataflow.biliapi.com/log/pbmobile/{realtime,unrealtime}?ios`

What the viewer does, in batches. The answer to each is 200 with the text `ok` and nothing else. Shows and stays go by
`realtime`, sent about 3 s after the first one waiting; clicks and pages by `unrealtime`, at most 30 a batch.

BiliFast sends 推荐's alone. Any answer but that `ok`, under a 200 too, is a refusal: it sends no more until the next launch.
A batch that gets no answer goes once more with the same numbers, then is dropped.

Headers: the newer calls' (`User-Agent`, `engine`, `Accept-Charset`), `app-key`, `env`, `buvid`, `session_id`, the ticket and
`x-bili-mid`, `Accept: application/json`, `Content-Type: application/octet-stream`, `Content-Encoding: gzip`,
`neuron-events` (how many events), `is-kmp-neuron: 1` and `x-bili-redirect: 1`.

The body is gzip over frames, one an event:
- `RDIO`, the frame's length (4 bytes, big-endian, the top bit set), a check byte, the frame. The check byte is a CRC-8
  (reflected, polynomial `0xB2`, start 0) of the length as 4 little-endian bytes without the top bit, xor `0xA9`.
- The frame: five pairs (1-byte key length, key, 4-byte big-endian length with the top bit set, value): `appId` `1`, `platform`
  `1`, `eventId`, `logId` `001538`, `appVersionCode` the build. Then a protobuf:

| Field | Value |
|---|---|
| 1 | the event's id |
| 2 | 1 `1`, 2 `1`, 3 and 6 the buvid, 4 the channel, 5 `Apple`, 7 the model, 8 the iOS version, 9 a fixed time in ms (by its place, the first launch; BiliFast keeps the moment it made the fingerprint id), 14 the ticket's fingerprint id, 15 the `session_id` |
| 3 | 1 `1` on Wi-Fi, 5 the version, 6 the build; 7 and 9, two short numbers, left out |
| 4 | the account |
| 5 | the event's time in ms |
| 6 | the log id, as text |
| 8 | the event's number, one higher each, kept across launches (BiliFast's jump to the next block of 200 at a launch) |
| 9 | the kind: 1 a page, 2 a click, 3 a show |
| 10 | on a page: 1 the page event before it, 4 `1` on some (BiliFast leaves it out), 5 its stay in ms, 6 its start, 7 its end |
| 12 | empty, on a show |
| 13 | the event's own keys and values, an entry each (1 the key, 2 the value) |
| 14 | `1` |
| 15 | when it was numbered, a few ms after 5 |
| 16 | when it was sent |
| 18 | entries `start_session_id`, 8 hex characters a launch, and `polaris_action_id`, empty |

推荐's events. Both card events carry `param`, `track_id`, `card_type`, `card_goto`, `goto`, `rcmd_reason`, `dalao_feature` as the
card's, `card_rel_id` (its `pos_rec_unique_id`), `card_material_id` empty, `position`, `style` `2`, `tm_card_play_state` `1`,
`event_policy` `1`, `process_name` `main`. `rcmd_reason` is `rcmd_reason_style`'s `text` on a card that names it only there;
`screen_width_dp` and `screen_height_dp` are the screen in points.

| Event | When | Beside those |
|---|---|---|
| `tm.recommend.feed-card.0.show` | a card is 80% on screen, once a card | `is_shouping` `1` right after a refresh, else `0`; `is_background` `2`, `is_insert_card` `0`, `is_night_follow` `0`, `sys_mode` `1`, `app_mode` `2`, `screen_width_dp`, `screen_height_dp` |
| `tm.recommend.feed-card.duration.show` | it falls under 80%, or 推荐 refreshes or is left; each time | `card_start_time`, `card_end_time` in ms |
| `tm.recommend.main-card.0.click` | a card opens its video | no `card_goto` and no `position`; `event_policy` `0`, `title`, `up_id`, `tid`, `rid` `0`, `event` `card_click`, `type` `traffic`, `page_from` `1`, `is_recover_card` `0`, `is_night_follow` `0`, `sys_mode`, `app_mode`, the screen, and empty `event_type`, `state`, `button_text`, `sub_goto`, `sub_param` |
| `tm.recommend.refresh-bar.0.show`, `.click` | 刚刚看到这里 comes on screen, is tapped | only `refresh_type` `1`, `process_name`, `event_policy` (`1`, `0`) |
| `tm.recommend.0.0.pv` | 推荐 is left | only `app_mode`, `sys_mode`, `is_night_follow`, `process_name`, `event_policy` `0`; its `mode` is left out |

`position` is the card's place in its own answer from 1, ads counted in; the stay's is one higher than the show's.

## 推荐: `GET app.bilibili.com/x/v2/feed/index`

Beside the common fields:

| Field | Value |
|---|---|
| `idx` | `0` with no cards, otherwise the `idx` of the list's first card (cards come in descending `idx`), for a refresh and for more below alike |
| `pull` | `1` for a refresh, `0` for more below |
| `flush` | `0` on the launch's first page, `6` for a pull down, `7` for a tap on 刚刚看到这里, `8` for more below, `20` when 推荐 renews itself (BiliFast doesn't) |
| `open_event` | `cold` on the launch's first page, otherwise empty |
| `login_event` | `2` on the launch's first page, otherwise `0` |
| `auto_refresh_state` | `1` |
| `autoplay_card` | `11` |
| `channel` | the store channel |
| `client_attr` | `1` |
| `column` | `2` |
| `device_form` | `phone` |
| `device_name` | the model |
| `fnval`, `fnver`, `force_host`, `fourk` | `17364`, `0`, `0`, `1` |
| `guidance`, `https_url_req` | `0`, `0` |
| `inline_danmu`, `inline_sound`, `inline_sound_cold_state` | `2`, `1`, `2` |
| `network`, `player_net` | `wifi`, `1` |
| `player_extra_content` | `{"short_edge":"1320","long_edge":"2868"}` (the screen in pixels) |
| `qn`, `qn_policy` | the viewer's own quality (`80`, `116`; BiliFast sends `80` on 自动), `0` |
| `recsys_mode`, `soft_fnval`, `video_mode`, `voice_balance`, `window_size_type` | `0`, `0`, `1`, `1`, `1` |

Left out on purpose: `ad_extra`, `banner_hash` and the `splash_*` fields, which belong to ads and the launch screen.
首页's tap was not read; BiliFast sends a pull's `6` for it.

The answer's cards are as the Android identity's (`card_goto`, `card_type`, `player_args`, `args`, `three_point_v2`
and the rest), with the big card (`inline_av_v2`) first. Each video card also carries `idx` (a number), `track_id`
(a string) and `report_flow_data` (a JSON string); its `uri` repeats the last two as `trackid` and
`report_flow_data`.

不感兴趣 (`GET /x/feed/dislike`): `goto`, `id`, `reason_ids` (the chosen reason's id; several are joined by `#`), `track_id`,
`mid` (the uploader), `tag_id` (the card's `args.tid`), `rid=0`, `ip_id` (the card's `args.ip_id`), `action_id` (8 upper-case
hex characters), `from_spmid` and `spmid` `tm.recommend.0.0`, `teenagers_age=16`. Taking it back (`GET
/x/feed/dislike/cancel`) sends the same fields with a new `action_id`. 反馈's form was not read; BiliFast sends its reason as
`feedback_id` with the other fields the same.

## Like and coin

`POST /x/v2/view/like` and `/x/v2/view/coin/add` name the play they are given in: `from`, `from_spmid`, `spmid`, `track_id`,
and `action_id`, `source=view_vvoucher`, `goto` empty. Like adds `channel`, `ogv_type=0` and an empty `token`, coin
`avtype=1` and `teenagers_age=16`.

## 关注, 收藏 and a comment's 点赞 on the video page

- 关注: gRPC `bilibili.relation.interface.v1.RelationInterface/ModifyRelation`, whose field names no public source has: 1 the person, 2 `1` to
  follow and `2` to undo, 3 `22`, 4 the page's name, 5 a JSON with `entity` `video` and `entity_id` the cid, 6 `from_spmid`, 7 `track_id`, 8 an
  id of 8 hex digits, one a page. The answer is empty: `grpc-status` 0 alone says it was done. BiliFast sends the video page's `spmid` as 4.
- 收藏: `POST api.bilibili.com/x/v3/fav/resource/batch-deal` with `resources` (`<aid>:2`), `add_media_ids` (`0` for the default folder),
  `action_id` and `extra`, a JSON with `spmid` and `from_spmid`; out of every folder by `unfav-all` with `rid`, `type=2`, `action_id`, `spmid`,
  `from_spmid`. Removing from some folders was not recorded: BiliFast asks the website for it.
- A comment's 点赞: `POST api.bilibili.com/x/v2/reply/action`, by the newer stack, with `oid`, `type`, `rpid`, `action`, `scene=detail`, `spmid`,
  `from_spmid`, `track_id`, `channel`, `container_uuid` (a lower-case UUID, one a list) and `scm_action_id` (8 hex digits). The app also names
  the list's `ordering`, which BiliFast leaves out.

A tap the server refused is asked of the website; one with no answer, or a server's fault for an answer, may have been done and is not
repeated.

## Search

- 综合: gRPC `bilibili.polymer.app.search.v1.Search/SearchAll`: 1 the word, 8 the hours from UTC, 10 (1 `20` rows, 2 the last answer's mark), 11
  the player's fields (as View's 7), 12 pairs, of which `from_trackid` is the grey word's `trackid` when that word is searched. The app also names
  where the search came from (6), which BiliFast leaves out. Rows are mixed: 37 is a video, with its `bvid` and cid in 6.2. 11.1 is the next page's mark; no
  second page was recorded. 筛选 and 用户 stay the website's.
- The grey word: gRPC `bilibili.app.interface.v1.Search/DefaultWords`: 1 `1`, 2 `2` and 5 `tm` at launch; the answer has 1 `trackid`, 3 the text shown, 4 the word.
- 搜索发现 and 热搜: `GET app.bilibili.com/x/v2/search/square`, a list of groups by `type`: `trending`, `history`, `recommend`.

## 历史记录 and 收藏夹

- 历史记录: gRPC `bilibili.app.interface.v1.History/CursorV2`: 1 the cursor (1 the last row's time, 2 `3`; empty for the first page), 2 `archive`, 4 the
  player's fields. Its devices are 1 phone, 2 iPad, 3 PC, 4 TV, 5 car, 6 other, 7 Android tablet, not the website's numbers.
- The account's own folders: `GET api.bilibili.com/x/v3/fav/tab/my_fav`, each with its first three videos. `fid` is the folder's id; `id` is a part of it.

## Where a play comes from

`from` and `from_spmid` of its reports, with `spmid` the video page's unless named:

| Opened from | `from` | `from_spmid` | `track_id` |
|---|---|---|---|
| 推荐 card | `7` | `tm.recommend.0.0` | yes |
| 推荐's big card, playing in place | `76` | `tm.recommend.0.0`, `spmid` the same | yes |
| 相关视频 | `2` | `united.player-video-detail.relatedvideo.0` | yes |
| Search | `3` or `6` | `search.search-result.0.0` | yes |
| A space's videos | `66` | `main.space.0.0` | no |
| A space's 动态 | `6` | `default-value` | no |
| The 动态 tab | `6` | `dt.dt.video.0` | yes |
| The 动态 tab, playing in place | `7130` | `dt.dt.video.0`, `spmid` the same | yes |
| History | `64` | `main.my-history.0.0` | no |
| Favourites | `6` | `playlist.playlist-detail.0.0` | no |
| 稍后再看 | `6` | `main.later-watch.0.0` | no |
| 竖屏, swiped to | `default-value` | the entry page's | yes |

A search's videos all carry the answer's own `track_id`; `6` is for a video in an ad's row, which BiliFast never shows. BiliFast's 动态 tab
comes from the website's API, which gives no `track_id`, so its plays send it empty, as does a 相关视频 card or a search result of the
website's.
动态's plays in place are not reported.

In a 收藏 or 稍后再看 queue the videos after the first name their list, and one that follows from 相关视频 names 相关视频. That is
a reading of the table, not recorded.

## A play's reports

For a video opened from a 推荐 card, in order:

1. As playback starts: a start heartbeat, every time field `0`, `start_ts=0`.
2. As the play ends (the page left, the next video, the video finishing): an end heartbeat with the times, then a
   history report.

The app also posts an encrypted play-start report (`/x/report/click/ios`) beside the start heartbeat, and logs
events to `dataflow.biliapi.com`; neither is reproduced.

### Heartbeat: `POST api.bilibili.com/x/report/heartbeat/mobile`

A signed form (`application/x-www-form-urlencoded`), the common fields and:

| Field | Start | End |
|---|---|---|
| `aid`, `cid`, `mid` | the video, its part, the account | same |
| `type`, `sub_type` | `3`, `0` | same |
| `epid`, `sid`, `epid_status` | `0` | same |
| `session`, `sessionID` | one 32-character lower-case hex id per play, the same value in both | same |
| `start_ts` | `0` | Unix seconds when the play began |
| `played_time` | `0` | seconds of the video played |
| `actual_played_time` | `0` | seconds spent playing |
| `total_time` | `0` | seconds since the play began, pauses included |
| `paused_time` | `0` | seconds paused |
| `last_play_progress_time` | `0` | the position at the end |
| `max_play_progress_time` | `0` | the furthest position reached |
| `list_play_time`, `miniplayer_play_time` | `0` | `0` |
| `video_duration` | the video's length | same |
| `quality` | the playing quality (`80`) | same |
| `play_type` | `1` | `1` |
| `play_mode` | `1` | `1` |
| `play_status`, `user_status` | `0` | `0` |
| `auto_play` | `0` for a video the user opened, `99` for one that followed on its own | same |
| `network_type` | `1` (Wi-Fi) | same |
| `is_audio_play`, `is_auto_qn` | `2`, `0` | same |
| `cur_language`, `perfer_type` | empty | empty |
| `from` | `7` on the video page (`default-value` in 竖屏's feed) | same |
| `from_spmid` | `tm.recommend.0.0` from a 推荐 card | same |
| `spmid` | `united.player-video-detail.0.0` on the video page, `main.ugc-video-detail-vertical.0.0` in 竖屏 | same |
| `track_id` | the card's `track_id` | same |
| `report_flow_data` | the card's `report_flow_data`, left out when the card had none | same |
| `extra` | `{"player_report_json":"","material_no":""}` | same |
| `idfa` | `00000000-0000-0000-0000-000000000000` (tracking not allowed) | same |
| `idfv` | iOS's identifierForVendor | same |
| `teenagers_age` | `16` | same |
| `polaris_action_id` | 8 upper-case hex characters, new for each report | same |

The big card playing in place is a play of its own: `auto_play=2`, `user_status=1`, `is_auto_qn=1`, `list_play_time` the
seconds played in the end report, and a history report with `source=tianma-inline`. Opening its page ends it and starts
another. BiliFast sends its start heartbeat only once something has played.

In the capture an 8 s play of a 10 s video ended with `played_time=8`, `actual_played_time=8`, `total_time=8`,
`last_play_progress_time=7`, `max_play_progress_time=7`. The end report's `extra` also names the stream's file,
which is left out. The answer is a small JSON with `code` 0.

### History: `POST api.bilibili.com/x/v2/history/report`

A signed form, the common fields and: `aid`, `cid`, `type=3`, `sub_type=0`, `epid=0`, `sid=0`, `progress` (seconds,
`-1` for a video watched to its end), `duration`, `start_ts` (when the play began), `device_ts` (now), `scene=front`,
`teenagers_age=16`, and `source`. `source` goes only with 竖屏 (`story-single`,
`story-series`) and plays in place (`tianma-inline`, `dynamic-inline`); the video page's plays leave it out.

## 竖屏's feed: `GET app.bilibili.com/x/v2/feed/index/story`

Signed as the iPhone identity with the app token, the common fields and:

| Field | First page | Later pages |
|---|---|---|
| `aid`, `cid` | the video 竖屏 was entered on | the same |
| `trackid` | the entry card's `track_id` | the same |
| `display_id` | `1` | `2`, `3`, … |
| `pull` | `1` | `0` |
| `from`, `from_spmid`, `spmid` | `7`, `tm.recommend.0.0` (from a 推荐 card), `main.ugc-video-detail-vertical.0.0` | left out |
| `auto_play`, `open_event`, `epid`, `ogv_style` | `0`, `cold`, `0`, `0` | left out |
| `contain`, `video_mode`, `voice_balance`, `client_attr` | `0`, `1`, `1`, `1` | the same |
| `collection_second_feed_iaa`, `material_no`, `room_id` | `1`, `0`, `0` | the same |
| `extra_content` | `{"story_video_bg_play_listen":"0"}` | the same |
| `fnval`, `fnver`, `force_host`, `fourk`, `qn`, `qn_policy`, `soft_fnval` | `17364`, `0`, `0`, `1`, `120`, `0`, `0` | the same |
| `network`, `player_net`, `player_extra_content` | `wifi`, `1`, the screen in pixels | the same |
| `product_id`, `product_type`, `server_name`, `sp_id` | empty | empty |
| `teenagers_age` | `16` | the same |

`ad_extra` is left out. The official app asks again once the user is within three videos of the end.

The answer is `data.items` and `data.config`. The first page's first item is the entered video itself. An item's
`goto` is `vertical_av` (a video), `vertical_live` or `vertical_ad_av`. A video item carries `bvid`, `title`,
`cover`, `ff_cover` (its first frame), `duration`, `dimension` (`width`, `height`, `rotate`), `player_args` (`aid`,
`cid`), `owner` (`mid`, `name`, `face`, `fans`, `relation.status`), `stat` (`view`, `like`, `reply`, `coin`,
`favorite`, `share`, `danmaku`), `track_id`, `report_flow_data` (not on every item), `idx`, and where they apply
`season` (`title`, `current_index`, `total`), `staff_info`, `desc`, `pubdate`. `config.swipe_opacity.other_ui_alpha_percent`
is `10`: the controls' opacity while the page moves.

A play in 竖屏 reports with `spmid=main.ugc-video-detail-vertical.0.0`, `from=default-value`, the entry's
`from_spmid`, the item's own `track_id` and `report_flow_data`, `auto_play` `0` for the entered video and `99` for
each one swiped to; its history report's `source` is `story-single` for the entered video and `story-series` after.
