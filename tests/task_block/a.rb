# タスク A: C の命令 (sh / capture) の中にとどまる
sleep_ms 1000
puts "A sh(sleep 5) start"
sh("sleep 5")
puts "A sh(sleep 5) end"
sleep_ms 1000
puts "A capture(sleep 3) start"
r = capture("sleep 3; echo done")
puts "A capture(sleep 3) end #{r}"
sleep_ms 1000
puts "A finish"
quit(0)
