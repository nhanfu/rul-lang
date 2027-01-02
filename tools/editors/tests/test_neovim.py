import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
EDITORS = ROOT / "tools/editors"
SERVER = EDITORS / "lsp/rux_lsp.py"
SAMPLE = """cap STDIO

fn half(x: i64) -> i64
  requires x >= 0
{
  return x / 2
}

entry fn main() -> i64 {
  sys_exit(half(-4))
}
"""
SCRIPT = """
local out = {}
local function say(key, value) out[#out + 1] = key .. " " .. tostring(value) end
vim.filetype.add({ extension = { rux = "rux", rul = "rul" } })
local function captures(file, row, word)
  vim.cmd.edit(file)
  vim.treesitter.start(0, vim.bo.filetype)
  vim.treesitter.get_parser(0):parse()
  local line = vim.api.nvim_buf_get_lines(0, row, row + 1, false)[1]
  local found = vim.treesitter.get_captures_at_pos(0, row, line:find(word, 1, true) - 1)
  return found[#found] and found[#found].capture or "none"
end
local ok, problem = pcall(function()
  say("rux", captures(vim.env.RUL_SAMPLE, 3, "requires"))
  say("opcode", captures(vim.env.RUL_TEXT, 0, "Add"))
end)
if not ok then say("error", problem) end
vim.cmd.edit(vim.env.RUL_SAMPLE)
vim.lsp.start({ name = "rux", cmd = { "python3", vim.env.RUL_SERVER }, root_dir = vim.fn.getcwd() })
vim.wait(5000, function() return #vim.lsp.get_active_clients() > 0 and vim.lsp.get_active_clients()[1].initialized end)
vim.cmd("write!")
vim.wait(60000, function() return #vim.diagnostic.get(0) > 0 end, 100)
local first = vim.diagnostic.get(0)[1]
say("diagnostic", first and (first.lnum + 1) .. " " .. first.message:gsub("\\n", " ") or "none")
vim.fn.writefile(out, vim.env.RUL_OUT)
vim.cmd("qall!")
"""
report = Report("neovim")

nvim = shutil.which("nvim")
if not nvim:
    report.check("Neovim is installed", False, "there is no nvim command")
    report.finish()

with tempfile.TemporaryDirectory(prefix="rux-neovim-") as folder:
    work = Path(folder)
    site = work / "data/nvim/site"
    built = True
    for language in ("rux", "rul"):
        source = EDITORS / f"tree-sitter-{language}/src"
        (site / "parser").mkdir(parents=True, exist_ok=True)
        (site / "queries" / language).mkdir(parents=True)
        shutil.copy(source.parent / "queries/highlights.scm", site / "queries" / language / "highlights.scm")
        units = [p for p in (source / "parser.c", source / "scanner.c") if p.exists()]
        made = subprocess.run(["cc", "-shared", "-fPIC", "-O1", "-I", source, *units, "-o", site / "parser" / f"{language}.so"],
                              capture_output=True, text=True)
        built &= report.check(f"the {language} parser compiles with cc, as the README says", made.returncode == 0, made.stderr[:600])
    if not built:
        report.finish()
    (work / "sample.rux").write_text(SAMPLE)
    (work / "sample.rul").write_text("$n = Add %a $b\n")
    (work / "check.lua").write_text(SCRIPT)
    env = {
        **os.environ, "XDG_DATA_HOME": str(work / "data"), "XDG_CONFIG_HOME": str(work / "config"),
        "XDG_STATE_HOME": str(work / "state"), "XDG_CACHE_HOME": str(work / "cache"),
        "RUL_SAMPLE": str(work / "sample.rux"), "RUL_TEXT": str(work / "sample.rul"), "RUL_SERVER": str(SERVER),
        "RUL_OUT": str(work / "out"),
    }
    run = subprocess.run([nvim, "--headless", "-n", "-i", "NONE", "-u", "NORC", "-c", f"luafile {work / 'check.lua'}"],
                         cwd=work, env=env, capture_output=True, text=True, timeout=180)
    answers = dict(line.split(" ", 1) for line in (work / "out").read_text().splitlines()) if (work / "out").exists() else {}
    detail = f"{answers} {run.stderr[:400]}"
    report.check("a sample gets the group of a contract word for requires", answers.get("rux") == "keyword.contract", detail)
    report.check("a Rul sample gets the group of an opcode", answers.get("opcode") == "function.builtin", detail)
    report.check("the error of the server arrives", answers.get("diagnostic", "none").startswith("10 "), detail)
report.finish()
