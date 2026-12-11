# 実機の環境（2026-12-07 時点、実機から読み取った値）

この構成で、オーナーが「今のところノイズに気づかない」と確認した（2026-12-07）。
同じ環境を作るときは、この表と `scripts/setup.sh` を使う。

## ハードウェア
| 項目 | 値 |
|---|---|
| 本体 | Raspberry Pi Zero 2 W Rev 1.0 |
| Bluetooth チップ | BCM43430A1 系（dmesg 上の表示は「BCM43436 37.4MHz Class 1.5 RaspBerry Pi Zero2」）、UART 接続、300 万ボー |
| イヤホン | LDAC 対応のワイヤレスイヤホン（XX:XX:XX:XX:XX:XX） |
| 送り手（試験時） | Windows 11 の PC。プレーヤーは WASAPI 排他で「スピーカー (2- Source/Sink)」を選ぶ |

## ソフトウェアの版
| 項目 | 版 |
|---|---|
| OS | Debian GNU/Linux 13 (trixie)、Raspberry Pi OS Lite 64-bit |
| カーネル | 6.18.65+rpt-rpi-v8 |
| pipewire / pipewire-pulse / pipewire-alsa | 1.4.2-1+rpt5 |
| libspa-0.2-bluetooth | 1.4.2-1+rpt5 |
| wireplumber | 0.5.8-2 |
| bluez | 5.82-1.1+rpt2 |
| libldacbt-enc2 | 2.0.2.3+git20200429+ed310a0-5 |
| pulseaudio-utils | 17.0+dfsg1-2+rpt1 |
| mruby（mrbc） | 3.3.0-1+b1 |
| mruby/c | release3.4（Makefile が取得） |
| rtkit | 0.13-5.1+b1（入っているが、実時間優先度には使っていない） |
| firmware-brcm80211 | 1:20260519-1~bpo13+1+rpt3（Wi-Fi と Bluetooth の共存設定 btc_mode=1 を含む） |
| raspi-firmware | 1:1.20260915-1 |

## 起動設定
| 場所 | 内容 |
|---|---|
| /boot/firmware/config.txt の末尾 | `[all]` `dtoverlay=dwc2,dr_mode=peripheral` |
| /boot/firmware/cmdline.txt | `console=serial0,115200 console=tty1 root=PARTUUID=<SD カードごとの値> rootfstype=ext4 fsck.repair=yes rootwait ds=nocloud;i=<SD カードごとの値> cfg80211.ieee80211_regdom=JP`（PARTUUID と ds= は SD カードごとに違う） |
| /etc/modules-load.d/ldac-bridge.conf | `dwc2` |

## 常駐するもの
| 種類 | 名前 | 役割 | 状態 |
|---|---|---|---|
| system | ldac-gadget.service | USB ガジェットを「音声 UAC2 96kHz/32bit/2ch + ネットワーク NCM」で作る（/usr/local/sbin/ldac-gadget = scripts/gadget.sh） | enabled |
| system | cpu-performance.service | CPU を常に最高速度にする | enabled |
| user | pipewire / pipewire-pulse / wireplumber | 音声の受け渡しと Bluetooth 出力 | enabled |
| user | ldac-bridge.service | mruby/c の制御デーモン。USB 入力とイヤホン出力を pw-link で直結し、消えたらつなぎ直す | enabled |
| | linger | ログインなしでユーザーのサービスを動かす | yes |

## ネットワーク
| 項目 | 値 |
|---|---|
| USB（usb0） | NetworkManager の接続名 netplan-usb0、169.254.77.2/16 手動、IPv6 無効、自動接続。PC 側は 169.254.x.x が自動で付く |
| Wi-Fi | **停止**。2026-12-11 から config.txt の `dtoverlay=disable-wifi` と `nmcli radio wifi off` で止める（それまでの rfkill の停止は再起動で戻っていた）。開発と保守は USB 経由の SSH で行う |
| SSH | 鍵認証。sudo をパスワード無しで使うのは `ldac-gadget up` と `poweroff` の 2 つだけでよい（設定例は docs/design/02_detailed_design.md） |

## 音声の設定（リポジトリの conf/ と実機は同一）
- PipeWire：default.clock.rate = 96000、allowed-rates = [ 96000 ]
- WirePlumber：コーデックの優先順 ldac、aac、sbc_xq、sbc。LDAC の音質 hq（990kbps）、bluez5.default.rate = 96000
- USB 入力：priority.driver = 100、headroom 4096、period-size 1024（Bluetooth 出力側が処理のペースを決める）
- 実測（2026-12-07）：PC → Pi が 96kHz、Pi → イヤホンの送信量が 1,026kbps、PipeWire のエラー 0

## 実時間優先度について
音声処理に実時間優先度を与える設定（/etc/systemd/system/user@.service.d/ の LimitRTPRIO）は、**入れていない**。
2026-12-06 夜に入れたところ、Wi-Fi と Bluetooth のドライバが処理されなくなった。Pi がネットワークから消え、音にゴロゴロというノイズが出たため、2026-12-07 に外した。
