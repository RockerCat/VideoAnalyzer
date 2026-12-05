#!/bin/bash
# Smoke tests for video-analyzer using only synthetic data generated locally.
# Usage: tests/smoke-test.sh            (full run, needs the Whisper model)
# Results are reported as PASS / FAIL / NOT EXECUTED.
set -uo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/video-analyzer"
MODEL="${VIDEO_ANALYZER_MODEL:-$ROOT/models/ggml-large-v3.bin}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export VIDEO_ANALYZER_NO_OPEN=1
export VIDEO_ANALYZER_RESULTS_DIR="$WORK/results"

PASS=0; FAIL=0; SKIP=0
ok()   { echo "PASS          $1"; PASS=$((PASS+1)); }
bad()  { echo "FAIL          $1"; FAIL=$((FAIL+1)); }
skip() { echo "NOT EXECUTED  $1 ($2)"; SKIP=$((SKIP+1)); }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
fails() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name"; else ok "$name"; fi; }

check "bash syntax: video-analyzer" bash -n "$BIN"
check "bash syntax: install.sh" bash -n "$ROOT/install.sh"
check "bash syntax: smoke-test.sh" bash -n "${BASH_SOURCE[0]}"
check "executable bit: video-analyzer" test -x "$BIN"
check "executable bit: install.sh" test -x "$ROOT/install.sh"
check "--help" "$BIN" --help
if "$BIN" --version | grep -q "$(tr -d '[:space:]' < "$ROOT/VERSION")"; then ok "--version matches VERSION"; else bad "--version matches VERSION"; fi
fails "missing input rejected" "$BIN" "$WORK/nope.mp4"
fails "no arguments rejected" "$BIN"

# Synthetic fixture: 3 solid-colour segments (scene changes at 4s and 8s) + speech.
FIX="$WORK/dir with spaces"; mkdir -p "$FIX"
VID="$FIX/synthetic video.mp4"
if command -v say >/dev/null 2>&1 && say -o "$WORK/speech.aiff" "Hello. This is a test of the video analyzer." 2>/dev/null; then
  AUD=(-i "$WORK/speech.aiff")
else
  AUD=(-f lavfi -i "sine=frequency=440:duration=12")
fi
if ffmpeg -nostdin -hide_banner -loglevel error \
  -f lavfi -i "color=c=red:s=320x240:r=10:d=4" -f lavfi -i "color=c=blue:s=320x240:r=10:d=4" -f lavfi -i "color=c=green:s=320x240:r=10:d=4" \
  "${AUD[@]}" -filter_complex "[0:v][1:v][2:v]concat=n=3:v=1:a=0[v];[3:a]aresample=16000,apad=whole_dur=12[a]" \
  -map "[v]" -map "[a]" -t 12 -pix_fmt yuv420p -c:v libx264 -c:a aac "$VID"; then
  ok "synthetic fixture generated"
else
  bad "synthetic fixture generated"; echo "Cannot continue."; exit 1
fi

fails "invalid language rejected" "$BIN" "$VID" fr
fails "missing model reported" env VIDEO_ANALYZER_MODEL="$WORK/missing.bin" "$BIN" "$VID" en
MSG="$(env VIDEO_ANALYZER_MODEL="$WORK/missing.bin" "$BIN" "$VID" en 2>&1 || true)"
if grep -qi 'install.sh' <<<"$MSG"; then ok "missing model error is actionable"; else bad "missing model error is actionable"; fi

if [[ ! -s "$MODEL" ]]; then
  for t in "full pipeline" "output files" "screenshots and scene changes" "index.csv" "ZIP integrity and contents" "permissions" "symlink invocation"; do skip "$t" "model not installed"; done
else
  # Run from another directory, through a symlink, with a path containing spaces.
  mkdir -p "$WORK/bin" "$WORK/elsewhere"
  ln -s "$BIN" "$WORK/bin/video-analyzer"
  LOG="$WORK/run.log"
  if (cd "$WORK/elsewhere" && "$WORK/bin/video-analyzer" "$VID" en) >"$LOG" 2>&1; then ok "full pipeline via symlink, other cwd, spaced path"; else bad "full pipeline via symlink, other cwd, spaced path"; tail -5 "$LOG"; fi
  OUT="$(ls -d "$WORK"/results/*/ 2>/dev/null | head -1)"; OUT="${OUT%/}"
  if [[ -z "$OUT" ]]; then bad "result directory created"; else
    ok "result directory created"
    for f in transcription.txt transcription.srt transcription.json index.csv analysis.zip; do check "output present: $f" test -s "$OUT/$f"; done
    check "transcription.json is valid JSON" python3 -I -c "import json,sys;json.load(open(sys.argv[1]))" "$OUT/transcription.json"
    check "periodic screenshots (>=2 for 12s clip)" test "$(ls "$OUT/frames" | wc -l | tr -d ' ')" -ge 2
    check "scene change screenshots (>=2)" test "$(ls "$OUT/changes" | wc -l | tr -d ' ')" -ge 2
    check "index.csv header" test "$(head -1 "$OUT/index.csv" | tr -d '\r')" = "seconds,file,type"
    check "index.csv chronological" python3 -I -c "
import csv,sys
r=list(csv.DictReader(open(sys.argv[1])))
t=[float(x['seconds']) for x in r]
assert t==sorted(t) and {x['type'] for x in r}=={'periodic_approx','scene_change'}" "$OUT/index.csv"
    check "ZIP integrity" unzip -tq "$OUT/analysis.zip"
    LIST="$(unzip -Z1 "$OUT/analysis.zip")"
    for f in transcription.txt transcription.srt transcription.json index.csv frames/ changes/; do
      if grep -qx "$f" <<<"$LIST"; then ok "zip contains $f"; else bad "zip contains $f"; fi
    done
    if grep -qE '\.wav$|\.log$' <<<"$LIST"; then bad "zip excludes audio and logs"; else ok "zip excludes audio and logs"; fi
    check "result dir mode 700" test "$(stat -f %Lp "$OUT")" = "700"
    check "zip mode 600" test "$(stat -f %Lp "$OUT/analysis.zip")" = "600"
    if grep -qiE 'test|video|analy' "$OUT/transcription.txt"; then ok "transcript contains expected speech keywords"; else
      if grep -q 'sine' <<<"${AUD[*]}"; then skip "transcript keywords" "tone fixture, no speech"; else bad "transcript contains expected speech keywords"; fi; fi
  fi
fi

# Git exclusion of generated artifacts (only when inside a git work tree).
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  for p in models/ggml-large-v3.bin results/x/analysis.zip results/x/transcription.txt a.mp4 b.wav frames/frame_0000.jpg; do
    if git -C "$ROOT" check-ignore -q "$p"; then ok "git ignores $p"; else bad "git ignores $p"; fi
  done
  for p in video-analyzer install.sh tests/smoke-test.sh README.md; do
    if git -C "$ROOT" check-ignore -q "$p"; then bad "git tracks $p"; else ok "git tracks $p"; fi
  done
else
  skip "git ignore checks" "not a git repository"
fi

echo "---"; echo "PASS=$PASS FAIL=$FAIL NOT_EXECUTED=$SKIP"
[[ $FAIL -eq 0 ]]
