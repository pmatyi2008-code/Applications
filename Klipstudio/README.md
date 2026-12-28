# Klipstudio

Cut short vertical videos from local MP4 recordings. The clip manifest records allowed time windows, a description and a source credit. The editor checks each range against the input duration before processing the clip.

## Quick start

On macOS, install Python 3, FFmpeg with ffprobe and the Xcode command line tools. Copy a recording you have permission to edit into this folder as `demo.mp4`. Use at least 35 seconds of video for the example.

```sh
cp clips.example.json clips.json
python3 clip_editor.py list
```

Edit `clips.json` to choose your own filename, lowercase clip ID and sections. Use seconds or timestamps and keep the total length between 30 and 90 seconds. You can also put source videos in `input/`.

## Captions and exports

Install `whisper-cli` and supply a compatible local English model at `models/ggml-base.en.bin` or `models/ggml-small.en-q5_1.bin`. Use a recording with an audio track.

```sh
python3 clip_editor.py transcribe demo
python3 clip_editor.py storyboard demo
python3 clip_editor.py render demo
```

The main render writes to `output/`. For the experimental macOS subtitle editor, run `zsh STUDIO.command`. Review the timing, wording, framing and source credits before sharing an export. Optional motion templates and campaign-specific media need separate assets. The repository excludes recordings, models, private clip lists and finished videos.
