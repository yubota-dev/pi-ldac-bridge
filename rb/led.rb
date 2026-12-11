# 状態表示 LED タスク (mruby/c)
#
# bridge.rb とは別タスクとして同じ VM 上で並行に動く。$led を見て
# 基板の緑 LED (ACT) の光り方を変える。画面の無い Pi の唯一の表示。
#
#   0 接続待ち … ゆっくり点滅
#   1 再生中   … 点灯
#   2 異常     … 速い点滅
#
# LED に書けない環境 (権限が無い等) では、何もせずにタスクを終える。

LED_DIR = "/sys/class/leds/ACT"

def led(on)
  write_file(LED_DIR + "/brightness", on ? "1" : "0")
end

write_file(LED_DIR + "/trigger", "none")

if led(false)
  while true
    case $led
    when 1
      led(true)
      sleep_ms 1000
    when 2
      led(true)
      sleep_ms 100
      led(false)
      sleep_ms 100
    else
      led(true)
      sleep_ms 500
      led(false)
      sleep_ms 500
    end
  end
else
  puts "[led] #{LED_DIR} に書けないので LED 表示は無効"
end
