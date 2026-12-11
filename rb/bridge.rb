# ldac-bridge 本体 (mruby/c)
#
#   [PC / iPhone] --USB(UAC2 96kHz, configfs)--> [Pi Zero 2 W / PipeWire] --Bluetooth(LDAC)--> [イヤホン]
#
# このスクリプトは「いつ・何を繋ぐか」だけを決める。音声は PipeWire が運ぶ。
# sh / capture / write_file / quit は src/main.c で定義した C のメソッド。
#
# mruby/c は require も正規表現も無いので、文字列の切り出しはシェル側
# (grep / cut) に任せ、Ruby 側は結果が空かどうかだけを見る。

# LED タスク (led.rb) と共有する状態。0=接続待ち 1=再生中 2=異常
$led = 0

MAC_US = BT_MAC.tr(":", "_")          # bluez_output.AA_BB_... の形
CARD   = "bluez_card." + MAC_US

def log(msg)
  puts "[bridge] #{msg}"
end

# ---- PipeWire (pactl) --------------------------------------------------

def audio_ready?
  sh("pactl info >/dev/null 2>&1") == 0
end

# イヤホンの出力先 (sink) の名前。繋がっていなければ空文字列。
def bt_sink
  capture("pactl list short sinks 2>/dev/null | cut -f2 | grep -F -m1 'bluez_output.#{MAC_US}'")
end

# USB ガジェット側の入力 (source) の名前。まだ無ければ空文字列。
def usb_source
  capture("pactl list short sources 2>/dev/null | cut -f2 | grep -v '\\.monitor$' | grep -m1 '^alsa_input\\.'")
end

# いま使われているコーデック名 ("ldac" など)
def bt_codec
  capture("pactl list sinks 2>/dev/null | grep -F -A60 'bluez_output.#{MAC_US}' | grep -m1 'api.bluez5.codec' | cut -d'\"' -f2")
end

def bt_spec
  capture("pactl list sinks 2>/dev/null | grep -F -A8 'bluez_output.#{MAC_US}' | grep -m1 -i 'Sample Spec' | cut -d: -f2")
end

# ---- Bluetooth ---------------------------------------------------------

def bt_connect
  sh("timeout 20 bluetoothctl connect #{BT_MAC} >/dev/null 2>&1")
end

# switch-codec に渡す番号。PipeWire 1.4 の list-codecs は名前ではなく番号を返す
#   [{"name":"8","description":"LDAC"},{"name":"1","description":"SBC"},...]
# description を大文字小文字無視で WANT_CODEC と突き合わせて番号を取り出す
def codec_id
  capture("pactl send-message /card/#{CARD}/bluez list-codecs 2>/dev/null | tr '{' '\\n' | " +
          "grep -i '\"description\":\"#{WANT_CODEC}\"' | cut -d'\"' -f4")
end

def ensure_codec
  codec = bt_codec
  if codec != WANT_CODEC
    id = codec_id
    log "codec is '#{codec}', switching to #{WANT_CODEC} (id=#{id})"
    sh("pactl send-message /card/#{CARD}/bluez switch-codec #{id} >/dev/null 2>&1") unless id.empty?
    sleep 3
    codec = bt_codec
  end
  log "codec=#{codec} spec=#{bt_spec.strip}"
  if codec != WANT_CODEC
    log "WARNING: #{WANT_CODEC} で繋がっていない (イヤホン側の設定とマルチポイントを確認)"
  end
end

# ---- USB ガジェット ------------------------------------------------------

# USB ガジェットは起動時に ldac-gadget.service (scripts/gadget.sh) が「音声 + ネットワーク」で作る。
# 開発・保守の通信も USB で行うため、デーモンは USB を切り離さない (2026-12-07 に変更)。
def gadget_loaded?
  sh("test -e /sys/kernel/config/usb_gadget/ldac/UDC") == 0
end

def gadget_load
  return true if gadget_loaded?
  if sh("sudo -n /usr/local/sbin/ldac-gadget up >/dev/null 2>&1") != 0
    log "ERROR: USB ガジェットを作れない (ldac-gadget up)"
    return false
  end
  true
end

# ---- 直結 (USB 入力 → Bluetooth 出力) ---------------------------------------
# PipeWire では USB 入力とイヤホン出力が同じ時計 (driver) で動くので、間に速さを合わせる
# 部品をはさまず、ポート同士を pw-link で直接つなぐ。

$link_src  = ""
$link_sink = ""

def link_clear
  unless $link_src.empty?
    sh("pw-link -d #{$link_src}:capture_FL #{$link_sink}:playback_FL >/dev/null 2>&1")
    sh("pw-link -d #{$link_src}:capture_FR #{$link_sink}:playback_FR >/dev/null 2>&1")
  end
  $link_src = ""
  $link_sink = ""
end

# 2 本ともつながっていれば true
def link_ok?(src, sink)
  n = capture("pw-link -l 2>/dev/null | grep -A1 '^#{src}:capture_F[LR]$' | grep -c '#{sink}:playback_F[LR]'")
  n == "2"
end

def link_start(src, sink)
  sh("pw-link #{src}:capture_FL #{sink}:playback_FL >/dev/null 2>&1")
  sh("pw-link #{src}:capture_FR #{sink}:playback_FR >/dev/null 2>&1")
  $link_src = src
  $link_sink = sink
  link_ok?(src, sink)
end

# 再生中の見張り。PC 側のつなぎ直しなどで USB 入力が作り直されると直結が消えるので、
# 消えていたらつなぎ直す (2026-12-07 朝、これで音が出なくなった)
def keep_link
  src = usb_source
  sink = bt_sink
  return if src.empty? || sink.empty?
  return if link_ok?(src, sink)
  if link_start(src, sink)
    log "relinked: #{src} -> #{sink}"
  else
    log "ERROR: relink failed (#{src} -> #{sink})"
  end
end

# ---- 状態ごとの処理 --------------------------------------------------------

def wait_audio
  n = 0
  until audio_ready?
    n += 1
    if n > 30
      log "ERROR: PipeWire (pipewire-pulse) に繋がらない"
      quit 1
    end
    sleep 2
  end
end

# イヤホンが繋がるまで粘る
def wait_earphone
  $led = 0
  n = 0
  while bt_sink.empty?
    log "connecting to #{BT_MAC} ..." if n % 12 == 0
    bt_connect
    n += 1
    sleep RETRY_SEC if bt_sink.empty?
  end
  log "earphone connected: #{bt_sink}"
end

# 繋がった直後の準備。成功したら true
def start_stream
  sleep 2                      # プロファイルが落ち着くのを待つ
  ensure_codec
  sink = bt_sink
  return false if sink.empty?

  return false unless gadget_load

  src = usb_source
  n = 0
  while src.empty? && n < 20
    sleep 1
    n += 1
    src = usb_source
  end
  if src.empty?
    log "ERROR: USB ガジェットの入力が PipeWire に現れない"
    return false
  end

  unless link_start(src, sink)
    log "ERROR: 直結できない (#{src} -> #{sink})"
    return false
  end

  sh("pactl set-default-sink #{sink} >/dev/null 2>&1")
  log "streaming: #{src} -> #{sink}"
  true
end

def stop_stream
  link_clear
end

# ---- メインループ ----------------------------------------------------------

# イヤホンが本当に居なくなったか。PipeWire の再起動などで一瞬見えなくなるだけでは
# 切断と見なさない (USB を切ると PC 側の再生が止まるため)。LOST_CHECKS 回続けて居なければ切断。
LOST_CHECKS = 3

def earphone_gone?
  n = 0
  while n < LOST_CHECKS
    return false unless bt_sink.empty?
    n += 1
    sleep WATCH_SEC if n < LOST_CHECKS
  end
  true
end

log "start (mruby/c #{MRUBYC_VERSION}) target=#{BT_MAC}"
wait_audio
link_clear
# 起動時に USB は切らない。デーモンの再起動で PC 側の再生を止めないため。

while true
  wait_earphone

  if start_stream
    $led = 1
    until earphone_gone?
      keep_link
      sleep WATCH_SEC
    end
    log "earphone disconnected"
  else
    $led = 2
    sleep 10
  end

  stop_stream
  $led = 0

  if ON_DISCONNECT == :poweroff
    log "poweroff"
    sh("sudo -n poweroff")
    quit 0
  end
end
