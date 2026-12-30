# verr_rux_fn.awk FILE.rul MESSAGES: replace `function N` in a message by the name of function N
# (the `func NAME N` or `export func NAME N` line of the .rul); an id without a name stays a plain
# `function` with no number.
FNR == NR {
  if ($1 == "export" && $2 == "func") { sub(/^program::/, "", $3); name[$4] = $3 }
  else if ($1 == "func") { name[$3] = $2 }
  next
}
{
  out = ""
  s = $0
  while ((k = index(s, "function ")) > 0) {
    out = out substr(s, 1, k + 8)
    s = substr(s, k + 9)
    d = ""
    while (substr(s, 1, 1) ~ /[0-9]/) { d = d substr(s, 1, 1); s = substr(s, 2) }
    if (d != "" && (d in name)) { out = out name[d] }
    else if (d != "") { out = out d }
    else { out = out }
  }
  print out s
}
