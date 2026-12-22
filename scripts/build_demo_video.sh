#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ASSETS_DIR="$PROJECT_DIR/assets"
SHOTS_DIR="$ASSETS_DIR/screenshots"
TMP_DIR="$PROJECT_DIR/build/video-tmp"
FFMPEG="/opt/homebrew/bin/ffmpeg"

rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"

# Create a clean side-by-side Light & Dark Menu Bar contrast slide (1920x1080)
"$FFMPEG" -y -loglevel error \
    -f lavfi -i "color=c=#080C16:s=1920x1080:d=1" \
    -i "$SHOTS_DIR/menubar-popover-dark.png" \
    -i "$SHOTS_DIR/menubar-popover-light.png" \
    -filter_complex "\
        [1:v]scale=-1:940:flags=lanczos[dark]; \
        [2:v]scale=-1:940:flags=lanczos[light]; \
        [0:v][dark]overlay=(W/2-w-28):(H-h)/2[bg1]; \
        [bg1][light]overlay=(W/2+28):(H-h)/2" \
    -frames:v 1 "$TMP_DIR/slide-menubar-pair.png"

fit_slide() {
    local src="$1"
    local dst="$2"
    "$FFMPEG" -y -loglevel error \
        -i "$src" \
        -vf "scale=1920:1080:force_original_aspect_ratio=decrease:flags=lanczos,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=#080C16,setsar=1" \
        -frames:v 1 "$dst"
}

fit_slide "$ASSETS_DIR/social-preview.png"                   "$TMP_DIR/s1.png"
cp        "$TMP_DIR/slide-menubar-pair.png"                   "$TMP_DIR/s2.png"
fit_slide "$SHOTS_DIR/dashboard-overview.png"                 "$TMP_DIR/s3.png"
fit_slide "$SHOTS_DIR/dashboard-hogs.png"                     "$TMP_DIR/s4.png"
fit_slide "$SHOTS_DIR/dashboard-system-breakdown.png"         "$TMP_DIR/s5.png"
fit_slide "$SHOTS_DIR/dashboard-reclaim.png"                  "$TMP_DIR/s6.png"
fit_slide "$SHOTS_DIR/widgets-showcase.png"                   "$TMP_DIR/s7.png"
fit_slide "$SHOTS_DIR/onboarding-access.png"                  "$TMP_DIR/s8.png"

echo "==> Encoding assets/demo.mp4 (1080p H.264)..."
"$FFMPEG" -y -loglevel error \
    -loop 1 -t 2.6 -i "$TMP_DIR/s1.png" \
    -loop 1 -t 2.8 -i "$TMP_DIR/s2.png" \
    -loop 1 -t 2.8 -i "$TMP_DIR/s3.png" \
    -loop 1 -t 2.8 -i "$TMP_DIR/s4.png" \
    -loop 1 -t 3.2 -i "$TMP_DIR/s5.png" \
    -loop 1 -t 2.6 -i "$TMP_DIR/s6.png" \
    -loop 1 -t 3.0 -i "$TMP_DIR/s7.png" \
    -loop 1 -t 2.4 -i "$TMP_DIR/s8.png" \
    -filter_complex "\
        [0:v]fps=30,format=yuv420p[v0]; \
        [1:v]fps=30,format=yuv420p[v1]; \
        [2:v]fps=30,format=yuv420p[v2]; \
        [3:v]fps=30,format=yuv420p[v3]; \
        [4:v]fps=30,format=yuv420p[v4]; \
        [5:v]fps=30,format=yuv420p[v5]; \
        [6:v]fps=30,format=yuv420p[v6]; \
        [7:v]fps=30,format=yuv420p[v7]; \
        [v0][v1]xfade=transition=fade:duration=0.45:offset=2.15[x1]; \
        [x1][v2]xfade=transition=fade:duration=0.45:offset=4.50[x2]; \
        [x2][v3]xfade=transition=fade:duration=0.45:offset=6.85[x3]; \
        [x3][v4]xfade=transition=fade:duration=0.45:offset=9.20[x4]; \
        [x4][v5]xfade=transition=fade:duration=0.45:offset=11.95[x5]; \
        [x5][v6]xfade=transition=fade:duration=0.45:offset=14.10[x6]; \
        [x6][v7]xfade=transition=fade:duration=0.45:offset=16.65[vout]" \
    -map "[vout]" \
    -c:v libx264 -preset medium -crf 21 -pix_fmt yuv420p -movflags +faststart \
    "$ASSETS_DIR/demo.mp4"

echo "==> Encoding assets/demo.gif (2-pass palettegen/paletteuse)..."
make_gif() {
    local fps="$1"
    local width="$2"
    local colors="$3"
    "$FFMPEG" -y -loglevel error -i "$ASSETS_DIR/demo.mp4" \
        -vf "fps=${fps},scale=${width}:-1:flags=lanczos,palettegen=max_colors=${colors}:stats_mode=diff" \
        "$TMP_DIR/palette.png"
    "$FFMPEG" -y -loglevel error -i "$ASSETS_DIR/demo.mp4" -i "$TMP_DIR/palette.png" \
        -lavfi "fps=${fps},scale=${width}:-1:flags=lanczos[x];[x][1:v]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" \
        "$ASSETS_DIR/demo.gif"
}

make_gif 10 860 128
GIF_BYTES=$(stat -f%z "$ASSETS_DIR/demo.gif")
if [[ "$GIF_BYTES" -gt 6000000 ]]; then
    echo "    GIF is $((GIF_BYTES / 1024)) KB (>6 MB), optimizing..."
    make_gif 8 720 96
fi
if [[ "$(stat -f%z "$ASSETS_DIR/demo.gif")" -gt 6000000 ]]; then
    echo "    GIF still >6 MB, compacting..."
    make_gif 6 640 64
fi

rm -rf "$TMP_DIR"
ls -lh "$ASSETS_DIR/demo.mp4" "$ASSETS_DIR/demo.gif"
