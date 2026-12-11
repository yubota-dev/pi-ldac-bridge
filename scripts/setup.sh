#!/bin/bash
# ldac-bridge セットアップ (Raspberry Pi Zero 2 W / Raspberry Pi OS Lite 64-bit, Trixie)
#
# Pi の上で、リポジトリのルートから一般ユーザーで実行する:
#     ./scripts/setup.sh
# 何度実行してもよい。最後に再起動が必要。
set -euo pipefail

cd "$(dirname "$0")/.."
ME="$(id -un)"

if [ "$(id -u)" -eq 0 ]; then
  echo "root ではなく、普段のユーザーで実行してください。" >&2
  exit 1
fi

[ -f rb/local.rb ] || cp rb/local.rb.example rb/local.rb
if grep -q 'XX:XX:XX:XX:XX:XX' rb/local.rb; then
  echo "注意: rb/local.rb の BT_MAC が見本のままです。ペアリング後に書き換えて make install してください。"
fi

echo "== 1/6 パッケージ"
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  pipewire pipewire-pulse wireplumber libspa-0.2-bluetooth pulseaudio-utils \
  bluez build-essential git mruby rtkit pipewire-alsa
# rtkit と pipewire-alsa は 2026-12-07 の実機に入っている (実機と同じ環境にするため入れる)。
# ただし音声処理に実時間優先度を与える設定はしない。ドライバより優先させると悪化した。

echo "== 2/6 USB ガジェット (dwc2 を peripheral モードで)"
CONFIG=/boot/firmware/config.txt
if ! grep -q '^dtoverlay=dwc2' "$CONFIG"; then
  sudo cp "$CONFIG" "$CONFIG.bak-ldac-bridge"
  printf '\n[all]\ndtoverlay=dwc2,dr_mode=peripheral\n' | sudo tee -a "$CONFIG" >/dev/null
  echo "   $CONFIG に追記 (バックアップ: $CONFIG.bak-ldac-bridge)"
else
  echo "   $CONFIG は設定済み"
fi
echo dwc2 | sudo tee /etc/modules-load.d/ldac-bridge.conf >/dev/null

echo "== 3/6 PipeWire / WirePlumber の設定"
install -D -m 644 conf/pipewire/10-ldac-bridge.conf \
  "$HOME/.config/pipewire/pipewire.conf.d/10-ldac-bridge.conf"
install -D -m 644 conf/wireplumber/51-ldac-bridge.conf \
  "$HOME/.config/wireplumber/wireplumber.conf.d/51-ldac-bridge.conf"
install -D -m 644 conf/wireplumber/52-usb-gadget.conf \
  "$HOME/.config/wireplumber/wireplumber.conf.d/52-usb-gadget.conf"

echo "== 4/6 権限と CPU (Bluetooth / LED / ログイン無しでの常駐 / CPU を常に全速)"
sudo usermod -aG bluetooth,audio "$ME"
sudo install -m 644 conf/tmpfiles/ldac-bridge-led.conf /etc/tmpfiles.d/ldac-bridge-led.conf
sudo loginctl enable-linger "$ME"
sudo install -m 644 conf/systemd/cpu-performance.service /etc/systemd/system/cpu-performance.service
sudo systemctl daemon-reload
sudo systemctl enable cpu-performance.service
# USB ガジェット (音声 + ネットワーク)。開発・保守は USB 経由 (Pi 側 169.254.77.2) で行う
sudo install -m 755 scripts/gadget.sh /usr/local/sbin/ldac-gadget
sudo install -m 644 conf/systemd/ldac-gadget.service /etc/systemd/system/ldac-gadget.service
sudo systemctl enable ldac-gadget.service
# USB 側のネットワーク。実機では cloud-init の network-config から作られた netplan-usb0 と同じ内容
if ! nmcli -t -f NAME con show | grep -qx netplan-usb0; then
  sudo nmcli con add type ethernet ifname usb0 con-name netplan-usb0 autoconnect yes     ipv4.method manual ipv4.addresses 169.254.77.2/16 ipv6.method ignore >/dev/null
fi

echo "== 5/6 ビルド"
make
install -D -m 755 build/ldac-bridge "$HOME/.local/bin/ldac-bridge"

echo "== 6/6 サービス登録"
install -D -m 644 conf/systemd/ldac-bridge.service \
  "$HOME/.config/systemd/user/ldac-bridge.service"
systemctl --user daemon-reload
systemctl --user enable pipewire.service pipewire-pulse.service wireplumber.service ldac-bridge.service

cat <<'EOS'

完了。次の手順:
  1. sudo reboot
  2. イヤホンをペアリングする (初回のみ。README の「ペアリング」参照)
  3. cp rb/local.rb.example rb/local.rb として BT_MAC を書き、 make install
  4. ログを見る:  sudo journalctl _SYSTEMD_USER_UNIT=ldac-bridge.service -f
  5. PC から USB 経由で SSH できることを確かめる:  ssh <ユーザー>@169.254.77.2
  6. 確かめられたら Wi-Fi を止める (実機と同じ状態)。再起動しても戻らないよう 2 つとも行う:
       sudo nmcli radio wifi off
       echo dtoverlay=disable-wifi | sudo tee -a /boot/firmware/config.txt   (次の起動から有効)
     rfkill block だけでは再起動で戻ることがある (2026-12-11 に実機で戻っていた)。
     Wi-Fi と Bluetooth は 1 本のアンテナを共用している。止める前に必ず 5 を確かめること
EOS
