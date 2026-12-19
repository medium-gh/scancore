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
                {"itag": 140, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "bitrate": 130000, "url": "https://rr1.googlevideo.test/videoplayback?itag=140&expire=9999999999"},
                {"itag": 137, "mimeType": "video/mp4", "bitrate": 4000000, "url": "https://rr1.googlevideo.test/videoplayback?itag=137"}]}})";
} // namespace
