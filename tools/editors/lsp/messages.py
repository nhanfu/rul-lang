import re
from collections import namedtuple

ERROR, WARNING, INFORMATION = 1, 2, 3
Report = namedtuple("Report", "file line column text severity")


def _place(text, main):
    if text.startswith(main + ":"):
        m = re.match(r":(\d+)(?::(\d+))?", text[len(main):])
        if m:
            return main, int(m[1]), int(m[2] or 0), text[len(main) + m.end():]
    m = re.match(r"(.+?\.rux):(\d+)(?::(\d+))?(?=:? |$)", text)
    if m:
        return m[1], int(m[2]), int(m[3] or 0), text[m.end():]
    return None


def _kernel(lines, i, main):
    text, i, place = [lines[i][len("error: "):]], i + 1, None
    while i < len(lines) and re.match(r"  --> |   [|=] ", lines[i]):
        if lines[i].startswith("  --> "):
            place = _place(lines[i][6:], main)
        else:
            text.append(lines[i][5:])
        i += 1
    file, line, column, _ = place or (main, 1, 0, "")
    return Report(file, line, column, "\n".join(text), ERROR), i


def _not_verified(lines, i, main):
    text = lines[i]
    reason = text.split(f"NOT VERIFIED: {main}: ", 1)[-1]
    spots = [m.start() for m in re.finditer(re.escape(main + ":") + r"\d+:\d+", reason)]
    spots += [m.start(1) for m in re.finditer(r"(?:^|: |, )([^\s:,]+\.rux:\d+:\d+)", reason)]
    place = _place(reason[spots[0]:], main) if spots else None
    file, line, column, _ = place or (main, 1, 0, "")
    i += 1
    if i < len(lines) and lines[i].startswith("ruxc: nothing is written"):
        text += "\n" + lines[i]
        i += 1
    return Report(file, line, column, text, ERROR), i


def parse(output, main):
    lines, found, other, headings, i = output.splitlines(), [], [], [], 0
    while i < len(lines):
        line = lines[i]
        place = _place(line, main)
        if line.startswith("error: ") and i + 1 < len(lines) and lines[i + 1].startswith("  --> "):
            report, i = _kernel(lines, i, main)
            found.append(report)
            continue
        if line.startswith("ruxc: NOT VERIFIED: "):
            report, i = _not_verified(lines, i, main)
            found.append(report)
            continue
        if place and place[3].startswith(": "):
            file, row, column, text = place
            text = text[2:]
            warning = text.startswith("warning: ")
            found.append(Report(file, row, column, text[9:] if warning else text, WARNING if warning else ERROR))
        elif re.match(r"ruxc: the module .* is refused by the proof kernel$", line):
            headings.append(line)
        elif line.strip():
            other.append(line)
        i += 1
    if headings and not found:
        other = headings + other
    if other:
        calm = all(re.match(r"(\w+: )?warning: ", line) for line in other)
        found.append(Report(main, 1, 0, "\n".join(other), WARNING if calm else ERROR))
    return list(dict.fromkeys(found))
