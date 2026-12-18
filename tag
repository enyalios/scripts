#!/bin/bash
set -e

usage() {
    cat <<'EOF'
usage: tag FILE

Opens FILE's tags in vim; saving applies them with ffmpeg (no re-encoding).
Works on M4A/MP4, MP3, FLAC, Ogg Vorbis and Ogg Opus.

A blank value (e.g. "genre=") removes that tag.
Extra "key=value" lines are added as tags.
Quitting without changes leaves the file untouched.
EOF
}

[[ $1 == @(-h|--help) ]] && { usage; exit; }
[[ $1 ]] || { usage >&2; exit 1; }

file=$1

# Fields shown in the editor, in order; the names are ffmpeg's generic metadata keys
fields=(title artist album date track genre comment)

# Ogg tags live on the audio stream, everything else's on the file
case ${file,,} in
    *.ogg|*.oga|*.opus)             spec=':s:a:0' ;;
    *.flac|*.mp3|*.m4a|*.m4b|*.mp4) spec='' ;;
    *) echo "unsupported file extension: .${file##*.}" >&2; exit 1 ;;
esac

# Reads both kinds; also fails (and exits) with a clear message if the file is missing
tags=$(ffprobe -v error -select_streams a:0 -show_entries format_tags:stream_tags -- "$file")

tmp=$(mktemp --suffix=.tag)
out=$(mktemp -p "$(dirname -- "$file")" ".tag.XXXXXX.${file##*.}")
trap 'rm -f "$tmp" "$out"' EXIT

for fld in "${fields[@]}"; do
    echo "$fld=$(sed -n "s/^TAG:$fld=//Ip" <<<"$tags")"
done > "$tmp"

before=$(cksum "$tmp")
vim "$tmp"
[[ $(cksum "$tmp") == "$before" ]] && echo "no changes, nothing written" && exit

# Vorbis comments (Ogg, FLAC) are conventionally uppercase. ffmpeg itself converts
# album_artist/track/disc to ALBUMARTIST/TRACKNUMBER/DISCNUMBER, so leave those alone.
[[ ${file,,} == *.@(ogg|oga|opus|flac) ]] && sed -Ei '/^(album_artist|track|disc)=/!s/^[^=]*/\U&/' "$tmp"

# One -metadata option per key=value line. Process substitution (not a pipe)
# keeps the loop in this shell, so args survives it.
args=()
while IFS= read -r line; do
    args+=(-metadata"$spec" "$line")
done < <(grep '^[^=]\+=' "$tmp")

# Copy every stream untouched (keeps MP3/M4A/FLAC cover art), write to a temp file
# beside the original, then replace it.
ffmpeg -nostdin -v error -y -i "$file" -map 0 -c copy "${args[@]}" "$out"
chmod --reference="$file" "$out"
mv -f -- "$out" "$file"
