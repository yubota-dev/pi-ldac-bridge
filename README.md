# pi-ldac-bridge

Raspberry Pi Zero 2 W を「送り手（PC / iPhone）からは USB スピーカーに見え、音は Bluetooth の LDAC（96kHz）でイヤホンへ飛ばす箱」にする。
接続の制御は mruby/c で書いてある。最終目的は、iPhone を USB でつなぎ、LDAC の最高音質で聴くこと。

```
[送り手] ──USB (UAC2 96kHz/32bit)──> [Pi Zero 2 W : PipeWire] ──Bluetooth A2DP (LDAC 96kHz / 990kbps)──> [イヤホン]
           └─USB (NCM ネットワーク、保守用 169.254.77.2)        ▲
                                             ldac-bridge (mruby/c) が接続を仕切る
```

2024 年の記事 「LDACコーデック対応ワイヤレスイヤホンをRaspberry Piに接続してみた」 の作り直し版。

| | 2024 年版 | この版 |
|---|---|---|
| OS | Raspberry Pi OS (Bookworm) | Raspberry Pi OS Lite 64-bit (Trixie) |
| 音声サーバー | PulseAudio (PipeWire を削除) | PipeWire 1.4 + WirePlumber 0.5 |
| LDAC | ldacBT をソースからビルド | apt だけ (`libspa-0.2-bluetooth` が LDAC を含む) |
| 制御 | bash スクリプト 3 本 + `.bashrc` | mruby/c のデーモン 1 本 + systemd |
| USB | g_audio | configfs の複合ガジェット（音声 + ネットワーク） |
| 保守の通信 | Wi-Fi | USB（Wi-Fi は止める） |
| 起動 | 自動ログインに便乗 | ログイン不要 (linger) |

## 検証状況（2026-12-07）

- 実機で動作している。PC（Windows 11）から 96kHz で受け、イヤホン（LDAC 対応のワイヤレスイヤホン）へ LDAC で送信量 1,026kbps。
- 短時間の試聴でノイズに気づかない状態になった。ただし、ノイズが消えた理由はまだ確定しておらず、長時間の確認もしていない（docs/design/02_detailed_design.md 9 章）。
- iPhone はまだ試していない。
- 実機の版と設定の一覧は [docs/environment.md](docs/environment.md)。

## 必要なもの

- Raspberry Pi Zero 2 W、microSD (8GB 以上)
- データ通信できる micro USB ケーブル (Pi の **USB** と書かれた内側のポートに挿す。PWR ポートではガジェットにならない)
- LDAC 対応イヤホン
- Raspberry Pi OS Lite (64-bit) を Raspberry Pi Imager で書き込み、最初の接続用に Wi-Fi（2.4GHz の SSID）と SSH を設定しておく

## セットアップ

Pi に SSH で入って:

```bash
sudo apt update && sudo apt install -y git
git clone <このリポジトリ> pi-ldac-bridge
cd pi-ldac-bridge
./scripts/setup.sh
sudo reboot
```

`setup.sh` がやること: パッケージ導入 / `config.txt` に `dtoverlay=dwc2,dr_mode=peripheral` を追記 / PipeWire・WirePlumber の設定配置 / CPU を常に全速にするサービス / USB 複合ガジェットのサービス / USB 側のネットワーク（169.254.77.2/16）/ mruby/c の取得とビルド / systemd ユーザーサービスの登録。

### ペアリング (初回のみ)

イヤホンをペアリングモードにして:

```bash
./scripts/pair.sh                 # 周りの機器を探して一覧を出す
./scripts/pair.sh XX:XX:XX:XX:XX:XX   # ペアリングして自動接続を許可する (Bonded: yes になること)
```

`cp rb/local.rb.example rb/local.rb` として、アドレスを `rb/local.rb` の `BT_MAC` に書いて反映する。`rb/local.rb` は git に入れない。

```bash
make install        # 再コンパイルしてサービスを再起動
```

### 保守を USB に移し、Wi-Fi を止める

```bash
# PC から USB 経由で入れることを先に確かめる
ssh <ユーザー>@169.254.77.2
# 入れたら Pi の上で (再起動しても戻らないよう 2 つとも行う)
sudo nmcli radio wifi off
echo dtoverlay=disable-wifi | sudo tee -a /boot/firmware/config.txt
```

`sudo rfkill block wifi` だけでは、再起動で Wi-Fi が戻ることがある(2026-12-11 に実機で戻っていて、音が急に速くなる症状が出た)。

Pi Zero 2 W は Wi-Fi と Bluetooth が 1 本のアンテナを共用している。以後の保守は USB 経由で行う。

### PC 側

プレーヤーの出力先に「スピーカー (2- Source/Sink)」（番号は PC によって違う）を選ぶ。WASAPI 排他で 96kHz / 32bit。
USB ガジェットの形を変えると、Windows からは別の機器に見え、出力先の選び直しが要る。

## 設定 (`rb/local.rb` と `rb/config.rb`)

| 定数 | 値 | 意味 |
|---|---|---|
| `BT_MAC`（rb/local.rb） | `"XX:XX:XX:XX:XX:XX"` | イヤホンのアドレス。実機の値は git に入れない |
| `WANT_CODEC` | `"ldac"` | 違うコーデックで繋がったら切り替えを試みる |
| `ON_DISCONNECT` | `:reconnect` | `:poweroff` にすると切断時にシャットダウン |
| `RETRY_SEC` / `WATCH_SEC` | 5 / 3 | 接続の再試行間隔 / 再生中の見張りの間隔 |

LDAC のビットレートは `conf/wireplumber/51-ldac-bridge.conf` の `bluez5.a2dp.ldac.quality`（`hq` = 990kbps）。

## 動作確認

```bash
# 1. デーモンのログ。"streaming: alsa_input... -> bluez_output..." が出れば繋がっている
sudo journalctl _SYSTEMD_USER_UNIT=ldac-bridge.service -f

# 2. コーデックと形式。api.bluez5.codec = "ldac" / 96000Hz になっているか
pactl list sinks | grep -E 'Name:|Sample Spec|api.bluez5.codec'

# 3. 送り手が 96kHz で送っているか (0 なら送り手が再生していない)
amixer -c UAC2Gadget cget iface=PCM,name='Capture Rate'

# 4. USB 入力と Bluetooth 出力が直結されているか (2 本)
pw-link -l | grep -A1 'alsa_input.*capture_F'

# 5. driver が bluez_output で、ERR が増えていないか
pw-top -b -n 3
```

LED (基板の緑): ゆっくり点滅 = 接続待ち / 点灯 = 再生中 / 速い点滅 = 異常。

### うまくいかないとき

| 症状 | 見るところ |
|---|---|
| `make` で `Bytecode version mismatch` 相当のエラー | mruby/c と mrbc の版が合っていない。`mrbc --version` が 3.x であること |
| `connecting to ...` が続く | ペアリングと `trust` 済みか。イヤホンがスマホに先に繋がっていないか（LDAC では 1 台としかつながらない機種がある） |
| sink が出ない | `systemctl --user status wireplumber`。`seat-monitoring = disabled` が効いているか (`wpctl status`) |
| USB オーディオが PC に出ない | `systemctl status ldac-gadget`、`cat /sys/kernel/config/usb_gadget/ldac/UDC`、ケーブルが USB ポート側か |
| プレーヤーが「device instance not found」 | 古い出力先が保存されている。プレーヤーの出力デバイス設定で選び直す |
| 音が出ない（Capture Rate は 96000） | 手順 4 の直結が無い。デーモンが 3 秒ごとにつなぎ直す。ログに `relinked:` が出るか |
| コーデックが `sbc` / `aac` | イヤホン側アプリで LDAC が有効か |

## 構成

```
src/main.c                       VM の起動と、Ruby 用の C メソッド (sh / capture / write_file / quit)
rb/config.rb                     設定
rb/local.rb.example              実機ごとの設定の見本 (rb/local.rb に写す)
rb/bridge.rb                     接続の状態機械 (タスク 1)
rb/led.rb                        LED 表示 (タスク 2。同じ VM 上で並行動作)
scripts/gadget.sh                USB 複合ガジェット (音声 UAC2 + ネットワーク NCM) を作る / 外す
scripts/setup.sh                 セットアップ
scripts/pair.sh                  ペアリング
scripts/measure.sh, longrun.sh   測定 (longrun.sh は CPU を多く使う。試聴中は使わない)
conf/                            PipeWire / WirePlumber / systemd / tmpfiles の設定
docs/design/                     基本設計書・詳細設計書・プログラム詳細仕様・UML 図 (uml/)
docs/environment.md              実機の版と設定の記録
```

mruby/c が担当するのは制御だけで、音声データは PipeWire が運ぶ。

### mruby/c の版について

`release3.4` に固定している。Trixie の `mrbc` (mruby 3.3) が出すバイトコードは `RITE0300` で、mruby/c 4.0 は `RITE0400` しか読まない。

## ライセンス

このリポジトリのコードと文書は MIT ライセンスで公開している（全文は [LICENSE](LICENSE)）。使用・改変・再配布ができる。再配布するときは、著作権表示とライセンス文を残すこと。動作は保証しない。

[mruby/c](https://github.com/mrubyc/mrubyc) は、このリポジトリに含めていない。`make` を実行したときに `vendor/mrubyc` へ取得する。mruby/c のライセンスは BSD 3-Clause License で、この MIT ライセンスとは別である。ビルドしたプログラムを配布するときは、mruby/c の著作権表示とライセンス文も添えること。
