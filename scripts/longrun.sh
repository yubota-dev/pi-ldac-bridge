#!/bin/bash
# 長時間の途切れ測定 (Pi の上で、送り手から音楽を流したまま実行する)
#
#   ./scripts/longrun.sh [秒数=1800] [結果のディレクトリ=~/longrun-日時]
#
# 送り手から届いた音 (USB in) と、イヤホンへ送る直前 (BT out) を、同時に 1 本ずつ録り続け、
# tools/gapmon (C) で 0.5ms 以上の無音を、左右それぞれ時刻つきで記録する。
# 「USB in に無いのに BT out にある無音」だけを、中継器が作った途切れ (NEW) とする。
# 曲間の無音は両方にあるので数えない。
# 同時に 10 秒ごとの電波への送信量 (hci0 の TX) を記録する。
# 合格: NEW が 0。
#
# 負荷: parec 2 本 + gapmon 2 本。開始前と最中の CPU 使用率も記録する。
# 注意: Pi の中で測れるのは「送る前の音」だけ。電波で欠けた分は、送信量の落ち込みで見る。
set -u
SEC="${1:-1800}"
DIR="${2:-$HOME/longrun-$(date +%Y%m%d-%H%M%S)}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
GAPMON="$HERE/build/gapmon"
mkdir -p "$DIR"
[ -x "$GAPMON" ] || cc -O2 -Wall -o "$GAPMON" "$HERE/tools/gapmon.c" || exit 1

SINK=$(pactl list short sinks | cut -f2 | grep -m1 bluez_output)
SRC=$(pactl list short sources | cut -f2 | grep -v '\.monitor$' | grep -m1 '^alsa_input\.')
[ -z "$SINK" ] && { echo "bluez_output が無い (イヤホン未接続)"; exit 1; }
[ -z "$SRC" ]  && { echo "alsa_input が無い (USB ガジェット未接続)"; exit 1; }

{
  echo "start $(date '+%F %T')  ${SEC}s"
  echo "src=$SRC"; echo "sink=$SINK"
  echo "capture_rate $(amixer -c UAC2Gadget cget iface=PCM,name='Capture Rate' | grep -o ': values=[0-9]*' | cut -d= -f2)"
  echo "--- pw-top (開始時)"; timeout 5 pw-top -b -n 2 2>/dev/null | grep -E "bluez_output|alsa_input" | tail -n 2
} > "$DIR/summary.txt"

tx() { hciconfig hci0 | grep -o "TX bytes:[0-9]*" | cut -d: -f2; }
( p=$(tx); for i in $(seq 10 10 "$SEC"); do sleep 10; n=$(tx); echo "$(date +%T) $i $(( (n-p)*8/10000 ))"; p=$n; done ) > "$DIR/tx.txt" &

timeout "$SEC" parec --raw --format=s32le --rate=96000 --channels=2 -d "$SRC"          | "$GAPMON" "USB in" "$DIR/in.txt" &
timeout "$SEC" parec --raw --format=s32le --rate=96000 --channels=2 -d "$SINK.monitor" | "$GAPMON" "BT out" "$DIR/out.txt" &
sleep 20
echo "--- CPU (開始 20 秒後、上位 6)" >> "$DIR/summary.txt"
top -bn1 | sed -n '7,13p' >> "$DIR/summary.txt"
wait

{
  echo "--- pw-top (終了時)"; timeout 5 pw-top -b -n 2 2>/dev/null | grep -E "bluez_output|alsa_input" | tail -n 2
  echo "end $(date '+%F %T')"
  awk '/^gap/{n++} END{print "USB in silences " n+0}' "$DIR/in.txt"
  awk '/^gap/{n++} END{print "BT out silences " n+0}' "$DIR/out.txt"
  # 2 本の録音は開始がずれるので、時刻 0.5 秒以内・長さがほぼ同じ無音は「元からある無音」とみなす
  awk 'NR==FNR { if ($1=="gap") { t[++k]=$2; l[k]=$3; c[k]=$4 } next }
       $1=="gap" { hit=0
         for (i=1;i<=k;i++) { d=$2-t[i]; if (d<0) d=-d; e=$3-l[i]; if (e<0) e=-e
           if (d<0.5 && e<=1024+$3*0.01 && c[i]==$4) { hit=1; break } }
         if (!hit) { new++; s=s sprintf(" %.3fs/%d/%s", $2, $3, $4) } }
       END { print "NEW (中継器が作った途切れ) " new+0 (new ? ":" s : "") }' "$DIR/in.txt" "$DIR/out.txt"
  sort -n -k3 "$DIR/tx.txt" | awk '{a[NR]=$3} END{print "TX kbps min " a[1] " median " a[int((NR+1)/2)] " max " a[NR] " (" NR " 回)"}'
} >> "$DIR/summary.txt"
cat "$DIR/summary.txt"
echo "詳細: $DIR"
