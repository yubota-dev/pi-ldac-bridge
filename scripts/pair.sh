#!/bin/bash
# Bluetooth イヤホンのペアリング (Pi の上で実行)
#
#   ./scripts/pair.sh                 ... 近くの機器を探して一覧を出す
#   ./scripts/pair.sh XX:XX:XX:XX:XX:XX ... その機器とペアリングして、自動接続を許可する
#
# 先にイヤホンをペアリングモードにしておくこと。
# エージェント (NoInputNoOutput) を立てて pair しないと、鍵が保存されず (Bonded: no)
# 次回から自動で再接続できない。
set -u

if [ $# -eq 0 ]; then
  echo "20 秒探します..."
  bluetoothctl --timeout 20 scan on >/dev/null 2>&1
  bluetoothctl devices | grep -v -E ' ([0-9A-F]{2}-){5}[0-9A-F]{2}$'
  echo
  echo "見つけたアドレスを付けて、もう一度実行:  $0 <アドレス>"
  exit 0
fi

M="$1"
bluetoothctl remove "$M" >/dev/null 2>&1
{
  echo "agent NoInputNoOutput"; echo "default-agent"
  echo "scan on"; sleep 12; echo "scan off"
  echo "pair $M"; sleep 12
  echo "trust $M"; sleep 2
  echo "connect $M"; sleep 8
  echo "quit"
} | bluetoothctl >/dev/null 2>&1
bluetoothctl trust "$M" >/dev/null 2>&1

bluetoothctl info "$M" | grep -E "Name|Paired|Bonded|Trusted|Connected"
if bluetoothctl info "$M" | grep -q "Bonded: yes"; then
  echo
  echo "OK。rb/local.rb の BT_MAC を \"$M\" にして  make install"
else
  echo
  echo "失敗。イヤホンがペアリングモードか確かめて、もう一度実行してください。"
  exit 1
fi
