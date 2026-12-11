# ldac-bridge プログラム詳細仕様

詳細設計書（02_detailed_design.md）の 5 章を、コードと同じ細かさまで書き下ろしたもの。src/main.c、rb/*.rb、Makefile から起こした（2026-12-09）。
実在の値は書かない。イヤホンのアドレスは `XX:XX:XX:XX:XX:XX`、それを `_` でつないだものは `XX_XX_XX_XX_XX_XX` と書く。

図との対応: 部品 uml/02、関数と定数 uml/09、状態 uml/03、準備 uml/04、見張り uml/05、LED uml/06、起動 uml/08。

---

## 1. 前提

| 項目 | 値 | 守らないと |
|---|---|---|
| OS | Raspberry Pi OS（Trixie）64-bit | — |
| PipeWire / WirePlumber | 1.4.2 / 0.5.8 | `list-codecs` の返し方（4.3）が版で変わると、コーデックを切り替えられない |
| 言語の設定 | `LC_ALL=C`（ldac-bridge.service の Environment） | pactl の出力が日本語になり、`Sample Spec` などの grep が当たらない |
| 実行ユーザー | PipeWire と同じユーザー（user サービス） | pactl / pw-link が PipeWire に届かない |
| sudo | 次の 2 つをパスワード無しで実行できること: `/usr/local/sbin/ldac-gadget up`、`poweroff` | `sudo -n` が失敗し、ガジェットを作れない / 電源を切れない（どちらも止まらずに失敗として扱う） |
| LED の権限 | /etc/tmpfiles.d/ldac-bridge-led.conf で `/sys/class/leds/ACT/trigger` と `brightness` を 0666 | LED タスクが何もせずに終わる（ブリッジは動く） |
| mrbc | apt の mrbc（mruby 3.3、RITE0300） | mruby/c 4.0 と組むと「Bytecode version mismatch」 |
| mruby/c | release3.4 に固定（Makefile の MRUBYC_TAG） | 同上 |

## 2. ビルド

| 手順 | コマンド（Makefile） |
|---|---|
| mruby/c を取る | `git clone --depth 1 -b release3.4 https://github.com/mrubyc/mrubyc.git vendor/mrubyc`（`vendor/mrubyc/src/mrubyc.h` が無いときだけ） |
| bridge のバイトコード | `mrbc -Bbridge_bytecode -o build/bridge_bc.c rb/config.rb rb/local.rb rb/bridge.rb`（この順に連結。定数は前のファイルで決める） |
| led のバイトコード | `mrbc -Bled_bytecode -o build/led_bc.c rb/led.rb` |
| コンパイル | `cc -O2 -Wall -DNDEBUG -Ivendor/mrubyc/src -Ivendor/mrubyc/hal/posix` |
| VM の部品 | alloc c_array c_hash c_math c_numeric c_object c_proc c_range c_string class console error global keyvalue load mrblib rrt0 symbol value vm（各 .c）と hal/posix/hal.c |
| リンク | main.o、bridge_bc.o、led_bc.o、VM の部品 → `build/ldac-bridge` |
| 入れる | `install -D -m 755 build/ldac-bridge ~/.local/bin/ldac-bridge` の後 `systemctl --user restart ldac-bridge.service`（失敗しても止めない） |
| rb/local.rb が無い | 「rb/local.rb がありません。cp rb/local.rb.example rb/local.rb として BT_MAC を書いてください」と出して止まる |

## 3. C ホスト（src/main.c）

### 3.1 起動

1. `mrbc_init(memory_pool, MRBC_MEMORY_SIZE)`。プールは静的配列で 256 KB（`MRBC_MEMORY_SIZE` を外から与えれば変えられる）。
2. 4 つのメソッドを Object に定義する（`mrbc_define_method(0, 0, 名前, 関数)`）。Ruby のどこからでも呼べる。
3. `mrbc_create_task(bridge_bytecode)`、`mrbc_create_task(led_bytecode)`。どちらかが失敗したら終了コード 1 で終わる。
4. `mrbc_run()`。全タスクが終われば終了コード 0。

### 3.2 メソッド

| メソッド | 引数の検査 | 処理 | 戻り値 | 失敗時 |
|---|---|---|---|---|
| `sh(cmd)` | 引数 1 つ、String | `system(cmd)`（/bin/sh -c） | 正常終了なら終了コード（0〜255） | 引数が違う・起動できない・シグナルで終わった → -1 |
| `capture(cmd)` | 引数 1 つ、String | `popen(cmd, "r")` で標準出力を最大 2047 バイト読む。残りは 256 バイトずつ読み捨ててから `pclose`（子を SIGPIPE で終わらせないため）。末尾の `\n` `\r` 空白 タブを取り除く | 読んだ文字列 | 引数が違う・popen 失敗 → 空文字列。終了コードは返さない |
| `write_file(path, str)` | 引数 2 つ、どちらも String | `fopen(path, "w")`、`fputs`、`fclose` | 書けて閉じられたら true | それ以外 false |
| `quit(code)` | 引数が Integer ならその値、無ければ 0 | `fflush(NULL)` の後 `exit(code)` | 戻らない | — |

注意:
- 2047 バイトを超えた出力は捨てられる。コマンド側で grep / cut / `-m1` を使い、短くしてから受け取る。
- **C のメソッドを実行している間、VM はタスクを切り替えない。** sh / capture の間は led タスクも止まる（実測は 02 の 10 章 M6）。
- sh / capture には時間の上限が無い。上限が要るコマンドは、コマンド側に `timeout` を付ける（現状は `bluetoothctl connect` だけ。7 章）。

## 4. bridge タスク（rb/config.rb + rb/local.rb + rb/bridge.rb）

### 4.1 定数

| 名前 | 場所 | 値 | 使う所 |
|---|---|---|---|
| `WANT_CODEC` | config.rb | `"ldac"` | ensure_codec、codec_id |
| `ON_DISCONNECT` | config.rb | `:reconnect`（他に `:poweroff`） | メインループの最後 |
| `RETRY_SEC` | config.rb | 5 | wait_earphone の再試行の間隔 |
| `WATCH_SEC` | config.rb | 3 | 再生中の見張りの間隔、earphone_gone? の間隔 |
| `BT_MAC` | local.rb | `"XX:XX:XX:XX:XX:XX"` | bt_connect、ログ |
| `MAC_US` | bridge.rb | `BT_MAC.tr(":", "_")` | PipeWire の名前の照合 |
| `CARD` | bridge.rb | `"bluez_card." + MAC_US` | send-message の宛先 |
| `LOST_CHECKS` | bridge.rb | 3 | earphone_gone? |
| `MRUBYC_VERSION` | mruby/c | — | 起動時のログ |

### 4.2 グローバル変数

| 名前 | 型 | 初期値 | 書く | 読む |
|---|---|---|---|---|
| `$led` | Integer | 0 | bridge（wait_earphone で 0、成功で 1、失敗で 2、後片付けで 0） | led タスク。**タスク間で共有するのはこれだけ** |
| `$link_src` | String | `""` | link_start（張った入力名）、link_clear（空に戻す） | link_clear |
| `$link_sink` | String | `""` | 同上（出力名） | link_clear |

### 4.3 PipeWire を読む関数

コマンドはすべて `capture`（出力を受け取る）か `sh`（終了コードだけ）で呼ぶ。`2>/dev/null` で標準エラーを捨てる。

| 関数 | 呼び方 | コマンド（そのまま） | コードが前提にしている出力の形 | 返す値 |
|---|---|---|---|---|
| `audio_ready?` | sh | `pactl info >/dev/null 2>&1` | — | 終了コードが 0 なら true |
| `bt_sink` | capture | `pactl list short sinks 2>/dev/null \| cut -f2 \| grep -F -m1 'bluez_output.XX_XX_XX_XX_XX_XX'` | タブ区切りの 2 列目が名前。例 `bluez_output.XX_XX_XX_XX_XX_XX.1` | 最初に当たった名前。無ければ `""` |
| `usb_source` | capture | `pactl list short sources 2>/dev/null \| cut -f2 \| grep -v '\.monitor$' \| grep -m1 '^alsa_input\.'` | 2 列目が名前。出力のモニター（末尾 `.monitor`）は除く | `alsa_input.` で始まる最初の入力名。無ければ `""` |
| `bt_codec` | capture | `pactl list sinks 2>/dev/null \| grep -F -A60 'bluez_output.XX_XX_XX_XX_XX_XX' \| grep -m1 'api.bluez5.codec' \| cut -d'"' -f2` | 出力名の行から 60 行以内に `api.bluez5.codec = "ldac"` の行がある | `"ldac"` など。無ければ `""` |
| `bt_spec` | capture | `pactl list sinks 2>/dev/null \| grep -F -A8 'bluez_output.XX_XX_XX_XX_XX_XX' \| grep -m1 -i 'Sample Spec' \| cut -d: -f2` | 出力名の行から 8 行以内に `Sample Specification: float32le 2ch 96000Hz` の形の行がある | `" float32le 2ch 96000Hz"` の形（先頭に空白。ログでは strip する） |

注意:
- **注意 1:** bt_sink は `grep -F`(文字どおりの照合)で、アドレスの部分だけを照合している。PipeWire が名前の後ろに付ける番号などは問わない。
- **注意 2:** usb_source は、`alsa_input.` で始まる入力が 2 つ以上あると最初の 1 つを取る。USB ガジェットのほかにマイクなどをつなぐ構成は考えていない。
- **注意 3:** bt_codec と bt_spec は「何行先まで見るか」(60 行 / 8 行)に頼っている。pactl の出力の並びが変わると当たらなくなる。

### 4.4 Bluetooth の関数

| 関数 | 処理 | 戻り値 | 時間 |
|---|---|---|---|
| `bt_connect` | `sh("timeout 20 bluetoothctl connect XX:XX:XX:XX:XX:XX >/dev/null 2>&1")` | 終了コード（呼び出し側は見ない。つながったかは bt_sink で判断） | 最大 20 秒（timeout） |
| `codec_id` | 下の 1 本のコマンドを capture | 番号の文字列。無ければ `""` | — |
| `ensure_codec` | 下の手順 | なし | sleep 3 を含む |

codec_id のコマンド:

```
pactl send-message /card/bluez_card.XX_XX_XX_XX_XX_XX/bluez list-codecs 2>/dev/null | tr '{' '\n' | grep -i '"description":"ldac"' | cut -d'"' -f4
```

前提にしている返し方（PipeWire 1.4。名前ではなく番号が返る）:

```
[{"name":"8","description":"LDAC"},{"name":"1","description":"SBC"},...]
```

`{` で行に分け、description が WANT_CODEC と一致する行（大文字小文字は無視）の、`"` で区切った 4 番目（name の値）を取る。LDAC は `"8"`。

ensure_codec の手順:

1. `codec = bt_codec`
2. `codec != WANT_CODEC` のとき:
   1. `id = codec_id`
   2. ログ `codec is '<codec>', switching to ldac (id=<id>)`
   3. `id` が空でなければ `sh("pactl send-message /card/<CARD>/bluez switch-codec <id> >/dev/null 2>&1")`（結果は見ない）
   4. `sleep 3`
   5. `codec = bt_codec`
3. ログ `codec=<codec> spec=<bt_spec を strip>`
4. まだ `codec != WANT_CODEC` なら、ログ `WARNING: ldac で繋がっていない (イヤホン側の設定とマルチポイントを確認)`。**止めずにそのまま続ける**（AAC / SBC でも音は出す）。

### 4.5 USB ガジェットの関数

| 関数 | 処理 | 戻り値 |
|---|---|---|
| `gadget_loaded?` | `sh("test -e /sys/kernel/config/usb_gadget/ldac/UDC")` | 0 なら true |
| `gadget_load` | gadget_loaded? が true ならすぐ true。違えば `sh("sudo -n /usr/local/sbin/ldac-gadget up >/dev/null 2>&1")`、0 以外ならログ `ERROR: USB ガジェットを作れない (ldac-gadget up)` | 成功 true / 失敗 false |

ガジェットは通常、起動時に ldac-gadget.service が作る。ここは無かったときの保険。デーモンはガジェットを外さない（`down` は呼ばない）。

### 4.6 直結の関数

ポート名は `<入力名>:capture_FL` / `capture_FR`、`<出力名>:playback_FL` / `playback_FR` の固定。

| 関数 | 処理 | 戻り値 |
|---|---|---|
| `link_clear` | `$link_src` が空でなければ `pw-link -d <src>:capture_FL <sink>:playback_FL` と FR を sh（結果は見ない）。その後 `$link_src` `$link_sink` を空にする | なし |
| `link_ok?(src, sink)` | `capture("pw-link -l 2>/dev/null \| grep -A1 '^<src>:capture_F[LR]$' \| grep -c '<sink>:playback_F[LR]'")` | 結果が `"2"` なら true |
| `link_start(src, sink)` | `pw-link <src>:capture_FL <sink>:playback_FL` と FR を sh（**終了コードは見ない**。既にあると失敗するため）。`$link_src = src`、`$link_sink = sink`。最後に `link_ok?(src, sink)` | 2 本あれば true |
| `keep_link` | `src = usb_source`、`sink = bt_sink`。どちらか空なら何もしない。`link_ok?` なら何もしない。違えば `link_start`。成功ならログ `relinked: <src> -> <sink>`、失敗なら `ERROR: relink failed (<src> -> <sink>)` | なし |

前提にしている `pw-link -l` の形: 出力ポートの行（行頭から `<src>:capture_FL`）のすぐ次の行に、つながっている先（`<sink>:playback_FL` を含む行）が出る。`-A1` で次の 1 行だけを見るので、1 つの入力ポートが 2 か所以上につながっている場合は、2 か所目以降を数えない。

### 4.7 状態ごとの関数

**wait_audio**
- `n = 0`
- `audio_ready?` が false の間:
  1. `n += 1`
  2. `n > 30` ならログ `ERROR: PipeWire (pipewire-pulse) に繋がらない` を出して `quit 1`
  3. `sleep 2`
- 最初の確認から数えて 31 回目の失敗で終わる。待つのは約 60 秒（2 秒 × 30 回）。
- `quit 1` なので、systemd が 5 秒後に起動し直す。

**wait_earphone**
- `$led = 0`、`n = 0`
- `bt_sink` が空の間:
  1. `n % 12 == 0` のときだけログ `connecting to XX:XX:XX:XX:XX:XX ...` を出す(ログを 12 回に 1 回に間引く)
  2. `bt_connect`
  3. `n += 1`
  4. まだ `bt_sink` が空なら `sleep RETRY_SEC`
- 抜けたらログ `earphone connected: <出力名>`
- **上限は無い**(つながるまで待ち続ける)。
- 1 周は最大で約 25 秒: bt_connect の最大 20 秒 + 5 秒。この間 led タスクは止まる(7 章)。

**start_stream**(戻り値 true / false)
1. `sleep 2`(プロファイルが落ち着くのを待つ)
2. `ensure_codec`
3. `sink = bt_sink`。空なら false
4. `gadget_load` が false なら false
5. 入力を待つ:
   - `src = usb_source`
   - 空の間 `n < 20` まで `sleep 1` → `src = usb_source` をくり返す
   - それでも空なら、ログ `ERROR: USB ガジェットの入力が PipeWire に現れない` を出して false
6. `link_start(src, sink)` が false なら、ログ `ERROR: 直結できない (<src> -> <sink>)` を出して false
7. `sh("pactl set-default-sink <sink> >/dev/null 2>&1")`(結果は見ない)
8. ログ `streaming: <src> -> <sink>`、true

かかる時間は最短で約 2 秒、最長で約 25 秒以上:
- 最短: sleep 2 だけで、コマンドの時間は含まない。
- 最長: sleep 2 + 切替 3 + 入力待ち 20。

**stop_stream:** `link_clear` だけ。

**earphone_gone?**(戻り値 true / false)
- `n = 0`
- `n < LOST_CHECKS` の間:
  1. `bt_sink` が空でなければ、すぐ false
  2. `n += 1`
  3. `n < 3` なら `sleep WATCH_SEC`
- 全部空なら true。
- 3 回とも空のときに、判定まで約 6 秒かかる(3 秒 × 2)。
- メインループの `sleep WATCH_SEC` と合わせると、イヤホンが消えてから切断と判定するまで約 6〜9 秒。

### 4.8 メインループ

```
log "start (mruby/c <版>) target=XX:XX:XX:XX:XX:XX"
wait_audio
link_clear                      # 前回の直結は覚えていないので、実際は何もしない
# 起動時に USB は切らない (デーモンの再起動で PC 側の再生を止めないため)

loop:
  wait_earphone
  if start_stream
    $led = 1
    until earphone_gone?
      keep_link
      sleep WATCH_SEC
    log "earphone disconnected"
  else
    $led = 2
    sleep 10
  stop_stream
  $led = 0
  if ON_DISCONNECT == :poweroff
    log "poweroff"
    sh "sudo -n poweroff"
    quit 0                      # poweroff が失敗しても終わる
```

注意: `link_clear` は `$link_src` しか見ない。プロセスが再起動すると変数は空に戻るので、前のプロセスが張った直結は外さない。直結は PipeWire に残り、再生は途切れない。

### 4.9 ログ

すべて標準出力に `[bridge] <文>` の形で出す。systemd が journal に入れる（`sudo journalctl _SYSTEMD_USER_UNIT=ldac-bridge.service -f`）。

| 文の先頭 | いつ |
|---|---|
| `start (mruby/c ...)` | 起動 |
| `connecting to ...` | イヤホン待ちの 12 回に 1 回 |
| `earphone connected: ...` | イヤホンが見えた |
| `codec is '...', switching to ...` | コーデックが違った |
| `codec=... spec=...` | 準備のたび |
| `WARNING: ... で繋がっていない ...` | 切り替えた後も LDAC でない |
| `ERROR: USB ガジェットを作れない ...` | gadget_load の失敗 |
| `ERROR: USB ガジェットの入力が PipeWire に現れない` | 入力待ちが 20 秒を超えた |
| `ERROR: 直結できない ...` | 準備で 2 本そろわない |
| `streaming: ... -> ...` | 準備の成功 |
| `relinked: ... -> ...` / `ERROR: relink failed ...` | 再生中の張り直し |
| `earphone disconnected` | 切断と判定 |
| `ERROR: PipeWire (pipewire-pulse) に繋がらない` | 起動時の待ちが約 60 秒を超えた |
| `poweroff` | :poweroff で電源を切る前 |

## 5. led タスク（rb/led.rb）

1. `LED_DIR = "/sys/class/leds/ACT"`
2. `write_file(LED_DIR + "/trigger", "none")`（結果は見ない）
3. `led(false)`（`brightness` に `"0"`）が false なら、`[led] /sys/class/leds/ACT に書けないので LED 表示は無効` を出してタスクを終える。
4. 書けたら、ずっと次をくり返す。

| `$led` | 動作 | 1 周 |
|---|---|---|
| 1 | 点灯、`sleep_ms 1000` | 1000 ms |
| 2 | 点灯 `sleep_ms 100`、消灯 `sleep_ms 100` | 200 ms |
| それ以外（0） | 点灯 `sleep_ms 500`、消灯 `sleep_ms 500` | 1000 ms |

`$led` を見るのは 1 周に 1 回なので、値が変わってから反映されるまで最大 1 秒かかる。bridge が sh / capture の中にいる間は、sleep_ms が終わっても次に進めない（7 章）。

## 6. 外から起きることと、そのときの動き

コードが実際にどう動くかを書く。「確認」は、実機でその動きを確かめた記録があるかどうか。

| 起きること | 動き | 確認 |
|---|---|---|
| 起動時に PipeWire がまだ無い | 2 秒おきに待つ。約 60 秒でだめなら quit 1 → systemd が 5 秒後に起動し直す | 記録なし |
| イヤホンの電源が切れている | 5 秒 + 最大 20 秒おきに connect を試し続ける | 記録なし |
| イヤホンが LDAC 以外でつながった | 切替を 1 回試す。だめなら WARNING を出してそのコーデックで再生する | 記録なし |
| USB ガジェットが無い | sudo -n ldac-gadget up で作る。失敗したら異常（10 秒）→ イヤホン待ちへ | 記録なし |
| PC が USB をつながず、入力が現れない | 20 秒待って異常 → 後片付け → イヤホン待ち。イヤホンはつながったままなので、すぐ準備をやり直す | 記録なし |
| 再生中に PC が USB をつなぎ直した（入力が作り直された） | 次の見張り（約 3 秒以内の周期）で直結を張り直す | 2026-12-07 朝に直結が消えて音が出なくなり、keep_link を足した（bridge.rb のコメント）。足した後の動きの記録はなし |
| 再生中に PipeWire が再起動した | 出力が一瞬見えなくなっても、3 回続けて見えなければ切断とはしない。見えたら keep_link が張り直す | 記録なし |
| 再生中にイヤホンが切れた | 約 6〜9 秒で切断と判定 → 直結を外す → イヤホン待ち（:poweroff なら電源を切る） | 未試験（02 の課題 I3） |
| デーモンが落ちた・再起動した | systemd が 5 秒後に起動し直す。USB も直結も外さないので、PC 側の再生は止まらない | 記録なし |
| pactl / pw-link が返ってこない | **対策なし。** 返るまで bridge も LED も止まる | — |
| LED に書けない | LED タスクだけ終わる。ブリッジは動く | 記録なし |

## 7. 時間の上限と止まる所

| 場所 | 上限 | その間 LED |
|---|---|---|
| bt_connect | 20 秒（timeout） | 止まる |
| ほかの sh / capture（pactl、pw-link、sudo） | **無し** | 止まる |
| wait_audio | 約 60 秒 | 止まらない（sleep の間は動く） |
| wait_earphone | 無し（つながるまで） | connect の間は止まる |
| start_stream の入力待ち | 20 秒 | 止まらない |

## 8. 試験項目（未実施のものを含む）

関数と状態の移り方が仕様どおりかを確かめる項目。実施済みのものは 02 の 8 章の結果を参照する。

| 番号 | 項目 | 手順 | 合格 | 状態 |
|---|---|---|---|---|
| T1 | 起動から再生まで | イヤホンを入れた状態で Pi を起動し、PC で再生 | ログに `streaming:`、`pw-link -l` で 2 本、LED が点灯 | 直結 2 本・driver は確認済み（02 の 8.2）。LED の記録はなし |
| T2 | LDAC で送る | T1 の後 `codec=` のログと送信量を見る | `codec=ldac spec= float32le 2ch 96000Hz`、送信量 990kbps 前後 | 実施済み（02 の 8.2） |
| T3 | イヤホンの切断と再接続 | 再生中にイヤホンをケースに戻し、また出す | 約 6〜9 秒で `earphone disconnected`、LED がゆっくり点滅、出すと再び `streaming:` | 未実施（02 の課題 I3） |
| T4 | USB のつなぎ直し | 再生中に PC 側で出力先を切り替えて戻す（または USB を抜き差し） | `relinked:` が出て音が戻る | 未実施 |
| T5 | デーモンの再起動 | 再生中に `systemctl --user restart ldac-bridge` | PC 側の再生が止まらない | 未実施 |
| T6 | PipeWire が無い | pipewire-pulse を止めて起動 | 約 60 秒後に ERROR と quit 1、5 秒後に起動し直す | 未実施 |
| T7 | 入力が現れない | PC の USB の音声を使わない状態で、イヤホンをつなぐ | 約 20 秒後に ERROR、LED が速く点滅、10 秒後にイヤホン待ち | 未実施 |
| T8 | LDAC 以外 | イヤホン側で LDAC を切る | switching のログ、WARNING、AAC か SBC で音が出る | 未実施 |
| T9 | :poweroff | ON_DISCONNECT を :poweroff にしてイヤホンを切る | `poweroff` のログの後に電源が切れる | 未実施 |
| T10 | LED に書けない | tmpfiles の設定を外して起動 | `[led] ... 無効` が出て、ブリッジは動く | 未実施 |
| T11 | 長時間 | scripts/longrun.sh で 30 分 | 02 の 8.1 の目安を満たす | 実施済み（02 の 8.2.1） |

## 9. 仕様として決めていないこと（コードにも無い）

- pactl / pw-link が返ってこないときの扱い（6 章、7 章）。
- usb_source が 2 つ以上あるときの選び方。
- PipeWire の版が変わり、`list-codecs` や `pactl list sinks` の形が変わったときの検出。今は切替ができずに WARNING が出るだけになる。
- ノイズ・速さの揺れ（02 の課題 I1）。この仕様どおりに作っても解決しない。
