/*
 * gapmon : 音声の途切れを数える軽い測定 (Pi の上で動かす)
 *
 *   parec --raw --format=s32le --rate=96000 --channels=2 -d <source> | gapmon <ラベル> <出力ファイル>
 *
 * 標準入力から s32le / 2ch を読み、左右それぞれで「0 が 48 サンプル (0.5ms) 以上続いた所」を
 * 途切れ (無音) として、チャンネル (L/R)・開始時刻 [秒]・長さ [サンプル] を出力ファイルに 1 行ずつ書く。
 * 最初の 9600 サンプル (0.1 秒) は数えない (録音開始時に入る無音は測定側の作り物のため)。
 * 10 秒ごとに、その 10 秒間のピークと受け取ったサンプル数も書く。
 *
 * Python 版 (longrun.sh の旧版) は Pi の CPU を 1 本あたり 60〜90% 使い、それ自体がノイズを
 * 生んだ。これは 1 サンプルあたり比較 1 回だけで済ませる。
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define RATE      96000
#define SKIP      9600
#define MIN_GAP   48
#define BLOCK     4096

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: %s <label> <outfile>\n", argv[0]);
        return 2;
    }
    FILE *out = fopen(argv[2], "w");
    if (!out) { perror(argv[2]); return 1; }
    setvbuf(out, NULL, _IOLBF, 0);

    static int32_t buf[BLOCK * 2];
    uint64_t n = 0;              /* 受け取ったサンプル数 (1 チャンネル分) */
    uint64_t run[2] = {0, 0};    /* いま続いている 0 の数 (L, R) */
    uint64_t gaps = 0;
    uint32_t peak = 0;
    uint64_t next_report = RATE * 10;
    const char ch[2] = {'L', 'R'};

    fprintf(out, "# %s start\n", argv[1]);
    size_t got;
    while ((got = fread(buf, sizeof(int32_t) * 2, BLOCK, stdin)) > 0) {
        for (size_t i = 0; i < got; i++) {
            n++;
            if (n <= SKIP) continue;
            for (int c = 0; c < 2; c++) {
                int32_t v = buf[i * 2 + c];
                if (v == 0) {
                    run[c]++;
                } else {
                    if (run[c] >= MIN_GAP) {
                        fprintf(out, "gap %.3f %llu %c\n", (double)(n - run[c]) / RATE,
                                (unsigned long long)run[c], ch[c]);
                        gaps++;
                    }
                    run[c] = 0;
                    uint32_t a = v < 0 ? (uint32_t)(-(int64_t)v) : (uint32_t)v;
                    if (a > peak) peak = a;
                }
            }
            if (n >= next_report) {
                fprintf(out, "tick %.0f peak %.3f\n", (double)n / RATE, peak / 2147483648.0);
                peak = 0;
                next_report += RATE * 10;
            }
        }
    }
    fprintf(out, "end %.1f gaps %llu\n", (double)n / RATE, (unsigned long long)gaps);
    fclose(out);
    return 0;
}
