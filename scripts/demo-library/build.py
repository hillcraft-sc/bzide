"""Builds the whole made-up library: tagged MP3s with a cover on every track.

    python build.py <output folder>

Layout: <folder>/<Artist>/<Album>/<NN> - <Title>.mp3 and cover.jpg, which
Navidrome can scan as is. Needs numpy, Pillow and ffmpeg on the PATH.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

from catalog import ALBUMS
from covers import cover
from genres import GENRES as OTHER_GENRES
from synth import GENRES as SYNTHWAVE, write_wav

RENDERERS = {**SYNTHWAVE, **OTHER_GENRES}


def safe(name):
    return name.replace("/", "-")


def build_track(out_dir, cover_path, genre, artist, album, year, number, total, title, seed, seconds):
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "track.wav"
        write_wav(str(wav), RENDERERS[genre](seconds, seed))
        target = out_dir / f"{number:02d} - {safe(title)}.mp3"
        subprocess.run([
            "ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-i", str(cover_path),
            "-map", "0:a", "-map", "1", "-c:a", "libmp3lame", "-b:a", "192k", "-id3v2_version", "3",
            "-metadata", f"title={title}", "-metadata", f"artist={artist}", "-metadata", f"album_artist={artist}",
            "-metadata", f"album={album}", "-metadata", f"genre={genre}", "-metadata", f"date={year}",
            "-metadata", f"track={number}/{total}",
            "-metadata:s:v", "title=Album cover", "-metadata:s:v", "comment=Cover (front)", str(target),
        ], check=True)
    return target


if __name__ == "__main__":
    root = Path(sys.argv[1])
    for index, (genre, artist, album, year, tracks) in enumerate(ALBUMS):
        out_dir = root / safe(artist) / safe(album)
        out_dir.mkdir(parents=True, exist_ok=True)
        cover_path = out_dir / "cover.jpg"
        cover(genre, artist, album).save(cover_path, quality=93)
        for number, title in enumerate(tracks, start=1):
            seed = index * 100 + number
            seconds = 190 + (seed * 37) % 80  # 3:10 to 4:29, so positions like 1:30 look natural
            print(build_track(out_dir, cover_path, genre, artist, album, year, number, len(tracks), title, seed, seconds), flush=True)
