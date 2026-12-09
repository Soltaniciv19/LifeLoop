#!/usr/bin/env python3
"""Create the LifeLoop icon and prepare gapless loops from the supplied recordings."""
import json
import shutil
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

APP = Path(__file__).resolve().parents[1] / "LifeLoop"
RECORDINGS = {
    # The trim points remove the source fades and the lake recording’s silent tail.
    "rain": ("juliush-rain-and-thunder-nature-sounds-7803.mp3", 1.0, 1.5, 160_000),
    "forest": ("soundreality-nature-forest-sound-537925.mp3", 3.0, 0.25, 160_000),
    "lake": ("freesound_community-nature-at-the-lake-17890.mp3", 0.10, 1.15, 96_000),
}


def make_loop(source, destination, trim_start, trim_end):
    with wave.open(str(source), "rb") as audio:
        rate = audio.getframerate()
        channels = audio.getnchannels()
        first_frame = round(trim_start * rate)
        usable_frames = audio.getnframes() - first_frame - round(trim_end * rate)
        audio.setpos(first_frame)
        frames = np.frombuffer(audio.readframes(usable_frames), dtype="<i2").reshape(-1, channels)

    overlap = round(1.5 * rate)
    angle = np.linspace(0, np.pi / 2, overlap)[:, None]
    blend = frames[-overlap:] * np.cos(angle) + frames[:overlap] * np.sin(angle)
    blend = np.rint(blend).clip(-32768, 32767).astype("<i2")
    loop = np.concatenate((frames[overlap:-overlap], blend))
    with wave.open(str(destination), "wb") as audio:
        audio.setparams((channels, 2, rate, len(loop), "NONE", "not compressed"))
        audio.writeframes(loop.tobytes())


def write_audio():
    audio_folder = APP / "Audio"
    with tempfile.TemporaryDirectory() as folder:
        for name, (filename, trim_start, trim_end, bitrate) in RECORDINGS.items():
            source = audio_folder / "Sources" / filename
            decoded = Path(folder) / "decoded.wav"
            loop = Path(folder) / "loop.wav"
            encoded = Path(folder) / "loop.m4a"
            subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16", str(source), str(decoded)], check=True)
            make_loop(decoded, loop, trim_start, trim_end)
            subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", str(bitrate),
                            str(loop), str(encoded)], check=True)
            shutil.move(str(encoded), audio_folder / f"{name}.m4a")
            decoded.unlink()
            loop.unlink()


def write_icon():
    destination = APP / "Assets.xcassets/AppIcon.appiconset"
    size = 1024
    y, x = np.mgrid[0:size, 0:size] / size
    light = np.clip(0.68 * (1 - y) + 0.38 * x, 0, 1)
    base = np.array([16, 48, 39]) + light[..., None] * np.array([49, 58, 44])
    image = Image.fromarray(base.astype("uint8"), "RGB").convert("RGBA")
    margin = 92
    frame = (margin, margin, size - margin, size - margin)
    alpha = Image.new("L", image.size)
    ImageDraw.Draw(alpha).rounded_rectangle(frame, radius=184, fill=255)
    image.putalpha(alpha)

    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((99, 99, 925, 925), radius=177, outline=(106, 146, 117), width=3)
    for offset in range(5):
        radius = 274 + offset * 22
        draw.arc((512 - radius, 512 - radius, 512 + radius, 512 + radius), 214, 326,
                 fill=(76, 119, 94), width=2)
        draw.arc((512 - radius, 512 - radius, 512 + radius, 512 + radius), 34, 146,
                 fill=(76, 119, 94), width=2)

    angle = np.linspace(0, 2 * np.pi, 601)
    points = [
        (round(a), round(b))
        for a, b in zip(512 + 252 * np.cos(angle), 512 + 126 * np.sin(2 * angle), strict=True)
    ]
    shadow = Image.new("RGBA", image.size)
    ImageDraw.Draw(shadow).line([(a, b + 9) for a, b in points], fill=(0, 17, 10, 170), width=64, joint="curve")
    image = Image.alpha_composite(image, shadow.filter(ImageFilter.GaussianBlur(10)))
    draw = ImageDraw.Draw(image)
    draw.line(points, fill=(216, 235, 188), width=55, joint="curve")
    draw.line(points[:151], fill=(192, 220, 171), width=53, joint="curve")
    draw.line(points[300:451], fill=(154, 201, 170), width=53, joint="curve")
    draw.ellipse((724, 282, 752, 310), fill=(224, 233, 178))
    images = []
    for pixels in [16, 32, 128, 256, 512]:
        for scale in [1, 2]:
            filename = f"icon-{pixels}@{scale}x.png"
            image.resize((pixels * scale, pixels * scale), Image.Resampling.LANCZOS).save(destination / filename)
            images.append({"filename": filename, "idiom": "mac", "scale": f"{scale}x", "size": f"{pixels}x{pixels}"})
    (destination / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


if __name__ == "__main__":
    write_audio()
    write_icon()
