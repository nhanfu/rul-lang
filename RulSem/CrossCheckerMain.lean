import RulSem.CrossCheckerText

open RulSem.CrossChecker

def stoppedWith (fault : Fault) (line : Nat) : UInt8 × String × String :=
  match fault with
  | .malformed => (12, "", s!"check: line {line}: malformed\n")
  | .limit => (13, "", s!"check: line {line}: limit\n")

def answer (print : Bool) (data : ByteArray) : UInt8 × String × String :=
  if print then
    match readFile data with
    | .ok r => (0, printed r.file, "")
    | .error (fault, line) => stoppedWith fault line
  else
    match check data with
    | .accepted F => (0, assumed F ++ bounds F ++ s!"proved {F.obligations.length}\n", "")
    | .refused _ done => (11, "", explained done)
    | .unshown _ name place => (11, "", unshownText name place)
    | .stopped fault line => stoppedWith fault line

partial def readAll (input : IO.FS.Stream) (data : ByteArray) : IO ByteArray := do
  let part ← input.read 65536
  if part.isEmpty || data.size > 4194304 then pure data else readAll input (data ++ part)

def frame (part : String) : ByteArray :=
  let bytes := encode part
  (toString bytes.size ++ "\n").toUTF8 ++ bytes

def many (output : IO.FS.Stream) (names : List String) : IO Unit := do
  for name in names do
    let data ← IO.FS.readBinFile name
    for print in [false, true] do
      let (code, out, err) := answer print data
      output.write ((toString code ++ "\n").toUTF8 ++ frame out ++ frame err)

def main (arguments : List String) : IO UInt32 := do
  let output ← IO.getStdout
  match arguments with
  | "--files" :: names =>
    many output names
    output.flush
    return 0
  | _ =>
    if arguments ≠ [] ∧ arguments ≠ ["--print"] then
      IO.eprintln "usage: crosschecker [--print] < FILE | crosschecker --files FILE..."
      return 15
    let data ← readAll (← IO.getStdin) ByteArray.empty
    let (code, out, err) := answer (arguments == ["--print"]) data
    output.write (encode out)
    output.flush
    (← IO.getStderr).write (encode err)
    return code.toUInt32
