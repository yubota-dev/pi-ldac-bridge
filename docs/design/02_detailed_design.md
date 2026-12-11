# ldac-bridge 詳細設計書

版: 2026-12-07。実機から読み取った構成に合わせて全面改訂した。基本設計書 docs/design/01_basic_design.md の各項目を、設定値・コマンド・関数の単位まで書き下す。
版・設定の一覧は docs/environment.md にある（実機から読み取った値）。

## 1. ファイル構成

| パス | 役割 | 配置先（Pi） |
|---|---|---|
| src/main.c | C ホスト。VM 起動と C メソッド 4 つ | ビルドして ~/.local/bin/ldac-bridge |
| rb/config.rb | 設定値 | 実行ファイルに埋め込み |
| rb/local.rb | 実機ごとの設定（BT_MAC）。git に入れない。見本は rb/local.rb.example | 実行ファイルに埋め込み |
| rb/bridge.rb | 状態機械（タスク 1） | 実行ファイルに埋め込み |
| rb/led.rb | LED 表示（タスク 2） | 実行ファイルに埋め込み |
| scripts/gadget.sh | USB ガジェットを「音声 + ネットワーク」で作る / 外す | /usr/local/sbin/ldac-gadget |
| conf/systemd/ldac-gadget.service | 起動時に ldac-gadget up | /etc/systemd/system/ |
| conf/systemd/cpu-performance.service | 起動時に CPU を最高速度にする | /etc/systemd/system/ |
| conf/systemd/ldac-bridge.service | デーモンの常駐（ユーザーサービス） | ~/.config/systemd/user/ |
| conf/pipewire/10-ldac-bridge.conf | PipeWire 全体の基準の速さ | ~/.config/pipewire/pipewire.conf.d/ |
| conf/wireplumber/51-ldac-bridge.conf | Bluetooth（役割・コーデック・96kHz・LDAC 音質） | ~/.config/wireplumber/wireplumber.conf.d/ |
| conf/wireplumber/52-usb-gadget.conf | USB 入力（follower 化・余裕） | 同上 |
| conf/tmpfiles/ldac-bridge-led.conf | LED を一般ユーザーで書けるようにする | /etc/tmpfiles.d/ |
| scripts/setup.sh | 一括セットアップ | — |
| scripts/pair.sh | イヤホンのペアリング | — |
| scripts/measure.sh | 短い録音での確認（8 章） | — |
| scripts/longrun.sh | 入口と出口を同時に長時間録る測定（8 章。CPU を多く使う） | — |
| scripts/pi-check.ps1 / pi-wait.ps1 | PC から Pi に届くかを調べる | PC |

## 2. OS とカーネルの設定

| 対象 | 設定 | 目的 |
|---|---|---|
| /boot/firmware/config.txt | `[all]` の下に `dtoverlay=dwc2,dr_mode=peripheral` | USB を機器側（ガジェット）として使う |
| /etc/modules-load.d/ldac-bridge.conf | `dwc2` | 起動時に dwc2 を読む |
| /boot/firmware/cmdline.txt | `modules-load=dwc2,g_ncm` を**入れない** | 旧式のガジェット（g_ncm）が USB を取ると、configfs の複合ガジェットを作れない |
| USB ガジェット | configfs で作る（scripts/gadget.sh、3 章の後の 2.1） | 音声とネットワークを 1 本の USB で同時に使う |
| sudo | パスワード無しで許すのは次の 2 つだけでよい。例（`sudo visudo -f` で /etc/sudoers.d/ の下に置く）: `<ユーザー> ALL=(root) NOPASSWD: /usr/local/sbin/ldac-gadget up, /usr/sbin/poweroff ""`（この限定した書き方での動作は未試験） | bridge.rb が `sudo -n` で、USB ガジェットを作る `ldac-gadget up` と、`ON_DISCONNECT = :poweroff` のときの `poweroff` を呼べるように |
| Wi-Fi | **止める**: config.txt に `dtoverlay=disable-wifi`、NetworkManager は `nmcli radio wifi off` | Wi-Fi と Bluetooth は 1 本のアンテナを共用する。開発・保守は USB で行う |
| CPU | cpu-performance.service で scaling_governor = performance | 省電力モードの速度切り替えで処理が遅れないように |
| 実時間優先度 | **与えない**（user@.service の LimitRTPRIO を上げない） | 2026-12-06 に与えたところ、Wi-Fi・Bluetooth のドライバが動かなくなり、Pi が通信不能になって音も悪化した |

### 2.1 USB ガジェット（scripts/gadget.sh）
| 項目 | 値 |
|---|---|
| 場所 | /sys/kernel/config/usb_gadget/ldac |
| idVendor / idProduct | 0x1d6b / 0x0104（Linux Foundation / Multifunction Composite Gadget） |
| 機器の種類 | 0xEF / 0x02 / 0x01（複合機器、IAD） |
| 文字列 | manufacturer / product = "ldac-bridge"、serial = "0001" |
| 機能 1 | uac2.usb0：c_srate / p_srate = 96000、c_ssize / p_ssize = 4、c_chmask / p_chmask = 3 |
| 機能 2 | ncm.usb0：Pi 側の口は usb0 |
| MaxPower | 250 |
| PC での見え方（Windows 11） | 「USB Composite Device」、オーディオ「スピーカー (2- Source/Sink)」、ネットワーク「UsbNcm Host Device」 |

g_audio（旧式）からこの形に替えたとき、Windows からは別の機器に見えた。プレーヤーは古い機器を探して「WASAPI device instance not found」になり、出力先の選び直しが要った。

### 2.2 USB 側のネットワーク
| 項目 | 値 |
|---|---|
| 接続名（NetworkManager） | netplan-usb0 |
| Pi のアドレス | 169.254.77.2/16（手動）、IPv6 無効、自動接続 |
| PC のアドレス | Windows が 169.254.x.x を自動で付ける |
| 接続 | `ssh <ユーザー>@169.254.77.2`。2026-12-07 の実測で ping 0ms、取りこぼし 0 |

## 3. PipeWire / WirePlumber の設定値

### 3.1 10-ldac-bridge.conf（PipeWire 全体）
| キー | 値 | 理由 |
|---|---|---|
| default.clock.rate | 96000 | 入口・出口と同じ速さ。48000 にすると USB を 2 倍速で読み、50% が無音になった |
| default.clock.allowed-rates | [ 96000 ] | 途中で速さを変えさせない |

### 3.2 51-ldac-bridge.conf（Bluetooth）
| キー | 値 | 理由 |
|---|---|---|
| wireplumber.profiles.main.monitor.bluez.seat-monitoring | disabled | 画面なし（ログイン席なし）でも Bluetooth を使う |
| bluez5.roles | [ a2dp_source ] | 音を送る側だけ |
| bluez5.codecs | [ ldac aac sbc_xq sbc ] | LDAC を最優先にする |
| bluez5.default.rate | 96000 | LDAC を 96kHz で開く |
| bluez5.a2dp.ldac.quality | "hq" | 990kbps 設定。2026-12-07 の実測で送信量 1,026kbps |

### 3.3 52-usb-gadget.conf（USB 入力）
対象ノード: `node.name ~ alsa_input.platform-3f980000.usb.*`

| キー | 値 | 理由 |
|---|---|---|
| priority.driver | 100 | Bluetooth 出力より低くして、driver を Bluetooth に渡す。USB が driver だと bluez5 が電波に送らない（送信量 0kbps） |
| api.alsa.headroom | 4096 | follower として読むときの余裕。0 / 1024 / 2048 / 4096 で比べたが、短い録音の結果は測り方の誤り（8.3）を含むため、値の優劣は未確定 |
| api.alsa.period-size | 1024 | PipeWire の受け渡し単位（1,024）にそろえる |
| session.suspend-timeout-seconds | 0 | 無音で入力を止めない |

`api.alsa.disable-tsched = true` は**使わない**。follower のときに取りこぼし（ERR 139 回）が出た。

## 4. PipeWire のグラフ（図6）

| ノード | 形式 | 役 |
|---|---|---|
| bluez_output.XX_XX_XX_XX_XX_XX.1 | F32LE 2ch 96000Hz / LDAC hq | driver（1,024 サンプル = 10.7ms ごとに処理を起こす） |
| alsa_input.platform-3f980000.usb.stereo-fallback | S32LE 2ch 96000Hz | follower |

**中継（module-loopback）は置かない。** USB 入力の capture_FL / capture_FR を、Bluetooth 出力の playback_FL / playback_FR に pw-link で直接つなぐ。
中継は、時計の違う 2 台をつなぐための部品で、中で音を伸び縮みさせて合わせ続ける。しかも pactl で作ると中は 960 / 48000 で動いた。PipeWire ではこの 2 つのノードは同じ時計（driver）で動くので、中継は要らない。

確認コマンド: `pw-top -b -n 3`（driver の行が bluez_output、ERR 列が 0）、`pw-link -l`（直結が 2 本）。

## 5. ldac-bridge（mruby/c）

この章は要約。コマンドそのもの、出力の切り出し方、手順、ログ、異常時の動き、試験項目は 03_program_spec.md に書く。

### 5.1 C メソッド（src/main.c）
| メソッド | 引数 | 戻り値 | 実装 | 失敗時 |
|---|---|---|---|---|
| sh(cmd) | String | Integer（終了コード） | system() | -1 |
| capture(cmd) | String | String（標準出力。末尾の空白と改行を除く。最大 2047 バイト） | popen()。読み残しは捨ててから pclose | 空文字列 |
| write_file(path, str) | String, String | true / false | fopen("w") + fputs | false |
| quit(code) | Integer | 戻らない | fflush + exit | — |

VM のメモリプールは 256KB（MRBC_MEMORY_SIZE）。タスクは 2 本（bridge_bytecode、led_bytecode）。

### 5.2 設定値（rb/config.rb と rb/local.rb）
| 定数 | 値 | 意味 |
|---|---|---|
| BT_MAC | "XX:XX:XX:XX:XX:XX" | 接続するイヤホン |
| WANT_CODEC | "ldac" | 望むコーデック |
| ON_DISCONNECT | :reconnect | イヤホン切断後の動作。:poweroff で電源を切る |
| RETRY_SEC / WATCH_SEC | 5 / 3 | 接続の再試行間隔 / 再生中の確認間隔 |
| LOST_CHECKS（bridge.rb 内） | 3 | 何回続けて見えなければ切断とみなすか（約 9 秒） |

USB の形式（96kHz / 32bit / 2ch）は rb/config.rb ではなく scripts/gadget.sh が決める。

### 5.3 関数（rb/bridge.rb）
| 関数 | 呼ぶコマンド | 戻り値 / 動作 |
|---|---|---|
| audio_ready? | `pactl info` | PipeWire に話せれば true |
| bt_sink | `pactl list short sinks` を grep | `bluez_output.<MAC>` の名前。無ければ空 |
| usb_source | `pactl list short sources` を grep | `alsa_input.` で始まる最初の入力。無ければ空 |
| bt_codec / bt_spec | `pactl list sinks` を grep | "ldac" など / "float32le 2ch 96000Hz" など |
| bt_connect | `timeout 20 bluetoothctl connect <MAC>` | 終了コード |
| codec_id | `pactl send-message /card/<card>/bluez list-codecs` | description が WANT_CODEC に一致する番号（LDAC は "8"） |
| ensure_codec | `pactl send-message ... switch-codec <番号>` | 違っていれば切り替え、3 秒後に確認 |
| gadget_loaded? | `test -e /sys/kernel/config/usb_gadget/ldac/UDC` | 複合ガジェットがあれば true |
| gadget_load | `sudo -n /usr/local/sbin/ldac-gadget up` | 無ければ作る（通常は起動時に ldac-gadget.service が作っている） |
| link_clear | `pw-link -d` | 自分が作った直結を外す |
| link_ok?(src, sink) | `pw-link -l` を grep | 直結が 2 本あれば true |
| link_start(src, sink) | `pw-link <src>:capture_FL <sink>:playback_FL`（FR も） | 直結できれば true |
| keep_link | usb_source / bt_sink / link_ok? / link_start | 再生中に直結が消えていたらつなぎ直し、`relinked:` とログに書く |
| earphone_gone? | bt_sink を WATCH_SEC 間隔で LOST_CHECKS 回 | 全部空なら true |

### 5.4 状態遷移（図3、図4）
| 状態 | 入る条件 | すること | $led | 出る条件 |
|---|---|---|---|---|
| PipeWire 待ち | 起動 | audio_ready? を 2 秒ごと | 0 | 通る / 60 秒でだめなら quit 1 |
| イヤホン待ち | 上 / 後片付けのあと | bt_connect を 5 秒ごと | 0（ゆっくり点滅） | bt_sink が現れる |
| 準備 | 上 | ensure_codec → gadget_load → usb_source を最大 20 秒待つ → link_start → set-default-sink | 0 | 成功 / 失敗 |
| 再生中 | 準備成功 | WATCH_SEC ごとに keep_link、earphone_gone? を確認 | 1（点灯） | earphone_gone? が true |
| 異常 | 準備失敗 | 10 秒待つ | 2（速い点滅） | 10 秒後 |
| 後片付け | 再生中 / 異常のあと | link_clear | 0 | :reconnect ならイヤホン待ち、:poweroff なら電源オフ |

USB は切らない。PC からは、Pi の電源が入っている間ずっと「スピーカー (2- Source/Sink)」が見える。

## 6. ビルド（図5）
1. `make` が mruby/c release3.4 を vendor/mrubyc に clone する。
2. `mrbc -Bbridge_bytecode rb/config.rb rb/local.rb rb/bridge.rb` と `mrbc -Bled_bytecode rb/led.rb` で、C 配列にする（RITE0300）。
3. VM 本体、hal/posix、main.c と一緒に `cc -O2 -Wall -DNDEBUG` でリンクする。
4. `make install` で ~/.local/bin に置き、ユーザーサービスを再起動する。

mruby/c 4.0（RITE0400）は apt の mrbc 3.3（RITE0300）と組めない。release3.4 に固定する。

## 7. セットアップ手順
1. Imager で Raspberry Pi OS Lite 64-bit を書く。最初の接続用に Wi-Fi（2.4GHz の SSID）と SSH を設定する。
2. `./scripts/setup.sh`（パッケージ、dwc2、PipeWire / WirePlumber の設定、権限、CPU、USB ガジェット、USB 側のネットワーク、ビルド、サービス登録）。
3. 再起動する。
4. イヤホンをペアリングモードにして `./scripts/pair.sh` → `./scripts/pair.sh <MAC>`。Bonded が yes になること。
5. rb/local.rb.example を rb/local.rb に写し、BT_MAC を書いて `make install`。
6. PC から `ssh <ユーザー>@169.254.77.2` で入れることを確かめる。
7. 確かめたら `sudo nmcli radio wifi off` と、config.txt への `dtoverlay=disable-wifi` の追記。以後は USB 経由で保守する。rfkill block だけでは再起動で戻ることがある（2026-12-11 に実機で戻っていた）。
8. PC のプレーヤーで出力先「スピーカー (2- Source/Sink)」（番号は PC により違う）を選ぶ。

## 8. 試験

### 8.1 合格の判断
**オーナーが聴いて、ノイズと速さの揺れがないこと**を最終の判断とする。数値は、聴いてもらう前の確認に使う。

| 項目 | 測る場所 | 目安 |
|---|---|---|
| 送信量 | hciconfig hci0 の TX bytes の増分 | LDAC hq で 990kbps 前後 |
| 入口 | `amixer -c UAC2Gadget cget iface=PCM,name='Capture Rate'` | 96000（PC が送っている） |
| ERR | pw-top の ERR 列 | 増えない |
| driver | pw-top で `+` の付かない行 | bluez_output |
| 直結 | `pw-link -l` | USB 入力から Bluetooth 出力へ 2 本 |

### 8.2 2026-12-07 の結果（現構成）
| 項目 | 結果 |
|---|---|
| 入口 | 96000 |
| 送信量 | 1,025〜1,026kbps |
| ERR | 0 |
| driver | bluez_output |
| 直結 | 2 本 |
| オーナーの試聴 | 「今のところ気づかない」（短時間） |

### 8.2.1 2026-12-07 の長時間測定（scripts/longrun.sh、30 分）
| 項目 | 結果 |
|---|---|
| 音が届いていた時間 | 10 秒区間 179 のうち 153（約 25.5 分）。最初の約 3 分と曲間は無音 |
| 中継器が作った途切れ（NEW） | **0** |
| 無音の数 | USB in 11、BT out 11（すべて両方にある＝曲間など元の音源の無音） |
| 送信量（10 秒ごと 180 回） | 最小 1,019 / 中央 1,025 / 最大 1,026kbps |
| ERR（開始時・終了時） | 0 / 0 |
| 測定の負荷 | gapmon は CPU 上位に出ない。parec が約 8% |

### 8.3 測り方の誤り（記録）
- **短い録音の先頭は数えてはいけない。** pw-record で 3 秒ずつ録ると、録音を始めた瞬間に 1,024 サンプル（10.7ms）の無音が入ることがある。2026-12-06 に「BT out の抜け」として報告していたものは、位置を調べるとすべて 0.000 秒、つまり録音開始の作り物だった。続けて 60 秒録ると 0 回だった。measure.sh は先頭 0.1 秒を数えないように直した。
- この誤った測定をもとに出した「Bluetooth の消費が 0.17〜0.22% 遅い」「PipeWire の Capture Pitch 補正が足りない」という説明は、**撤回する**（録音の長さと時間から速さを出していたので、同じ誤りを含む）。
- **測定が音を悪くする。** longrun.sh は Python で 1 サンプルずつ数えるため、2 本同時に動かすと Pi の CPU を 150% ほど使う。その間、オーナーにはノイズが増えて聞こえた。聴いてもらっている間は動かさない。軽い測定（C で書く）に置き換えるまで、長時間の測定には使わない。
- **Pi の中で測れるのは「送る前の音」だけ。** 電波で欠けた分はイヤホン側で起きるので、Pi の録音には出ない。送信量（TX）の落ち込みが手がかりになる。
- 確かめたこと: PipeWire を止め、arecord で USB を直接 20 秒録ると抜けは 0。PC から届く音はきれい。

### 8.4 2026-12-06〜07 に確かめた原因の候補
| 候補 | 確かめ方 | 結果 |
|---|---|---|
| USB で届く音 | arecord で直接録る | きれい（抜け 0） |
| 中継（module-loopback） | 外して直結にする | 外した。中で 48kHz、伸び縮みあり |
| Bluetooth のシリアル線 | デバイスツリーの max-speed、hciconfig のエラー | 300 万ボー、エラー 0。問題なし |
| 電波の強さ | hcitool rssi / lq | RSSI 0（適正範囲）、品質 255。問題なし |
| Wi-Fi の共存設定 | ファームの設定ファイル | btc_mode=1 などが入っている |
| 実時間優先度 | 与える / 外す | 与えると悪化（ドライバが止まる）。外した |
| CPU の省電力モード | performance に固定 | 固定後、USB 入力の ERR が 295 → 1 |
| Wi-Fi の使用 | 止めて USB で保守 | 止めた構成で、送信量 1,026kbps、オーナーが「気づかない」 |

## 9. 未解決の課題

### I1 ノイズ・速さの揺れの原因が確定していない
- 現構成（中継なし、Wi-Fi 停止、実時間優先度なし、CPU 全速）では、オーナーが短時間聴いてノイズに気づかなかった。
- ただし 2026-12-07 の比較（再生中に途中で Wi-Fi を切る）では、Wi-Fi を切った後半も送信量 739kbps で、ゴロゴロが出た。いまの構成との違いは、Wi-Fi を最初から止めていることと、Wi-Fi 経由の SSH 通信がないこと。どれが効いたかは切り分けていない。
- 2026-12-07 の 30 分測定（8.2.1）では、中継器が作った途切れ 0、送信量の落ち込みなし。Pi の中と送信量の範囲では、ノイズの原因は見つからない。
- 次の手: より長い時間（数時間）の測定と、オーナーの試聴の照合。

### I3 イヤホン切断時の動作
- 未試験。現構成では USB を切らないので、切断時は直結を外してイヤホン待ちに戻るだけ。PC 側の出力先は Pi のまま残る。

### I4 iPhone を送り手にしたときの動作
- 最終目的。iOS が複合ガジェット（音声 + NCM）の音声を使えるか、96kHz で送るか、Pi への給電は未確認。

### I6 イヤホンへの接続中、LED が止まる
- mruby/c は C メソッドの実行中にタスクを切り替えない（10 章 M6、実機で確認）。イヤホン待ちの bt_connect は `timeout 20 bluetoothctl connect` を sh で呼ぶので、接続できない間は最大 20 秒ずつ LED の点滅が止まる。
- 音声には影響しない（音声は PipeWire が運び、このプロセスを通らない）。
- 直し方の候補: コマンドを裏で動かし、終わったかを短い間隔で確かめる（C 側に非同期で起動する命令を足す）。または接続の待ち時間を短くする。

### I5 実機に、使っていないものが入っている
- rtkit（実時間優先度は使っていない）、pipewire-alsa（試験で入れた）。同じ環境にするため setup.sh でも入れている。外すかどうかは未決定。

## 10. mruby/c の課題（この開発で困ったこと・困りそうなこと）

mruby/c を選んだ目的は、mruby/c を実際に使って学ぶことにある。ここには、使う中で分かった普段の Ruby との違いと、その補い方を記録する。区分は次のとおり。
**実体験**：この開発で実際に困った。**確認済み**：実機や資料で確かめた。**未検証**：設計から予想されるが、まだ確かめていない。

| 番号 | 課題 | 区分 | 今回の回避策 | 影響 |
|---|---|---|---|---|
| M1 | バイトコードの版が mrbc と VM で合わないと起動しない（mruby/c 4.0 は RITE0400、apt の mrbc 3.3 は RITE0300） | 確認済み | mruby/c を release3.4 に固定 | 版を上げるときは mrbc と同時に上げる必要がある |
| M2 | 正規表現がない | 実体験 | 文字列の切り出しを grep / cut に任せ、Ruby は「空かどうか」「数が合うか」だけを見る | 判断の材料がシェルの書き方に依存し、テストしにくい |
| M3 | JSON を読めない | 実体験 | `list-codecs` の JSON を tr / grep / cut で切り出す（codec_id） | PipeWire の出力形式が変わると壊れる。実際に「名前でなく番号が返る」ことで一度壊れた |
| M4 | File / Dir / IO クラスがない | 実体験 | C メソッド write_file を自作。読むときは capture("cat ...") でプロセスを起こす | /proc や /sys を頻繁に読む制御では、毎回プロセス起動の負荷がかかる |
| M5 | プロセスの起動と管理（Process.spawn / kill / wait）がない | 実体験 | system() / popen() だけ。常駐プロセスが要る中継（pw-loopback）は使わず、プロセスの要らない pw-link にした | 裏で動き続けるプロセスを使う設計は取りにくい |
| M6 | C メソッドの実行中は、ほかのタスクに切り替わらない。タイマー（SIGALRM）は交代の印を付けるだけで、交代は Ruby の命令 1 つが終わったときにしか起きない（src/vm.c） | 確認済み（2026-12-07 実機、tests/task_block/run.sh：sh("sleep 5") の間 5.07 秒、capture("sleep 3") の間 3.08 秒、もう一方のタスクが止まった） | なし（課題 I6） | イヤホン待ちの `timeout 20 bluetoothctl connect` の間（最大 20 秒）、LED の点滅が止まる |
| M7 | シグナル（SIGTERM）を Ruby で受けられない | 実体験 | 終了時の後片付けをしない設計にした（それが「再起動で PC 側の再生を止めない」に役立った） | 停止しても直結は残る。電源オフの前に後片付けできない |
| M8 | capture が受け取れる長さに上限がある（C 側の 2047 バイト） | 実体験 | pactl・pw-link の長い出力は grep で絞ってから受け取る | `pactl list sinks` の全文は受け取れない |
| M9 | 例外が起きたときの情報が少ない（どの行で止まったか） | 未検証 | なし | 現地での不具合調べが難しい。実機で、わざと例外を起こして確かめる |
| M10 | 制御の周期の正確さ（sleep_ms の精度、HAL posix の tick） | 未検証 | なし | 現構成は 3 秒周期の見張りだけなので影響は小さい。短い周期の制御を足すときに測る |

## 11. 変更履歴
| 日付 | 内容 |
|---|---|
| 2026-11-23 | 初版（実機なし） |
| 2026-12-06 | 実機測定を反映。速さの 96kHz 統一、driver を Bluetooth に、52-usb-gadget.conf 追加、コーデック切り替えを番号指定に、USB の不要な抜き差しの廃止、g_ncm 削除 |
| 2026-12-07 | 実機に合わせて全面改訂（図 1・2・3・4・6 も作り直し）。中継を廃止して直結に、USB ガジェットを configfs の複合（音声 + NCM）に、Wi-Fi 停止と USB での保守、CPU 全速、実時間優先度の不採用。12-06 の「0.2% 遅い」説明は測り方の誤りによるものとして撤回 |
