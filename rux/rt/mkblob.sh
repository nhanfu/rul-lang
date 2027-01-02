#!/bin/sh
# Assemble sys.S and print the K_RTSYS and K_RTSCHED data lines and the RTE_* and RTS_* entry offsets for x64.rux.
set -e
cd "$(dirname "$0")"
t=$(mktemp -d)
as --64 -o "$t/sys.o" sys.S
objcopy -O binary -j .text "$t/sys.o" "$t/sys.bin"
# K_RTSYS is the text up to rt_sched_start; K_RTSCHED (the deterministic scheduler, x64 --sched) is the rest
split=$(nm "$t/sys.o" | while read -r addr kind name; do if [ "$name" = rt_sched_start ]; then echo $((0x$addr)); fi; done)
python3 -I - "$t/sys.bin" "$split" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
n = int(sys.argv[2])
for name, part in (("K_RTSYS", b[:n]), ("K_RTSCHED", b[n:])):
    print('%s = "%s"' % (name, ''.join('\\x%02x' % c for c in part)))
PY
nm "$t/sys.o" | while read -r addr kind name; do
  case $name in
    rt_read|rt_write|rt_openat|rt_close|rt_stat|rt_clock|rt_socket|rt_setsockopt|rt_bind|rt_connect|rt_listen|rt_accept|rt_getsockname|rt_sendto|rt_recvfrom|rt_epoll_create|rt_epoll_ctl|rt_epoll_wait|rt_chan_send|rt_chan_recv|rt_chan_send_r|rt_chan_recv_r|rt_chan_close|rt_chan_noval|rt_task_spawn|rt_task_join|rt_eventfd|rt_chan_bind|rt_task_self|rt_cpu_count|rt_unbind|rt_sh_reclaim|rt_sh_link)
      echo "const RTE_$(echo "${name#rt_}" | tr a-z A-Z) = $((0x$addr))" ;;
    rt_s_chan_send|rt_s_chan_recv|rt_s_chan_send_r|rt_s_chan_recv_r|rt_s_chan_close|rt_s_task_spawn|rt_s_task_join)
      # offsets from the start of K_RTSYS: x64 --sched puts K_RTSCHED right after it
      echo "const RTS_$(echo "${name#rt_s_}" | tr a-z A-Z) = $((0x$addr))" ;;
  esac
done
rm -rf "$t"
