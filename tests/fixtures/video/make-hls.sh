#!/usr/bin/env bash
set -euo pipefail
out=${1:?Give an output directory for the generated fixtures}
mkdir -p "$out"

for variant in low high; do
    case "$variant" in
        low) size=320x180 ;;
        high) size=640x360 ;;
    esac
    ffmpeg -v error -y -f lavfi -i "testsrc2=size=$size:rate=24:duration=6" \
        -an -c:v libx264 -g 24 -f hls -hls_time 1 -hls_playlist_type vod "$out/$variant.m3u8"
done
ffmpeg -v error -y -f lavfi -i 'sine=frequency=440:sample_rate=48000:duration=6' \
    -vn -ac 2 -c:a aac -f hls -hls_time 1 -hls_playlist_type vod "$out/audio.m3u8"
cat > "$out/master.m3u8" <<'EOF'
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="shared",NAME="English",LANGUAGE="en",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=420000,RESOLUTION=320x180,CODECS="avc1.64000c,mp4a.40.2",AUDIO="shared"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360,CODECS="avc1.64001e,mp4a.40.2",AUDIO="shared"
high.m3u8
EOF
ffmpeg -v error -y -f lavfi -i 'testsrc2=size=320x180:rate=24:duration=6' \
    -f lavfi -i 'sine=frequency=880:sample_rate=48000:duration=6' -c:v libx264 -c:a aac -ac 2 "$out/embedded.mp4"
