# ldac-bridge : Raspberry Pi 上でビルドする (sudo apt install build-essential git mruby)
#
#   make            … mruby/c を取得して build/ldac-bridge を作る
#   make install    … ~/.local/bin へ入れてサービスを再起動する
#   make clean
#
# mruby/c は release3.4 に固定している。Raspberry Pi OS (Trixie) の apt で入る
# mrbc は mruby 3.3 系で、出力するバイトコードは RITE0300。mruby/c 4.0 は
# RITE0400 しか読めないので、4.0 に上げると「Bytecode version mismatch」になる。

MRUBYC_TAG ?= release3.4
MRUBYC_URL ?= https://github.com/mrubyc/mrubyc.git
MRUBYC_DIR  = vendor/mrubyc
MRBC       ?= mrbc

CC      ?= cc
CFLAGS  += -O2 -Wall -DNDEBUG -I$(MRUBYC_DIR)/src -I$(MRUBYC_DIR)/hal/posix
BUILD    = build
TARGET   = $(BUILD)/ldac-bridge
BINDIR  ?= $(HOME)/.local/bin

VM_SRCS  = alloc.c c_array.c c_hash.c c_math.c c_numeric.c c_object.c c_proc.c \
           c_range.c c_string.c class.c console.c error.c global.c keyvalue.c \
           load.c mrblib.c rrt0.c symbol.c value.c vm.c
VM_OBJS  = $(addprefix $(BUILD)/vm_, $(VM_SRCS:.c=.o)) $(BUILD)/vm_hal.o
APP_OBJS = $(BUILD)/main.o $(BUILD)/bridge_bc.o $(BUILD)/led_bc.o

.PHONY: all install clean distclean
all: $(TARGET)

$(MRUBYC_DIR)/src/mrubyc.h:
	git clone --depth 1 -b $(MRUBYC_TAG) $(MRUBYC_URL) $(MRUBYC_DIR)

$(BUILD):
	mkdir -p $(BUILD)

# Ruby → バイトコード (C の配列として出力)
$(BUILD)/bridge_bc.c: rb/config.rb rb/local.rb rb/bridge.rb | $(BUILD)
	$(MRBC) -Bbridge_bytecode -o $@ rb/config.rb rb/local.rb rb/bridge.rb

# 実機ごとの設定 (イヤホンの MAC アドレス)。git に入れないので、無ければ止める
rb/local.rb:
	@echo "rb/local.rb がありません。cp rb/local.rb.example rb/local.rb として BT_MAC を書いてください"; exit 1

$(BUILD)/led_bc.c: rb/led.rb | $(BUILD)
	$(MRBC) -Bled_bytecode -o $@ rb/led.rb

$(BUILD)/%_bc.o: $(BUILD)/%_bc.c
	$(CC) -c $(CFLAGS) -o $@ $<

$(BUILD)/main.o: src/main.c $(MRUBYC_DIR)/src/mrubyc.h | $(BUILD)
	$(CC) -c $(CFLAGS) -o $@ $<

$(BUILD)/vm_hal.o: $(MRUBYC_DIR)/src/mrubyc.h | $(BUILD)
	$(CC) -c $(CFLAGS) -o $@ $(MRUBYC_DIR)/hal/posix/hal.c

$(BUILD)/vm_%.o: $(MRUBYC_DIR)/src/mrubyc.h | $(BUILD)
	$(CC) -c $(CFLAGS) -o $@ $(MRUBYC_DIR)/src/$*.c

$(TARGET): $(APP_OBJS) $(VM_OBJS)
	$(CC) -o $@ $^

install: $(TARGET)
	install -D -m 755 $(TARGET) $(BINDIR)/ldac-bridge
	-systemctl --user restart ldac-bridge.service

clean:
	rm -rf $(BUILD)

distclean: clean
	rm -rf vendor
