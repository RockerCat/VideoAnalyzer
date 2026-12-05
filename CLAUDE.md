# VideoAnalyzer - project guide

## Architecture
- `video-analyzer`: single Bash entry point. Resolves its own directory through symlinks, validates inputs and dependencies, then runs five stages: audio extraction, Whisper transcription, periodic screenshots (every 5 s), scene-change screenshots (threshold 0.12) with a CSV index, and ZIP packaging.
- `install.sh`: macOS Apple Silicon installer (Homebrew deps, verified model download, user-local symlink). Idempotent; never edits shell startup files.
- `tests/smoke-test.sh`: synthetic-data tests; prints PASS / FAIL / NOT EXECUTED.
- `models/` and `results/` are git-ignored local data.

## Development rules
- Keep the pipeline, output filenames and ZIP layout stable; ZIP must hold only `transcription.{txt,srt,json}`, `index.csv`, `frames/`, `changes/`.
- No network access during processing, no uploads, no GUI/server/API, no new dependencies without strong need.
- Keep `umask 077`. Keep documentation in English.
- Never commit models, media, transcripts, screenshots, ZIPs, logs or secrets. Never use `git add .` or `git add -A`; stage an explicit file list.
- Use synthetic fixtures only; never test with real recordings.

## Validation
```bash
bash -n video-analyzer install.sh tests/smoke-test.sh
./install.sh --check
tests/smoke-test.sh
```

## Release procedure
1. Update `VERSION` and `CHANGELOG.md`.
2. Run the validation commands; confirm no failures.
3. Confirm no license decision is pending (none is set) and review `git diff --cached --name-only`.
4. Commit, push `main`, then `git tag -a vX.Y.Z -m "vX.Y.Z"` and push the tag.
5. Verify remote SHA and tag; clone into a temp directory and run the smoke test.
