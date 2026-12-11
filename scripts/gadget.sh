#!/bin/bash
# USB ガジェットを「音声 (UAC2) + ネットワーク (NCM)」の 2 役で作る (configfs)
#
#   sudo ./scripts/gadget.sh up     … 作って PC につなぐ
#   sudo ./scripts/gadget.sh down   … 外す
#
# 目的: 開発・保守の通信を Wi-Fi ではなく USB で行い、Wi-Fi を止められるようにする。
#       Pi Zero 2 W は Wi-Fi と Bluetooth が 1 本のアンテナを共用しているため。
# 音声側の形式は 96kHz / 32bit / 2ch (送り手→Pi も Pi→送り手も)。
# ネットワーク側の Pi のアドレスは NetworkManager の netplan-usb0 (169.254.77.2/16)。
set -eu
G=/sys/kernel/config/usb_gadget/ldac
RATE=96000
BYTES=4

up() {
  modprobe libcomposite
  [ -d "$G" ] && { echo "already up"; return 0; }
  mkdir -p "$G"
  cd "$G"
  echo 0x1d6b > idVendor          # Linux Foundation
  echo 0x0104 > idProduct         # Multifunction Composite Gadget
  echo 0x0100 > bcdDevice
  echo 0x0200 > bcdUSB
  echo 0xEF > bDeviceClass        # 複合機器 (IAD) として見せる
  echo 0x02 > bDeviceSubClass
  echo 0x01 > bDeviceProtocol
  mkdir -p strings/0x409
  echo "ldac-bridge"   > strings/0x409/manufacturer
  echo "ldac-bridge"   > strings/0x409/product
  echo "0001"          > strings/0x409/serialnumber

  mkdir -p functions/uac2.usb0
  echo $RATE  > functions/uac2.usb0/c_srate
  echo $BYTES > functions/uac2.usb0/c_ssize
  echo 3      > functions/uac2.usb0/c_chmask
  echo $RATE  > functions/uac2.usb0/p_srate
  echo $BYTES > functions/uac2.usb0/p_ssize
  echo 3      > functions/uac2.usb0/p_chmask

  mkdir -p functions/ncm.usb0

  mkdir -p configs/c.1/strings/0x409
  echo "audio+network" > configs/c.1/strings/0x409/configuration
  echo 250 > configs/c.1/MaxPower
  ln -s functions/uac2.usb0 configs/c.1/
  ln -s functions/ncm.usb0  configs/c.1/

  ls /sys/class/udc | head -n1 > UDC
  echo "up: $(cat UDC)"
}

down() {
  [ -d "$G" ] || { echo "already down"; return 0; }
  cd "$G"
  echo "" > UDC 2>/dev/null || true
  rm -f configs/c.1/uac2.usb0 configs/c.1/ncm.usb0
  rmdir configs/c.1/strings/0x409 configs/c.1 2>/dev/null || true
  rmdir functions/uac2.usb0 functions/ncm.usb0 2>/dev/null || true
  rmdir strings/0x409 2>/dev/null || true
  cd /; rmdir "$G"
  echo "down"
}

case "${1:-}" in
  up) up ;;
  down) down ;;
  *) echo "usage: $0 up|down"; exit 1 ;;
esac
