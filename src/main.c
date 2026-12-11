/*
 * ldac-bridge : USB オーディオ → Bluetooth(LDAC) ブリッジの制御デーモン
 *
 * 制御ロジックは mruby/c (rb/ 以下の .rb) で書いてある。この C ファイルは
 *   - mruby/c VM の起動
 *   - Ruby から Linux を触るための最小限のメソッド (sh / capture / write_file / quit)
 * だけを担当する。音声データそのものは PipeWire が運ぶので、ここは通らない。
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include "mrubyc.h"

/* mrbc が生成するバイトコード配列 (Makefile 参照) */
extern const uint8_t bridge_bytecode[];
extern const uint8_t led_bytecode[];

#if !defined(MRBC_MEMORY_SIZE)
#define MRBC_MEMORY_SIZE (1024 * 256)
#endif
static uint8_t memory_pool[MRBC_MEMORY_SIZE];

/* capture の最大取得バイト数。mruby/c の String は 64KB 未満なので小さく抑える */
#define CAPTURE_MAX 2047


/*
 * sh(cmd) -> Integer
 *   シェルでコマンドを実行し、終了コードを返す。起動に失敗したら -1。
 */
static void c_sh(mrbc_vm *vm, mrbc_value v[], int argc)
{
  if( argc != 1 || mrbc_type(v[1]) != MRBC_TT_STRING ) {
    SET_INT_RETURN(-1);
    return;
  }

  int st = system( mrbc_string_cstr(&v[1]) );
  int code = -1;
  if( st != -1 && WIFEXITED(st) ) code = WEXITSTATUS(st);

  SET_INT_RETURN(code);
}


/*
 * capture(cmd) -> String
 *   シェルでコマンドを実行し、標準出力を文字列で返す (末尾の空白・改行は除く)。
 *   失敗したら空文字列。
 */
static void c_capture(mrbc_vm *vm, mrbc_value v[], int argc)
{
  char buf[CAPTURE_MAX + 1];
  size_t len = 0;

  if( argc == 1 && mrbc_type(v[1]) == MRBC_TT_STRING ) {
    FILE *fp = popen( mrbc_string_cstr(&v[1]), "r" );
    if( fp ) {
      size_t n;
      while( len < CAPTURE_MAX &&
             (n = fread(buf + len, 1, CAPTURE_MAX - len, fp)) > 0 ) {
        len += n;
      }
      /* 読み残しを捨ててから閉じる (子プロセスを SIGPIPE で殺さないため) */
      char dust[256];
      while( fread(dust, 1, sizeof(dust), fp) > 0 ) {}
      pclose(fp);
    }
  }

  while( len > 0 && (buf[len-1] == '\n' || buf[len-1] == '\r' ||
                     buf[len-1] == ' '  || buf[len-1] == '\t') ) {
    len--;
  }

  mrbc_value ret = mrbc_string_new(vm, buf, (int)len);
  SET_RETURN(ret);
}


/*
 * write_file(path, str) -> true / false
 *   ファイルへ文字列を書き込む。sysfs (LED など) を叩くために使う。
 */
static void c_write_file(mrbc_vm *vm, mrbc_value v[], int argc)
{
  int ok = 0;

  if( argc == 2 && mrbc_type(v[1]) == MRBC_TT_STRING &&
                   mrbc_type(v[2]) == MRBC_TT_STRING ) {
    FILE *fp = fopen( mrbc_string_cstr(&v[1]), "w" );
    if( fp ) {
      int r = fputs( mrbc_string_cstr(&v[2]), fp );
      if( fclose(fp) == 0 && r >= 0 ) ok = 1;
    }
  }

  SET_BOOL_RETURN(ok);
}


/*
 * quit(code)
 *   プロセスを終了する。0 以外で抜けると systemd が再起動してくれる。
 */
static void c_quit(mrbc_vm *vm, mrbc_value v[], int argc)
{
  int code = 0;
  if( argc >= 1 && mrbc_type(v[1]) == MRBC_TT_INTEGER ) {
    code = (int)mrbc_integer(v[1]);
  }
  fflush(NULL);
  exit(code);
}


int main(void)
{
  mrbc_init(memory_pool, MRBC_MEMORY_SIZE);

  /* クラスを 0 にすると Object に定義され、Ruby のどこからでも呼べる */
  mrbc_define_method(0, 0, "sh",         c_sh);
  mrbc_define_method(0, 0, "capture",    c_capture);
  mrbc_define_method(0, 0, "write_file", c_write_file);
  mrbc_define_method(0, 0, "quit",       c_quit);

  /* タスク 1: ブリッジの状態機械 / タスク 2: 状態表示 LED */
  if( !mrbc_create_task(bridge_bytecode, NULL) ) return 1;
  if( !mrbc_create_task(led_bytecode, NULL) ) return 1;

  mrbc_run();
  return 0;
}
