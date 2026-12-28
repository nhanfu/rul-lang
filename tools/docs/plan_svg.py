#!/usr/bin/env python3
"""tools/docs/plan_svg.py: draws the plan diagrams (milestones, activity, legend) as SVG into doc/assets/plan/.
The data is in this file; change it here and run: python3 -I tools/docs/plan_svg.py"""
import os, sys
from xml.sax.saxutils import escape

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "doc", "assets", "plan")
FONT = "-apple-system, 'Segoe UI', Helvetica, Arial, sans-serif"
CW = 7.4          # width of one character at 13 px, a little more than the average
KIND = {          # fill, stroke
    "one":   ("#fef3c7", "#d97706"),
    "multi": ("#dcfce7", "#16a34a"),
    "alone": ("#fee2e2", "#dc2626"),
    "owner": ("#f1f5f9", "#64748b"),
}
INK, SOFT, RAIL = "#1f2937", "#4b5563", "#cbd5e1"

def wrap(text, width):
    n = max(8, int((width - 20) / CW))
    out, cur = [], ""
    for w in text.split():
        if cur and len(cur) + 1 + len(w) > n:
            out.append(cur); cur = w
        else:
            cur = (cur + " " + w).strip()
    if cur: out.append(cur)
    return out

def head(w, h):
    return [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" font-family="{FONT}">',
            f'<rect width="{w}" height="{h}" fill="#ffffff"/>',
            '<defs><marker id="ar" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
            f'<path d="M0,0 L10,5 L0,10 z" fill="{SOFT}"/></marker></defs>']

def box_size(text, sub, width):
    lines = wrap(text, width)
    return lines, 16 + 18 * len(lines) + (16 if sub else 0)

def box(x, y, w, text, sub, kind, h=None):
    fill, stroke = KIND[kind]
    lines, bh = box_size(text, sub, w)
    h = h or bh
    s = [f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{fill}" stroke="{stroke}" stroke-width="1.5"/>']
    ty = y + (h - (bh - 16)) / 2 + 13
    for i, ln in enumerate(lines):
        s.append(f'<text x="{x + w / 2}" y="{ty + 18 * i}" font-size="13" fill="{INK}" text-anchor="middle">{escape(ln)}</text>')
    if sub:
        s.append(f'<text x="{x + w / 2}" y="{ty + 18 * len(lines) + 1}" font-size="11.5" fill="{stroke}" font-weight="600" text-anchor="middle">{escape(sub)}</text>')
    return s, h

def milestones(name, data, width=1000):
    """data: list of (label, title, [(text, sub, kind)])"""
    left, gap, top = 96, 12, 24
    body, y = [], top
    rows = []
    for label, title, items in data:
        y0 = y
        y += 30                      # title line
        x, rowh, chips = left, 0, []
        for text, sub, kind in items:
            longest = max(len(text), len(sub or "") * 0.9)
            w = min(300, max(150, int(longest * CW) + 28))
            lines, h = box_size(text, sub, w)
            if x + w > width - 20:
                y += rowh + gap; x, rowh = left, 0
            chips.append((x, y, w, text, sub, kind))
            x += w + gap; rowh = max(rowh, h)
        # same height for the boxes of one row
        byrow = {}
        for c in chips: byrow.setdefault(c[1], []).append(c)
        for ry, cs in byrow.items():
            hh = max(box_size(c[3], c[4], c[2])[1] for c in cs)
            for c in cs: body += box(*c, h=hh)[0]
        y += rowh
        rows.append((y0, title, label, y))
        y += 26
    h = y + 4
    s = head(width, h)
    cx = 44
    s.append(f'<line x1="{cx}" y1="{rows[0][0] + 12}" x2="{cx}" y2="{rows[-1][0] + 12}" stroke="{RAIL}" stroke-width="4"/>')
    for i, (y0, title, label, y1) in enumerate(rows):
        s.append(f'<rect x="{left - 12}" y="{y0 - 8}" width="{width - left - 8}" height="{y1 - y0 + 18}" rx="10" fill="#f8fafc" stroke="#e2e8f0"/>')
        s.append(f'<circle cx="{cx}" cy="{y0 + 12}" r="17" fill="#1e3a8a"/>')
        s.append(f'<text x="{cx}" y="{y0 + 17}" font-size="12" font-weight="700" fill="#ffffff" text-anchor="middle">{escape(label)}</text>')
        s.append(f'<text x="{left}" y="{y0 + 16}" font-size="15" font-weight="700" fill="#1e3a8a">{escape(title)}</text>')
    s += body
    s.append('</svg>')
    write(name, s)

def activity(name, steps, width=1000):
    """steps: ('box', text, sub, kind) or ('par', [(text, sub, kind)], fork_label).
    Two 'par' steps in a row share one bar: the join of the first is the fork of the second."""
    cx, gap = width / 2, 14
    s, y = [], 20
    s.append(f'<circle cx="{cx}" cy="{y + 9}" r="9" fill="{INK}"/>'); prev = y + 18; y += 18
    def arrow(x1, y1, x2, y2):
        s.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{SOFT}" stroke-width="1.6" marker-end="url(#ar)"/>')
    def bar(yb, x0, x1, label):
        s.append(f'<rect x="{x0}" y="{yb}" width="{x1 - x0}" height="7" rx="3" fill="{INK}"/>')
        if label:
            s.append(f'<text x="{x0}" y="{yb - 6}" font-size="12" fill="{SOFT}">{escape(label)}</text>')
    open_bar = None          # (y, x0, x1) of a join bar that the next 'par' may reuse as its fork
    for st in steps:
        if st[0] == "box":
            _, text, sub, kind = st
            w = 380
            if open_bar:
                yb, b0, b1 = open_bar; bar(yb, b0, b1, None); open_bar = None
            y += 30; arrow(cx, prev, cx, y - 2)
            b, h = box(cx - w / 2, y, w, text, sub, kind)
            s += b; prev = y + h; y += h
        else:
            _, items, label = st
            n = len(items)
            w = min(300, (width - 40 - gap * (n - 1)) / n)
            total = n * w + gap * (n - 1)
            x0 = cx - total / 2
            if open_bar:
                yb, b0, b1 = open_bar; open_bar = None
                b0, b1 = min(b0, x0 - 10), max(b1, x0 + total + 10)
                bar(yb, b0, b1, label)
                fy = yb + 7
            else:
                y += 46; arrow(cx, prev, cx, y - 2); bar(y, x0 - 10, x0 + total + 10, label); fy = y + 7; y += 7
            y += 30
            hh = max(box_size(t, sb, w)[1] for t, sb, k in items)
            for i, (t, sb, k) in enumerate(items):
                bx = x0 + i * (w + gap)
                arrow(bx + w / 2, fy, bx + w / 2, y - 2)
                s += box(bx, y, w, t, sb, k, h=hh)[0]
            y += hh + 30
            for i in range(n):
                bx = x0 + i * (w + gap)
                arrow(bx + w / 2, y - 30, bx + w / 2, y - 2)
            open_bar = (y, x0 - 10, x0 + total + 10)
            prev = y + 7; y += 7
    if open_bar:
        yb, b0, b1 = open_bar; bar(yb, b0, b1, None)
    y += 28; arrow(cx, prev, cx, y - 2)
    s.append(f'<circle cx="{cx}" cy="{y + 10}" r="10" fill="#ffffff" stroke="{INK}" stroke-width="2"/>')
    s.append(f'<circle cx="{cx}" cy="{y + 10}" r="6" fill="{INK}"/>')
    h = y + 32
    write(name, head(width, h) + s + ['</svg>'])

def legend(name, items, bar_text, width=1000):
    s, x, y = [], 20, 20
    for text, kind in items:
        fill, stroke = KIND[kind]
        w = int(len(text) * CW) + 52
        s.append(f'<rect x="{x}" y="{y}" width="30" height="20" rx="5" fill="{fill}" stroke="{stroke}" stroke-width="1.5"/>')
        s.append(f'<text x="{x + 40}" y="{y + 15}" font-size="13" fill="{INK}">{escape(text)}</text>')
        x += w + 18
    y2 = y + 40
    s.append(f'<rect x="20" y="{y2 + 6}" width="30" height="7" rx="3" fill="{INK}"/>')
    s.append(f'<text x="60" y="{y2 + 15}" font-size="13" fill="{INK}">{escape(bar_text)}</text>')
    w = max(x, 60 + int(len(bar_text) * CW)) + 10
    write(name, head(w, y2 + 34) + s + ['</svg>'])

def write(name, lines):
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

# ---------------------------------------------------------------- master plan (English)
legend("legend-en.svg",
       [("1 agent, in sequence", "one"), ("several agents in parallel", "multi"),
        ("1 agent, all other work stops", "alone"), ("the owner", "owner")],
       "black bar in the activity diagram: fork (the lanes below start together) or join (waits for all lanes above)")

milestones("master-milestones.svg", [
    ("M0", "Review and merges", [("review this plan, merge the waiting branches", None, "owner"), ("Zig oracle port", None, "one")]),
    ("M1", "One name: arena", [("N7 rename R1 to R4", None, "alone")]),
    ("M2", "Compiler measured and proved, try", [
        ("Chore B1 to B3, N5 try, mem", "front end queue", "one"), ("Chore gates, CI, docs, library", "4 agents", "multi"), ("N3 A measuring", None, "one"),
        ("N3 B3 proof of each compiler tool", "up to 4 agents", "multi"), ("N5 Q9c library results", "3 agents", "multi")]),
    ("M3", "Site and rux-anything v0", [
        ("N2 skill, bridges", None, "one"), ("N1 wasm fixes and browser host", "2 agents", "multi"),
        ("N7 ArrowIPC", "2 agents", "multi"), ("publish the site", None, "owner")]),
    ("M4", "Fast code", [
        ("N3 C2 register allocation in x64", None, "one"), ("N7 lanes i64, i32, f32 in x64", None, "one"),
        ("N2 buffer parameters", None, "one"), ("aarch64 and wasm: registers and lanes", "2 agents", "multi")]),
    ("M5", "First GPU results, ArrowIPC compute", [
        ("N8 WGSL backend", None, "one"), ("N7 ArrowIPC on lanes", None, "one"),
        ("N8 layout and simulator", "2 agents", "multi")]),
    ("M6", "Speed shown on real code", [
        ("N4 zlib pilot", None, "one"), ("N4 sqlite units", "about half the cores", "multi"),
        ("N6 CRC, then xxhash, lz4, zlib", "3 agents", "multi"), ("N4 C/C++ libraries", "several agents each", "multi")]),
    ("M7", "Every accelerator", [
        ("N8 number types and matrix opcodes", "front end queue", "one"),
        ("N8 SPIR-V, PTX, MSL, StableHLO, AMDGCN", "1 agent per backend", "multi"),
        ("showcase kernels", "1 agent per kernel", "multi"), ("rent GPUs and TPUs", None, "owner")]),
])

activity("master-activity.svg", [
    ("box", "Zig oracle port (running)", None, "one"),
    ("box", "Owner reviews and merges", None, "owner"),
    ("box", "N7 rename to arena", None, "alone"),
    ("par", [("Chore bugs, then N5 try, mem", "front end queue", "one"), ("Chore gates, CI, docs", "4 agents", "multi"), ("N3 measuring", None, "one"),
             ("N2 rux-anything skill", None, "one"), ("N3 compiler proof", "up to 4 agents", "multi"),
             ("N1 wasm fixes and site", "2 agents", "multi"), ("N7 ArrowIPC, ISA design", "3 agents", "multi")], "fork"),
    ("par", [("N3 register allocation, N7 lanes", "x64: 1 agent, then 2", "one"),
             ("N2 buffer parameters, zlib pilot", None, "one"),
             ("N8 GPU groundwork and WGSL", "2 agents, then 1", "multi"),
             ("N5 library results", "3 agents", "multi")], "join, fork"),
    ("par", [("N4 sqlite and C/C++ libraries", "many agents", "multi"),
             ("N6 Linux functions", "up to 3 agents", "multi"),
             ("N8 accelerator backends, types, matrix opcodes", "1 agent per backend", "multi")], "join, fork"),
])

# ---------------------------------------------------------------- gpu.md (Vietnamese)
legend("legend-vi.svg",
       [("1 agent, tuần tự", "one"), ("nhiều agent song song", "multi"),
        ("1 agent, mọi việc khác dừng", "alone"), ("chủ dự án", "owner")],
       "thanh đen trong biểu đồ activity: tách (các làn bắt đầu cùng lúc) hoặc gộp (chờ đủ các làn)")

milestones("gpu-milestones.svg", [
    ("G0", "G-M0 Điều kiện", [("đổi tên arena (N7)", None, "alone"), ("lane f32 (N7 V1), try (N5)", None, "one")]),
    ("G1", "G-M1 Chạy trên bộ giả lập", [("G0 layout chung, G1 capability Gpu và bộ giả lập", "2 agent", "multi"),
                                        ("G1b cú pháp on gpu", None, "one")]),
    ("G2", "G-M2 GPU thật đầu tiên", [("G2 WGSL, host wgpu-native", None, "one"), ("G2w WebGPU trên web", None, "one"),
                                     ("máy có GPU để chạy gate", None, "owner")]),
    ("G3", "G-M3 Bộ nhớ workgroup và rào", [("G4 luật rào và ghi không chồng", None, "one")]),
    ("G4", "G-M4 Lớp giữa dùng chung", [("G6 tầng kernel và tầng mảng", None, "one")]),
    ("G5", "G-M5 Kiểu số và phép ma trận", [("G12 bf16, fp8, i4, tf32", None, "one"), ("G13 opcode ma trận", None, "one")]),
    ("G6", "G-M6 Đủ các backend", [("G7 đến G11: SPIR-V, PTX, MSL, StableHLO, AMDGCN", "1 agent mỗi backend", "multi"),
                                  ("thuê GPU, TPU trên cloud", None, "owner")]),
    ("G7", "G-M7 Kernel trình diễn", [("GEMM, FlashAttention, Marlin, ggml", "1 agent mỗi kernel", "multi")]),
])

activity("gpu-activity.svg", [
    ("box", "Điều kiện: N7 đổi tên arena, lane f32, try", None, "alone"),
    ("par", [("G0 layout struct chung", None, "multi"), ("G1 capability Gpu, bộ giả lập trên CPU", None, "multi")], "tách"),
    ("box", "G1b cú pháp on gpu, gpu kernel fn", None, "one"),
    ("box", "G2 backend WGSL, host wgpu-native", None, "one"),
    ("par", [("G2w host WebGPU, demo trên trang N1", None, "multi"), ("G4 bộ nhớ workgroup, rào, luật chứng minh", None, "multi"),
             ("G6 lớp giữa dùng chung", None, "multi")], "tách"),
    ("box", "G12 kiểu số bf16, fp8, i4, tf32", None, "one"),
    ("box", "G13 phép ma trận trong ISA", None, "one"),
    ("par", [("G7 SPIR-V", None, "multi"), ("G8 PTX", None, "multi"), ("G9 MSL", None, "multi"),
             ("G10 StableHLO cho TPU", None, "multi"), ("G11 AMDGCN, tuỳ chọn", None, "multi")], "tách: 1 agent mỗi backend"),
    ("box", "Kernel trình diễn: GEMM, FlashAttention, Marlin, ggml", "1 agent mỗi kernel", "multi"),
])
