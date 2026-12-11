# タスク B: 0.1 秒ごとに番号を出す (LED タスクの代わり)
n = 0
while true
  puts "B #{n}"
  n += 1
  sleep_ms 100
end
