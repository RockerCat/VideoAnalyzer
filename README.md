# VideoAnalyzer

VideoAnalyzer (`video-analyzer`) is a local, privacy-first command-line toolkit that turns a video file into a transcript and a set of screenshots, packaged as a single ZIP. Transcription runs on your own machine with [whisper.cpp](https://github.com/ggml-org/whisper.cpp) and FFmpeg. No external inference API is used and nothing is uploaded.

## Primary use cases

- Transcribing recorded meetings, walkthroughs and screen recordings.
- Creating a text-plus-screenshots package that can be reviewed by a person or handed to an AI-assisted analysis workflow of your choosing.

## Features

- Local transcription with the multilingual Whisper Large V3 model (TXT, SRT and JSON).
- Periodic screenshots, one every 5 seconds.
- Screenshots on visual changes (FFmpeg scene threshold 0.12).
- Chronological CSV index of all screenshots.
- One `analysis.zip` with integrity validation.
- Restrictive file permissions (`umask 077`) and a unique results directory per run.

## Privacy-first architecture

- Video processing needs no network access.
- No generated file is ever uploaded automatically.
- Network access happens only at install time: Homebrew dependencies and the one-time model download.
- Sharing an `analysis.zip` with any external AI service is a separate action that you control.

## Supported platform

macOS on Apple Silicon. This is the only configuration validated for v1.0.0. Linux, Windows and Intel Macs are not validated. Metal acceleration has not been separately verified.

## Requirements

- [Homebrew](https://brew.sh)
- FFmpeg (includes `ffprobe`), `whisper-cpp` (provides `whisper-cli`), Python 3, `zip`, `unzip` (the last two ship with macOS)
- About 3 GB of free disk space for the model

`install.sh` installs missing Homebrew packages for you.

## Installation from GitHub

```bash
git clone https://github.com/RockerCat/VideoAnalyzer.git
cd VideoAnalyzer
./install.sh
```

The installer checks the platform, installs only missing dependencies, verifies capabilities, downloads the model if needed, and links `video-analyzer` into `~/.local/bin`. It does not edit shell startup files. If `~/.local/bin` is not on your `PATH`, it prints the line to add.

Options: `--check` (report only), `--model-file PATH` (reuse an existing model after SHA-256 verification; it is linked, never modified), `--skip-model`, `--bin-dir DIR`.

### Model download and storage

The model `ggml-large-v3.bin` (about 2.9 GB) is downloaded over HTTPS from the upstream [`ggerganov/whisper.cpp`](https://huggingface.co/ggerganov/whisper.cpp) Hugging Face repository into a temporary file. It is verified by size and SHA-256 (the value published in that repository's file metadata and pinned in `install.sh`) before being moved to `models/`. Failed downloads are discarded. The checksum comes from the same upstream host as the file, so it detects corruption and mismatched files but is not an independent signature.

## Usage

```bash
video-analyzer "/path/to/video.mp4" es
video-analyzer "/path/to/video.mp4" en
video-analyzer "/path/to/video.mp4" auto   # default
video-analyzer --help
video-analyzer --version
```

Supported languages: `es`, `en`, `auto` (automatic detection). Paths with spaces are supported. Optional environment overrides: `VIDEO_ANALYZER_MODEL`, `VIDEO_ANALYZER_RESULTS_DIR`, `VIDEO_ANALYZER_NO_OPEN=1`.

## Processing stages

1. Extract mono 16 kHz PCM audio with FFmpeg.
2. Transcribe locally with `whisper-cli`.
3. Extract a screenshot every 5 seconds.
4. Detect visual changes and build the chronological CSV index.
5. Package results into `analysis.zip` and validate it.

## Output structure

Each run creates `results/<timestamp>-<random>/` containing `transcription.{txt,srt,json}`, `index.csv`, `frames/`, `changes/`, `analysis.zip`, plus `audio.wav` and `changes.log` (kept in the directory, not in the ZIP). On macOS the folder is opened in Finder (optional, never fatal).

### ZIP contents

```
transcription.txt
transcription.srt
transcription.json
index.csv
frames/
changes/
```

### Timestamp semantics

`index.csv` has the columns `seconds,file,type`. Rows of type `periodic_approx` are labelled with `frame number x 5` seconds; these timestamps are **approximate** and are not exact presentation times. Rows of type `scene_change` use the presentation timestamp reported by FFmpeg for the detected change.

## Troubleshooting

- *Missing command*: run `./install.sh`.
- *Model not found*: run `./install.sh`, or set `VIDEO_ANALYZER_MODEL`.
- *No audio stream*: the input must contain an audio track.
- *`video-analyzer: command not found`*: add `~/.local/bin` to your `PATH`, or run `./video-analyzer` directly.

## Confidentiality recommendations

Videos often contain confidential information, including what is said and what appears on screen. Review the transcript and screenshots before sharing a package. Keep `results/` out of version control (it is git-ignored) and delete results you no longer need.

## Known limitations

- Validated only on macOS with Apple Silicon.
- Transcription quality depends on audio quality and may contain errors.
- The 5-second screenshot timestamps are approximate; short clips may yield fewer periodic screenshots than expected.
- Large videos need substantial time, CPU/GPU and disk space.
- Requires the `ffmpeg`, `whisper-cpp` and Python 3 versions available through Homebrew; other versions are untested.

## Upstream attribution

- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) and the Whisper model by OpenAI (GGML conversions hosted at `ggerganov/whisper.cpp`).
- [FFmpeg](https://ffmpeg.org).
- [Homebrew](https://brew.sh).

Third-party dependencies and models are not covered by this project's license. Each upstream project and model retains its own license, which you must review and comply with.

## Uninstallation

```bash
rm -f ~/.local/bin/video-analyzer     # remove the command link
rm -rf /path/to/VideoAnalyzer          # remove the project, model and results
brew uninstall whisper-cpp             # optional: only if nothing else uses it
```

Do not uninstall FFmpeg or Python if other software depends on them.

## License

VideoAnalyzer is released under the [MIT License](LICENSE). Copyright (c) 2026 Alex Sosa.
