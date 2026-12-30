#!/bin/sh
# Assemble sys.S and print the K_RTSYS data line and the RTE_* entry offsets for x64.rul.
set -e
cd "$(dirname "$0")"
t=$(mktemp -d)
as --64 -o "$t/sys.o" sys.S
objcopy -O binary -j .text "$t/sys.o" "$t/sys.bin"
python3 - "$t/sys.bin" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
print('  K_RTSYS = "' + ''.join('\\x%02x' % c for c in b) + '"')
PY
nm "$t/sys.o" | while read -r addr kind name; do
  case $name in
    rt_read|rt_write|rt_openat|rt_close|rt_stat|rt_clock|rt_socket|rt_setsockopt|rt_bind|rt_connect|rt_listen|rt_accept|rt_getsockname|rt_sendto|rt_recvfrom|rt_epoll_create|rt_epoll_ctl|rt_epoll_wait|rt_chan_send|rt_chan_recv|rt_chan_send_r|rt_chan_recv_r|rt_chan_close|rt_chan_noval|rt_task_spawn|rt_task_join|rt_eventfd|rt_chan_bind|rt_task_self|rt_cpu_count|rt_unbind|rt_sh_reclaim|rt_sh_link)
      echo "const RTE_$(echo "${name#rt_}" | tr a-z A-Z) = $((0x$addr))" ;;
  esac
done
rm -rf "$t"
