#pragma once

// YouTube Music answers for tst_ytm.cpp, kept apart from moc, which reads
// raw strings poorly.
namespace {
const char *const kFixture0 = R"({"musicResponsiveListItemRenderer": {
            "flexColumns": [
              {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "Believer",
                 "navigationEndpoint": {"watchEndpoint": {"videoId": "7wtfhZwyrcc", "watchEndpointMusicSupportedConfigs": {"watchEndpointMusicConfig": {"musicVideoType": "MUSIC_VIDEO_TYPE_ATV"}}}}}]}}},
              {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [
                 {"text": "Song"}, {"text": " • "},
                 {"text": "Imagine Dragons", "navigationEndpoint": {"browseEndpoint": {"browseId": "UC0aXrjVxG5pZr99v77wZdPQ"}}},
                 {"text": " & "}, {"text": "Lil Wayne"}, {"text": " • "},
                 {"text": "Evolve", "navigationEndpoint": {"browseEndpoint": {"browseId": "MPREb_q16Gzaa1WK8"}}},
                 {"text": " • "}, {"text": "3:24"}]}}}],
            "thumbnail": {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [{"url": "https://lh3.googleusercontent.com/x=w60-h60-l90-rj"}, {"url": "https://lh3.googleusercontent.com/x=w120-h120-l90-rj"}]}}}
        }})";
const char *const kFixture1 = R"({"musicResponsiveListItemRenderer": {
            "index": {"runs": [{"text": "3"}]},
            "flexColumns": [
              {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "River"}]}}},
              {"musicResponsiveListItemFlexColumnRenderer": {"text": {}}}],
            "fixedColumns": [{"musicResponsiveListItemFixedColumnRenderer": {"text": {"runs": [{"text": "1:01:05"}]}}}],
            "playlistItemData": {"videoId": "abcdefghijk"}
        }})";
const char *const kFixture2 = R"({"musicCarouselShelfRenderer": {
            "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "Albums"}]},
               "moreContentButton": {"buttonRenderer": {"navigationEndpoint": {"browseEndpoint": {"browseId": "MPADUC0aXrjVxG5pZr99v77wZdPQ", "params": "ggMIegYIARoCAQI%3D"}}}}}},
            "contents": [
              {"musicTwoRowItemRenderer": {"title": {"runs": [{"text": "Evolve"}]}, "subtitle": {"runs": [{"text": "Album"}, {"text": " • "}, {"text": "2017"}]},
                 "navigationEndpoint": {"browseEndpoint": {"browseId": "MPREb_q16Gzaa1WK8", "browseEndpointContextSupportedConfigs": {"browseEndpointContextMusicConfig": {"pageType": "MUSIC_PAGE_TYPE_ALBUM"}}}}}},
              {"musicTwoRowItemRenderer": {"title": {"runs": [{"text": "Podcast"}]},
                 "navigationEndpoint": {"browseEndpoint": {"browseId": "MPSPx", "browseEndpointContextSupportedConfigs": {"browseEndpointContextMusicConfig": {"pageType": "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE"}}}}}},
              {"musicTwoRowItemRenderer": {"title": {"runs": [{"text": "Coldplay"}]}, "subtitle": {"runs": [{"text": "Artist"}]},
                 "navigationEndpoint": {"browseEndpoint": {"browseId": "UCDPM_n1atn2ijUwHd0NNRQw", "browseEndpointContextSupportedConfigs": {"browseEndpointContextMusicConfig": {"pageType": "MUSIC_PAGE_TYPE_ARTIST"}}}}}}]
        }})";
const char *const kFixture3 = R"({"musicNavigationButtonRenderer": {"buttonText": {"runs": [{"text": "Chill"}]},
            "solid": {"leftStripeColor": 4294940672},
            "clickCommand": {"browseEndpoint": {"browseId": "FEmusic_moods_and_genres_category", "params": "ggMPOg1"}}}})";
const char *const kFixture4 = R"({"playabilityStatus": {"status": "LOGIN_REQUIRED", "reason": "Sign in to confirm you're not a bot"}})";
const char *const kFixture5 = R"({"playabilityStatus": {"status": "OK"}, "streamingData": {"adaptiveFormats": [
                {"itag": 251, "mimeType": "audio/webm; codecs=\"opus\"", "bitrate": 140000, "url": "https://rr1.googlevideo.test/videoplayback?itag=251&n=abc&expire=9999999999"},
                {"itag": 140, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "bitrate": 130000, "contentLength": "3000", "url": "https://rr1.googlevideo.test/videoplayback?itag=140&expire=9999999999"},
                {"itag": 137, "mimeType": "video/mp4", "bitrate": 4000000, "url": "https://rr1.googlevideo.test/videoplayback?itag=137"}]}})";
} // namespace

// Signing in: the account menu, and what a page says of itself.
const char *kAccountMenu = R"({"actions":[{"openPopupAction":{"popup":{"multiPageMenuRenderer":{"header":{"activeAccountHeaderRenderer":{
                "accountName":{"runs":[{"text":"Ann Example"}]},"channelHandle":{"runs":[{"text":"@ann"}]},
                "accountPhoto":{"thumbnails":[{"url":"https://yt3.ggpht.com/s","width":48},{"url":"https://yt3.ggpht.com/l","width":108}]}}}}}}}]})";
const char *kPageOut = R"({"in":false,"visitor":"v","id":"","user":""})";
const char *kPageEarly = R"({"in":true,"visitor":"v","id":"","user":"0"})";
const char *kPageOwn = R"({"in":true,"visitor":"Cg%3D%3D","id":"123||","user":"0"})";
const char *kPageBrand = R"("{\"in\":true,\"visitor\":\"v\",\"id\":\"77||123\",\"user\":\"2\"}")";

// The account's library: likes in two parts, playlists, albums, nobody followed.
const char *kLiked = R"({"contents":{"singleColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"musicPlaylistShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"vid00000001"},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"One","navigationEndpoint":{"watchEndpoint":{"videoId":"vid00000001"}}}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Ann","navigationEndpoint":{"browseEndpoint":{"browseId":"UCann"}}}]}}}]}}],"continuations":[{"nextContinuationData":{"continuation":"more"}}]}}]}}}}]}}})";
const char *kLikedMore = R"({"continuationContents":{"musicPlaylistShelfContinuation":{"contents":[{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"vid00000002"},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Two","navigationEndpoint":{"watchEndpoint":{"videoId":"vid00000002"}}}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Ann","navigationEndpoint":{"browseEndpoint":{"browseId":"UCann"}}}]}}}]}}]}}})";
const char *kLists = R"({"contents":{"singleColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"gridRenderer":{"items":[{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Liked Music","navigationEndpoint":{"browseEndpoint":{"browseId":"VLLM","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_PLAYLIST"}}}}}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"VLLM","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_PLAYLIST"}}}}}},{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Road","navigationEndpoint":{"browseEndpoint":{"browseId":"VLPL1","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_PLAYLIST"}}}}}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"VLPL1","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_PLAYLIST"}}}}}}]}}]}}}}]}}})";
const char *kAlbums = R"({"contents":{"singleColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"gridRenderer":{"items":[{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Album","navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_1","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_ALBUM"}}}}}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_1","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_ALBUM"}}}}}}]}}]}}}}]}}})";
const char *kCharts = R"({"header":{"musicHeaderRenderer":{"title":{"runs":[{"text":"Charts"}]}}},"frameworkUpdates":{"entityBatchUpdate":{"mutations":[{"payload":{"musicFormBooleanChoice":{"opaqueToken":"JP","selected":true}}},{"payload":{"musicForm":{"id":"x"}}},{"payload":{"musicFormBooleanChoice":{"opaqueToken":"IN"}}},{"payload":{"musicFormBooleanChoice":{"opaqueToken":"ZZ"}}}]}},"contents":{"singleColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[]}}}}]}}})";

// Lyrics with the time of every word.
const char *kTtml = R"(<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word"><head><metadata><iTunesMetadata><transliterations><transliteration xml:lang="ja-Latn"><text for="L1"><span begin="21.5" end="22">horudo</span> <span begin="22" end="23">on</span></text></transliteration></transliterations></iTunesMetadata></metadata></head><body dur="3:07.508"><div begin="21.5" end="70"><p begin="21.5" end="24" itunes:key="L1" ttm:agent="v1"><span begin="21.5" end="22">Hold</span> <span begin="22" end="23">on</span><span ttm:role="x-bg" begin="23" end="24"><span begin="23" end="23.4">(oh</span> <span begin="23.4" end="24">yeah)</span></span></p><p begin="1:02.250" end="1:05" itunes:key="L2">One line, no words</p></div></body></tt>)";
const char *kKrc = "[ti:\u541b\u306e\u6b4c]\n[kana:1\u304d\u307f1\u3046\u305f1\u304d\u307f1\u3046\u305f1\u304d\u307f1\u3046\u305f]\n"
                   "[0,1000]<0,300,0>\u541b<300,300,0>\u306e<600,300,0>\u6b4c<900,50,0> - Ann\n[1000,1000]<0,500,0>Lyrics\uff1a<500,500,0>Ann\n"
                   "[5000,2000]<0,500,0>\u541b<500,200,0>\u306f<700,100,0> <800,600,0>\u6b4c<1400,600,0>\u3046\n"
                   "[8000,2000]<0,1000,0>\u541b<1000,1000,0>\u6b4c\n";
