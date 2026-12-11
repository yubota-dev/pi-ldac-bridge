"""設計書の図 (PNG) を作る。

使い方 (Windows):  python docs/diagrams/make_diagrams.py
  - SVG を埋め込んだ HTML を docs/diagrams/html/ に書き出し、
    Chrome (headless) で docs/img/*.png に撮る (2400x1350)。
"""
import html
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT_HTML = HERE / "html"
OUT_PNG = HERE.parent / "img"
W, H = 1200, 675

C = {
    "ink": "#1f2933", "sub": "#52606d", "line": "#3e4c59",
    "pc": "#eef1f4", "pi": "#f3f8f1", "pi_bd": "#5d8a4f",
    "audio": "#e6f0fb", "audio_bd": "#2f6db5",
    "ctrl": "#fdecec", "ctrl_bd": "#b8322f",
    "ext": "#fff7e6", "ext_bd": "#b7791f",
    "note": "#f7f7f7",
}


class Svg:
    def __init__(self, title, subtitle=""):
        self.p = []
        self.t(40, 42, title, 26, "bold", anchor="start")
        if subtitle:
            self.t(40, 70, subtitle, 15, color=C["sub"], anchor="start")

    def t(self, x, y, s, size=16, weight="normal", color=None, anchor="middle"):
        self.p.append(
            f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" '
            f'fill="{color or C["ink"]}" text-anchor="{anchor}">{html.escape(s)}</text>')

    def box(self, x, y, w, h, title, lines=(), fill="#fff", bd=None, r=10,
            tsize=17, lsize=14, dash=False, title_top=False):
        d = ' stroke-dasharray="6 4"' if dash else ""
        self.p.append(
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" '
            f'stroke="{bd or C["line"]}" stroke-width="2"{d}/>')
        cx = x + w / 2
        if title_top:
            self.t(x + 16, y + 28, title, tsize, "bold", anchor="start")
            yy = y + 52
            for ln in lines:
                self.t(x + 16, yy, ln, lsize, color=C["sub"], anchor="start")
                yy += lsize + 7
            return
        n = len(lines)
        total = tsize + n * (lsize + 7)
        yy = y + h / 2 - total / 2 + tsize - 2
        self.t(cx, yy, title, tsize, "bold")
        for ln in lines:
            yy += lsize + 7
            self.t(cx, yy, ln, lsize, color=C["sub"])

    def arrow(self, pts, label="", dash=False, width=2, color=None, lx=None, ly=None,
              lsize=13, lanchor="middle"):
        color = color or C["line"]
        d = ' stroke-dasharray="7 5"' if dash else ""
        mid = "m" + str(abs(hash((tuple(pts), color, width))) % 10**8)
        self.p.append(
            f'<defs><marker id="{mid}" markerWidth="10" markerHeight="10" refX="9" refY="5" '
            f'orient="auto" markerUnits="userSpaceOnUse"><path d="M0,0 L10,5 L0,10 z" fill="{color}"/></marker></defs>')
        ps = " ".join(f"{x},{y}" for x, y in pts)
        self.p.append(
            f'<polyline points="{ps}" fill="none" stroke="{color}" stroke-width="{width}"{d} '
            f'marker-end="url(#{mid})"/>')
        if label:
            if lx is None:
                (x1, y1), (x2, y2) = pts[0], pts[-1]
                lx, ly = (x1 + x2) / 2, (y1 + y2) / 2 - 8
            for i, s in enumerate(label.split("\n")):
                self.t(lx, ly + i * (lsize + 4), s, lsize, color=C["sub"], anchor=lanchor)

    def render(self):
        body = "\n".join(self.p)
        return (
            '<!DOCTYPE html><html><head><meta charset="utf-8"><style>'
            'html,body{margin:0;padding:0;background:#fff}'
            'svg{display:block;font-family:"Yu Gothic UI","Meiryo","Noto Sans JP",sans-serif}'
            f'</style></head><body><svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" '
            f'viewBox="0 0 {W} {H}">{body}</svg></body></html>')


def fig1():
    s = Svg("図1 全体構成：音声の道と、制御の道を分ける",
            "太い線が音声、点線が制御。mruby/c のデーモンは音声に触らず、つなぎ方だけを決める")
    s.box(30, 220, 190, 170, "PC / iPhone", ["再生ソフト", "出力先は", "「USB オーディオ」"], C["pc"])
    s.box(270, 95, 650, 540, "Raspberry Pi Zero 2 W", ["Raspberry Pi OS Lite 64-bit (Trixie)"],
          C["pi"], C["pi_bd"], title_top=True, tsize=18)
    s.box(295, 200, 180, 100, "USB ガジェット", ["音声 UAC2 96kHz/32bit", "＋ネットワーク NCM"], C["audio"], C["audio_bd"])
    s.box(510, 200, 180, 100, "PipeWire", ["入口と出口を直結", "96kHz のまま渡す"], C["audio"], C["audio_bd"])
    s.box(725, 200, 175, 100, "bluez5 (libspa)", ["LDAC hq / 96kHz", "ペースを決める側"], C["audio"], C["audio_bd"])
    s.box(295, 425, 605, 120, "ldac-bridge（mruby/c 制御デーモン）",
          ["イヤホン接続・コーデック確認・直結の作成と見張りを、状態に合わせて行う",
           "USB は切らない。音声データはこのプロセスを通らない"], C["ctrl"], C["ctrl_bd"])
    s.box(735, 575, 165, 44, "ACT LED", [], "#fff", C["ctrl_bd"], tsize=15)
    s.box(980, 220, 190, 170, "イヤホン", ["Bluetooth", "LDAC 対応"], C["pc"])
    s.arrow([(220, 250), (295, 250)], "USB", width=5, color=C["audio_bd"], ly=240)
    s.arrow([(475, 250), (510, 250)], width=5, color=C["audio_bd"])
    s.arrow([(690, 250), (725, 250)], width=5, color=C["audio_bd"])
    s.arrow([(900, 250), (980, 250)], "A2DP", width=5, color=C["audio_bd"], ly=240)
    s.arrow([(385, 425), (385, 300)], "ldac-gadget\n（無いときだけ）", dash=True, color=C["ctrl_bd"],
            lx=395, ly=350, lanchor="start")
    s.arrow([(600, 425), (600, 300)], "pw-link\npactl", dash=True, color=C["ctrl_bd"],
            lx=610, ly=350, lanchor="start")
    s.arrow([(812, 425), (812, 300)], "bluetoothctl\nswitch-codec", dash=True, color=C["ctrl_bd"],
            lx=822, ly=350, lanchor="start")
    s.arrow([(817, 545), (817, 575)], dash=True, color=C["ctrl_bd"])
    s.t(40, 655, "入口から出口まで 96kHz で統一。実測（2026-12-07）：電波への送信 1,026kbps、取りこぼし 0。Wi-Fi は止め、保守は USB（169.254.77.2）", 13, color=C["sub"], anchor="start")
    return s


def fig2():
    s = Svg("図2 コンポーネント構成：C は「窓口」だけ、判断は Ruby",
            "1 つのプロセスの中で、mruby/c の VM がタスクを 2 本並べて動かす")
    s.box(30, 95, 620, 545, "ldac-bridge プロセス", [], "#fff", C["line"], title_top=True)
    s.box(55, 140, 570, 95, "C ホスト（src/main.c, 約 130 行）",
          ["mrbc_init：256KB のメモリプールで VM を起動",
           "C メソッドを 4 つ登録：sh / capture / write_file / quit",
           ], C["pc"], title_top=True, lsize=14)
    s.box(55, 260, 570, 360, "mruby/c VM（release3.4）", [], C["ctrl"], C["ctrl_bd"], title_top=True)
    s.box(80, 305, 380, 165, "タスク 1：bridge.rb（＋config.rb）",
          ["状態機械：イヤホン待ち → 準備", "　　　　　→ 再生 → 後片付け",
           "外の状態は、コマンドの結果が空かで判断",
           "（正規表現が無いので切り出しは grep/cut）"],
          "#fff", C["ctrl_bd"], title_top=True, lsize=13)
    s.box(80, 505, 380, 95, "タスク 2：led.rb",
          ["$led を見て ACT LED を点滅させる",
           "0 ゆっくり点滅 / 1 点灯 / 2 速い点滅"],
          "#fff", C["ctrl_bd"], title_top=True, lsize=13)
    s.box(485, 460, 125, 50, "$led", ["グローバル変数"], "#fff", C["ctrl_bd"], tsize=15, lsize=12)
    s.arrow([(460, 440), (530, 460)], "書く", lx=515, ly=440)
    s.arrow([(530, 510), (460, 545)], "読む", lx=520, ly=548)
    ext = [("pactl", "PipeWire の確認・コーデック切り替え"), ("pw-link", "USB 入力とイヤホン出力の直結"),
           ("bluetoothctl", "イヤホンの接続"), ("sudo ldac-gadget up", "USB ガジェットが無いときだけ作る"),
           ("/sys/class/leds/ACT", "LED")]
    for i, (a, b) in enumerate(ext):
        y = 120 + i * 105
        s.box(830, y, 340, 80, a, [b], C["ext"], C["ext_bd"], tsize=16, lsize=13)
    for i in range(4):
        s.arrow([(460, 320 + i * 27), (830, 160 + i * 105)], color=C["ext_bd"])
    s.t(745, 250, "sh / capture", 15, "bold", color=C["ext_bd"])
    s.arrow([(460, 565), (830, 580)], color=C["ext_bd"])
    s.t(745, 600, "write_file", 15, "bold", color=C["ext_bd"])
    return s


def fig3():
    s = Svg("図3 状態遷移：bridge.rb のメインループ",
            "カッコ内はメソッド名。LED の光り方は状態ごとに $led で切り替わる")
    bw, bh = 230, 105
    cols = [40, 345, 650, 935]
    r1, r2 = 140, 420

    def st(c, y, t, ls, fill="#fff", bd=C["ctrl_bd"]):
        s.box(cols[c], y, bw, bh, t, ls, fill, bd, tsize=17, lsize=13)

    st(0, r1, "PipeWire 待ち", ["(wait_audio)", "pactl info が通るまで"])
    st(1, r1, "イヤホン待ち", ["(wait_earphone)", "5 秒ごとに connect", "LED：ゆっくり点滅"])
    st(2, r1, "準備", ["(start_stream)", "LDAC 確認 → USB 入力を待つ", "→ 直結（pw-link）"])
    st(3, 280, "異常", ["10 秒待つ", "LED：速い点滅"], C["ctrl"])
    st(2, r2, "再生中", ["3 秒ごとに直結を見張り", "消えていればつなぎ直す", "LED：点灯"], C["audio"], C["audio_bd"])
    st(1, r2, "後片付け", ["(stop_stream)", "直結を外す", "USB は切らない"])
    st(0, r2, "電源オフ", ["sudo poweroff", "（設定したときだけ）"], C["pc"], C["line"])
    s.p.append(f'<circle cx="155" cy="105" r="9" fill="{C["ink"]}"/>')
    s.arrow([(155, 114), (155, r1)])
    s.t(185, 112, "起動", 13, color=C["sub"], anchor="start")
    s.arrow([(270, r1 + 52), (345, r1 + 52)], "通った", lx=307, ly=r1 + 42)
    s.arrow([(575, r1 + 52), (650, r1 + 52)], "現れた", lx=612, ly=r1 + 42)
    s.t(612, r1 + 85, "bluez_output", 11, color=C["sub"])
    s.arrow([(765, r1 + bh), (765, r2)], "成功", lx=775, ly=330, lanchor="start")
    s.arrow([(880, r1 + 52), (1050, r1 + 52), (1050, 280)], "失敗", lx=960, ly=r1 + 42)
    s.arrow([(650, r2 + 52), (575, r2 + 52)], "イヤホン切断", lx=612, ly=r2 - 8)
    s.arrow([(1050, 385), (1050, 600), (460, 600), (460, r2 + bh)], "10 秒後", lx=760, ly=592)
    s.arrow([(420, r2), (420, r1 + bh)], "ON_DISCONNECT\n= :reconnect", lx=430, ly=320, lanchor="start")
    s.arrow([(345, r2 + 52), (270, r2 + 52)], ":poweroff", lx=307, ly=r2 + 42)
    s.t(40, 290, "60 秒つながらなければ quit 1", 13, color=C["sub"], anchor="start")
    s.t(40, 310, "→ systemd が再起動", 13, color=C["sub"], anchor="start")
    return s


def fig4():
    s = Svg("図4 再生開始のシーケンス（start_stream）",
            "イヤホンがつながってから、PC の音がイヤホンに届くまで")
    lanes = [("bridge.rb", 110), ("PC / iPhone", 345), ("カーネル (configfs)", 590),
             ("PipeWire (pactl)", 840), ("BlueZ / イヤホン", 1085)]
    for name, x in lanes:
        s.box(x - 95, 90, 190, 44, name, [], C["ctrl"] if x == 110 else "#fff",
              C["ctrl_bd"] if x == 110 else C["line"], tsize=15)
        s.p.append(f'<line x1="{x}" y1="134" x2="{x}" y2="640" stroke="#9aa5b1" stroke-width="1.5" stroke-dasharray="4 4"/>')
    X = dict((n, x) for n, x in lanes)
    b, pc, k, p, z = (X[n] for n, _ in lanes)
    msgs = [
        (b, p, 170, "① コーデックを確認（list sinks）"),
        (b, p, 215, "② ldac でなければ list-codecs で番号を引き switch-codec"),
        (p, z, 245, "コーデック再交渉"),
        (b, k, 290, "③ USB ガジェットを確認（無ければ ldac-gadget up）"),
        (k, pc, 335, "起動時から USB 接続済み（抜き挿ししない）"),
        (b, p, 395, "④ USB 入力が現れるまで待つ（最大 20 秒）"),
        (b, p, 445, "⑤ pw-link で直結（FL・FR の 2 本）"),
        (b, p, 495, "⑥ set-default-sink（イヤホン）"),
    ]
    for x1, x2, y, lab in msgs:
        s.arrow([(x1, y), (x2 - (8 if x2 > x1 else -8), y)], lab, lx=(x1 + x2) / 2, ly=y - 7)
    y = 570
    s.arrow([(pc, y), (k - 8, y)], width=5, color=C["audio_bd"])
    s.arrow([(k, y), (p - 8, y)], width=5, color=C["audio_bd"])
    s.arrow([(p, y), (z - 8, y)], width=5, color=C["audio_bd"])
    s.t(715, y - 14, "音声：PC → USB → PipeWire → LDAC（bridge.rb は通らない）", 14, "bold", color=C["audio_bd"])
    s.p.append(f'<rect x="40" y="590" width="400" height="44" rx="6" fill="{C["note"]}" stroke="#cbd2d9"/>')
    s.t(52, 617, "①〜⑥はすべて sh / capture でコマンドを呼ぶだけ", 13, color=C["sub"], anchor="start")
    return s


def fig5():
    s = Svg("図5 ビルド構成：mrbc と VM の版をそろえる",
            "Ruby はバイトコードの C 配列になって、実行ファイルに埋め込まれる")
    s.box(40, 100, 220, 150, "rb/", ["config.rb（設定値）", "bridge.rb（状態機械）", "led.rb（LED）"], C["ctrl"], C["ctrl_bd"])
    s.box(330, 120, 200, 110, "mrbc", ["apt の mruby 3.3.0", "（Debian Trixie）"], C["ext"], C["ext_bd"])
    s.box(600, 100, 240, 150, "build/", ["bridge_bc.c / led_bc.c", "RITE0300 の", "バイトコード配列"], "#fff")
    s.box(600, 270, 240, 85, "src/main.c", ["VM 起動と C メソッド 4 つ"], C["pc"])
    s.box(600, 375, 240, 130, "vendor/mrubyc", ["mruby/c release3.4", "VM 本体 + hal/posix", "（make が clone）"], C["ext"], C["ext_bd"])
    s.box(920, 140, 240, 320, "gcc", ["↓", "ldac-bridge", "（1 つの実行ファイル）", "~/.local/bin に配置"], C["ctrl"], C["ctrl_bd"])
    s.box(920, 490, 240, 50, "systemd --user", [], C["pc"], tsize=15)
    s.t(1040, 560, "ldac-bridge.service（異常終了なら再起動）", 12, color=C["sub"])
    s.arrow([(260, 175), (330, 175)])
    s.arrow([(530, 175), (600, 175)])
    s.arrow([(840, 175), (920, 175)])
    s.arrow([(840, 312), (920, 312)])
    s.arrow([(840, 440), (920, 440)])
    s.arrow([(1040, 460), (1040, 490)])
    s.p.append(f'<rect x="40" y="560" width="800" height="80" rx="8" fill="#fffbea" stroke="{C["ext_bd"]}"/>')
    s.t(58, 590, "版の落とし穴：mruby/c 4.0 は RITE0400 を読む。apt の mrbc 3.3 は RITE0300 を出す。", 15, "bold", anchor="start")
    s.t(58, 618, "組み合わせると起動時に「Bytecode version mismatch」。そこで mruby/c は release3.4 に固定した。", 14, color=C["sub"], anchor="start")
    return s


def fig6():
    s = Svg("図6 PipeWire の中：音のペースは Bluetooth の出口が決める",
            "driver が 1,024 サンプル（96kHz で約 10.7ms）ごとに処理を起こし、follower がその分を渡す")
    s.box(30, 110, 230, 150, "alsa_input（USB）", ["S32LE / 96kHz", "follower（従う側）", "priority.driver = 100", "headroom = 4096"],
          C["audio"], C["audio_bd"], lsize=13)
    s.box(330, 110, 250, 150, "直結（pw-link）", ["capture_FL → playback_FL", "capture_FR → playback_FR", "中継なし・変換なし"],
          C["audio"], C["audio_bd"], lsize=13)
    s.box(650, 110, 250, 150, "bluez_output（LDAC）", ["F32LE / 96kHz / hq", "driver（ペースを決める）", "1,024 サンプルごと", "≒ 10.7ms"],
          C["ctrl"], C["ctrl_bd"], lsize=13)
    s.box(970, 110, 200, 150, "hci0 → イヤホン", ["UART 300 万ボー", "実測 1,026kbps", "Wi-Fi は停止"], C["pc"], lsize=13)
    s.arrow([(260, 185), (330, 185)], width=5, color=C["audio_bd"])
    s.arrow([(580, 185), (650, 185)], width=5, color=C["audio_bd"])
    s.arrow([(900, 185), (970, 185)], width=5, color=C["audio_bd"])
    s.arrow([(775, 260), (775, 300), (145, 300), (145, 262)], "10.7ms ごとに「次の 1,024 サンプルを出せ」", dash=True,
            color=C["ctrl_bd"], lx=460, ly=292)
    s.t(40, 360, "実機で確かめた組み合わせ（入口・全体・出口の速さと、driver の役）", 17, "bold", anchor="start")
    rows = [
        ("USB 96k / 全体 48k / BT 48k、driver=USB", "USB を 2 倍速で読み、音の 50% が無音", "NG"),
        ("USB 96k / 全体 96k / BT 48k、driver=USB", "BT へ送る量が 28% しかない", "NG"),
        ("すべて 96k、driver=USB", "PipeWire 上は再生中なのに、電波への送信量 0kbps", "NG"),
        ("すべて 96k、driver=Bluetooth、中継あり", "中継（module-loopback）の中が 48kHz、音の伸び縮みが入る", "NG"),
        ("すべて 96k、driver=Bluetooth、直結", "送信 1,026kbps、取りこぼし 0（2026-12-07）", "採用"),
    ]
    y = 378
    for a, b, v in rows:
        ok = v == "採用"
        s.p.append(f'<rect x="40" y="{y}" width="1120" height="48" rx="6" fill="{"#eef6ea" if ok else "#fbefef"}" '
                   f'stroke="{C["pi_bd"] if ok else C["ctrl_bd"]}"/>')
        s.t(56, y + 30, a, 14, "bold", anchor="start")
        s.t(500, y + 30, b, 14, color=C["sub"], anchor="start")
        s.t(1120, y + 30, v, 15, "bold", color=C["pi_bd"] if ok else C["ctrl_bd"])
        y += 56
    return s


def find_chrome():
    for c in [r"C:\Program Files\Google\Chrome\Application\chrome.exe",
              r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
              shutil.which("chrome"), shutil.which("google-chrome"), shutil.which("chromium")]:
        if c and Path(c).exists():
            return c
    sys.exit("Chrome / Edge が見つからない")


def main():
    OUT_HTML.mkdir(parents=True, exist_ok=True)
    OUT_PNG.mkdir(parents=True, exist_ok=True)
    chrome = find_chrome()
    figs = {"fig1_overview": fig1, "fig2_components": fig2, "fig3_states": fig3,
            "fig4_sequence": fig4, "fig5_build": fig5, "fig6_pipewire_graph": fig6}
    only = set(sys.argv[1:])
    for name, fn in figs.items():
        if only and name not in only:
            continue
        h = OUT_HTML / f"{name}.html"
        h.write_text(fn().render(), encoding="utf-8")
        png = OUT_PNG / f"{name}.png"
        subprocess.run([chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                        f"--window-size={W},{H}", "--force-device-scale-factor=2",
                        f"--screenshot={png}", h.as_uri()],
                       check=True, capture_output=True, timeout=60)
        print(png, png.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
