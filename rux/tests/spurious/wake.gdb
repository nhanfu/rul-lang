# wake.gdb: the threads that sleep in FUTEX_WAIT return from it without a wake, once, one second after the start of the
# program. Prints `woken N` and `exit CODE`. Run by rux/check_verify.sh: gdb -batch -x wake.gdb PROGRAM
set pagination off
set confirm off
python
import os, signal, threading, time
code = []
gdb.events.exited.connect(lambda e: code.append(getattr(e, "exit_code", None)))
def stop():
    time.sleep(1)
    os.kill(gdb.selected_inferior().pid, signal.SIGINT)
gdb.execute("starti", to_string=True)
threading.Thread(target=stop).start()
gdb.execute("continue", to_string=True)
woken = 0
for t in gdb.selected_inferior().threads():
    t.switch()
    # 202 is futex; the third argument of a sleeper of the lock is 2, of rt_wait it is the progress word, 0 here
    if int(gdb.parse_and_eval("$orig_rax")) == 202 and int(gdb.parse_and_eval("$rdx")) != 2:
        gdb.execute("set $orig_rax = -1")
        gdb.execute("set $rax = 0")
        woken += 1
gdb.execute("signal 0", to_string=True)
print("woken", woken)
print("exit", code[0] if code else "none")
end
quit
