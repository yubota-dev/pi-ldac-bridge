#!/bin/bash
# 音声経路の測定 (Pi の上で、PC から音楽を流したまま実行する)
#
#   ./scripts/measure.sh [回数]
#
# 測るもの
#   USB in : PC から届いた音 (alsa_input) を 3 秒録り、無音サンプルの割合と途切れ回数を出す
#   BT out : イヤホンへ送る直前 (bluez_output の monitor) を 3 秒録り、同じく数える
#   TX     : Bluetooth チップが実際に電波へ出した量 (hciconfig の TX bytes の増分)
#   ERR    : PipeWire の取りこぼし回数 (pw-top)
# 短い録音の目安。合格判定は scripts/longrun.sh (10 分連続、NEW が 0) で行う。
# 合格基準 (詳細設計 8 章): BT out の gaps が 0、TX が LDAC hq なら 900kbps 前後、ERR 0
set -u
N="${1:-3}"
RATE=96000

an() {
python3 - "$1" "$2" <<'PY'
import wave, array, sys
w = wave.open(sys.argv[1]); n = w.getnframes(); d = w.readframes(n)
a = array.array("i"); a.frombytes(d[:len(d)//4*4]); L = a[0::2]
L = L[9600:]   # 録音開始直後は pw-record が無音で埋める（測定側の作り物）ので、最初の 0.1 秒は数えない
if not L:
    print(sys.argv[2], "NO DATA"); raise SystemExit
z = sum(1 for x in L if x == 0) / len(L)
runs = []; c = 0
for x in L:
    if x == 0: c += 1
    else:
        if c >= 48: runs.append(c)      # 0.5ms 以上続く無音を途切れと数える
        c = 0
print("%-8s frames %6d  peak %.3f  zeros %5.1f%%  gaps %d  maxgap %d" %
      (sys.argv[2], n, max(abs(x) for x in L) / 2**31, 100*z, len(runs), max(runs) if runs else 0))
PY
}

SINK=$(pactl list short sinks | cut -f2 | grep -m1 bluez_output)
SRC=$(pactl list short sources | cut -f2 | grep -v '\.monitor$' | grep -m1 '^alsa_input\.')
[ -z "$SINK" ] && { echo "bluez_output が無い (イヤホン未接続)"; exit 1; }
[ -z "$SRC" ]  && { echo "alsa_input が無い (USB ガジェット未接続)"; exit 1; }
echo "src=$SRC"; echo "sink=$SINK"
pactl list sinks | grep -A60 "Name: $SINK" | grep -E "api.bluez5.codec|ldac.quality|Sample Spec" | sed 's/^\s*/  /'

tx() { hciconfig hci0 | grep -o "TX bytes:[0-9]*" | cut -d: -f2; }
a=$(tx); sleep 5; b=$(tx)
echo "TX       $(( (b-a)*8/5000 )) kbps"

for k in $(seq 1 "$N"); do
  timeout 3 pw-record --target "$SRC" --rate $RATE --channels 2 --format s32 /tmp/m_in.wav 2>/dev/null
  an /tmp/m_in.wav "USB in"
  timeout 3 pw-record --target "$SINK.monitor" --rate $RATE --channels 2 --format s32 /tmp/m_bt.wav 2>/dev/null
  an /tmp/m_bt.wav "BT out"
done
timeout 6 pw-top -b -n 3 2>/dev/null | grep -E "alsa_input|bluez_output" | tail -n 4
