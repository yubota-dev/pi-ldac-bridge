# ldac-bridge の設定。書き換えたら `make && make install` で反映する。
# (このファイルは bridge.rb と一緒に mrbc でバイトコードへコンパイルされる)

# イヤホンの Bluetooth アドレス (BT_MAC) は rb/local.rb に書く。
# rb/local.rb は git に入れない。rb/local.rb.example を写して作る。

# 使いたいコーデック。接続後にこれ以外で繋がっていたら切り替えを試みる。
WANT_CODEC = "ldac"

# イヤホンが切れたときの動作。
#   :reconnect … 直結を外して、イヤホンの再接続を待ち続ける (USB は切らない)
#   :poweroff  … Raspberry Pi をシャットダウンする (元記事と同じ動き)
ON_DISCONNECT = :reconnect

# 接続リトライの間隔 [秒] と、接続中の監視間隔 [秒]
RETRY_SEC = 5
WATCH_SEC = 3
