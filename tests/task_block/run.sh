#!/bin/bash
# C の命令の実行中に、ほかの mruby/c タスクが止まるかを実機で確かめる。
#   ./tests/task_block/run.sh   (リポジトリの直下で。先に make を済ませておく)
# src/main.c と同じ C の命令を使い、タスク 1 = a.rb、タスク 2 = b.rb で動かす。
# 出力の各行に受け取った時刻を付け、B の番号の間隔が 0.3 秒を超えた所を「止まった」として出す。
set -eu
cd "$(dirname "$0")/../.."
T=build/task_block; mkdir -p $T
mrbc -Bbridge_bytecode -o $T/a_bc.c tests/task_block/a.rb
mrbc -Bled_bytecode    -o $T/b_bc.c tests/task_block/b.rb
CF="-O2 -Wall -DNDEBUG -Ivendor/mrubyc/src -Ivendor/mrubyc/hal/posix"
cc $CF -o $T/test src/main.c $T/a_bc.c $T/b_bc.c build/vm_*.o
$T/test | while IFS= read -r l; do echo "$EPOCHREALTIME $l"; done > $T/log.txt
awk '$2=="B"{ if (p && $1-p>0.3) printf "B が止まった: %.2f 秒 (B %d → B %d)\n", $1-p, n, $3; p=$1; n=$3 }
     $2=="A"{ print "        " $0 }' $T/log.txt
