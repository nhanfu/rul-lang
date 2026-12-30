#!/usr/bin/env python3
"""Run the WGSL of a program on a GPU adapter and compare with the output of its CPU simulator.

Usage: wgsl_check.py PROGRAM.wgsl SIM.out

PROGRAM.wgsl is what `rux --wgsl` wrote; its `// kernel` and `// region` lines give the bindings.
SIM.out is what the program printed on the simulator, one block per run:
    run KERNEL COUNT PARAM ..     (an f32 parameter times 65536)
    in ARRAY V ..                 (contents before the run, times 65536)
    out ARRAY V ..                (contents after the run, times 65536, cut toward zero)
The arrays not named start at zero. A difference of more than one unit, plus the rounding that WGSL
allows (4 units in the last place of an f32), is an error.

This is a test harness, not the host of G2: it uses the Python package wgpu, which runs on the same
wgpu-native library that a Rux host would call.
"""
import struct
import sys

import wgpu

SCALE = 65536.0


def layout(wgsl):
    regions, kernels = {}, {}
    for line in wgsl.splitlines():
        w = line.split()
        if line.startswith("// region "):
            # // region NAME slot S ro|rw max M
            regions[w[2]] = {"slot": int(w[4]), "ro": w[5] == "ro", "max": int(w[7])}
        elif line.startswith("// kernel "):
            # // kernel NAME binding B params count:u32 a:i32 len:ARRAY use:ARRAY
            params = [p.split(":") for p in w[6:] if not p.startswith("use:")]
            uses = [p[4:] for p in w[6:] if p.startswith("use:")]
            kernels[w[2]] = {"binding": int(w[4]), "params": params, "uses": uses}
    return regions, kernels


def blocks(out):
    result = []
    for line in out.splitlines():
        w = line.split()
        if not w:
            continue
        if w[0] == "run":
            result.append({"kernel": w[1], "count": int(w[2]), "params": [int(x.rstrip("f")) for x in w[3:]], "in": {}, "out": {}})
        elif w[0] in ("in", "out"):
            result[-1][w[0]][w[1]] = [int(x.rstrip("f")) for x in w[2:]]
    return result


def as_f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def tolerance(value):
    # one unit of the print format, plus 4 ulp of an f32
    return 1 + abs(value) * 4 * 2.0 ** -23


def run(device, module, regions, kernel, block, name):
    words = [block["count"]]
    ints = iter(block["params"])
    fmt = "<I"
    for field, kind in kernel["params"][1:]:
        if field == "len":
            # the length on the CPU: of the array passed in or out, else its largest length
            data = block["in"].get(kind) or block["out"].get(kind)
            words.append(len(data) if data else regions[kind]["max"])
            fmt += "i"
        elif kind == "f32":
            words.append(as_f32(next(ints) / SCALE))
            fmt += "f"
        else:
            words.append(next(ints))
            fmt += "i"
    params = struct.pack(fmt, *words)
    params += bytes(-len(params) % 16)
    pipeline = device.create_compute_pipeline(layout="auto", compute={"module": module, "entry_point": "k_" + name})
    uniform = device.create_buffer_with_data(data=params, usage=wgpu.BufferUsage.UNIFORM)
    buffers = {}
    for region, info in regions.items():
        data = block["in"].get(region)
        size = max(len(data or []), len(block["out"].get(region, [])), 1)
        if data is None and region not in block["out"]:
            size = info["max"] or 1
        values = [v / SCALE for v in (data or [])] + [0.0] * (size - len(data or []))
        buffers[region] = device.create_buffer_with_data(
            data=struct.pack("<%df" % size, *values),
            usage=wgpu.BufferUsage.STORAGE | wgpu.BufferUsage.COPY_SRC)
    encoder = device.create_command_encoder()
    compute = encoder.begin_compute_pass()
    compute.set_pipeline(pipeline)
    # the automatic layout holds only the bindings that this entry point uses
    entries = [{"binding": regions[region]["slot"], "resource": {"buffer": buffers[region]}}
               for region in kernel["uses"]]
    compute.set_bind_group(0, device.create_bind_group(layout=pipeline.get_bind_group_layout(0), entries=entries))
    compute.set_bind_group(1, device.create_bind_group(
        layout=pipeline.get_bind_group_layout(1),
        entries=[{"binding": kernel["binding"], "resource": {"buffer": uniform}}]))
    compute.dispatch_workgroups((block["count"] + 255) // 256)
    compute.end()
    device.queue.submit([encoder.finish()])
    return buffers


def main():
    wgsl = open(sys.argv[1]).read()
    regions, kernels = layout(wgsl)
    adapter = wgpu.gpu.request_adapter_sync(power_preference="high-performance")
    device = adapter.request_device_sync()
    module = device.create_shader_module(code=wgsl)
    runs = blocks(open(sys.argv[2]).read())
    if not runs:
        sys.exit("no `run` line in the simulator output")
    values = exact = 0
    for block in runs:
        name = block["kernel"]
        buffers = run(device, module, regions, kernels[name], block, name)
        if not block["out"]:
            sys.exit("no `out` line for kernel " + name)
        for region, want in block["out"].items():
            raw = device.queue.read_buffer(buffers[region])
            got = [int(v * SCALE) for v in struct.unpack("<%df" % (len(raw) // 4), raw)]
            if len(want) != len(got):
                sys.exit("%s: %d values from the simulator, %d in the buffer" % (region, len(want), len(got)))
            for i, (a, b) in enumerate(zip(want, got)):
                if abs(a - b) > tolerance(a):
                    sys.exit("%s[%d]: simulator %d, WGSL %d (times 65536)" % (region, i, a, b))
                values += 1
                exact += a == b
    print("%s, %d values, %d equal to the unit, the rest within tolerance" % (adapter.info["device"], values, exact))


if __name__ == "__main__":
    main()
