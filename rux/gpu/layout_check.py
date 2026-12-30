#!/usr/bin/env python3
"""Check the word offsets of every `gpu struct` against the layout the shader compiler gives it.

Usage: layout_check.py PROGRAM.wgsl

`rux --wgsl` writes, after each struct, `// size NAME storage|uniform WORDS` and one line
`// leaf NAME storage|uniform f32|i32 WORD PATH` for each value in it. These are the offsets the CPU
side uses. A probe shader reads or writes the values of two elements through the struct itself:
storage, it writes a mark into each value and the buffer must hold it at WORD (and nothing anywhere
else); uniform, each word of the buffer holds its own number and each value must read its WORD.
"""
import re
import struct
import sys

import wgpu


def parse(wgsl):
    structs = re.findall(r"^struct [SU]_\w+ \{\n.*?^\}\n", wgsl, re.M | re.S)
    sizes, leaves = {}, {}
    for line in wgsl.splitlines():
        w = line.split()
        if line.startswith("// size "):
            sizes[(w[2], w[3])] = int(w[4])
        elif line.startswith("// leaf "):
            leaves.setdefault((w[2], w[3]), []).append((w[4], int(w[5]), w[6]))
    return "".join(structs), sizes, leaves


def bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def run(device, code, buffers, result):
    module = device.create_shader_module(code=code)
    pipeline = device.create_compute_pipeline(layout="auto", compute={"module": module, "entry_point": "main"})
    entries = [{"binding": i, "resource": {"buffer": b}} for i, b in enumerate(buffers)]
    encoder = device.create_command_encoder()
    compute = encoder.begin_compute_pass()
    compute.set_pipeline(pipeline)
    compute.set_bind_group(0, device.create_bind_group(layout=pipeline.get_bind_group_layout(0), entries=entries))
    compute.dispatch_workgroups(1)
    compute.end()
    device.queue.submit([encoder.finish()])
    raw = device.queue.read_buffer(result)
    return list(struct.unpack("<%dI" % (len(raw) // 4), raw))


def storage(device, structs, name, size, leaves):
    body, want = [], [0] * (2 * size)
    for e in range(2):
        for i, (kind, off, path) in enumerate(leaves):
            mark = e * len(leaves) + i + 1
            if off >= size:
                return "word %d is past the size %d" % (off, size)
            body.append("  s[%d]%s = %s;" % (e, path, "%di" % mark if kind == "i32" else "%d.0f" % mark))
            want[e * size + off] = mark if kind == "i32" else bits(mark)
    code = ("%s@group(0) @binding(0) var<storage, read_write> s: array<S_%s>;\n"
            "@compute @workgroup_size(1) fn main() {\n%s\n}\n" % (structs, name, "\n".join(body)))
    buf = device.create_buffer(size=8 * size, usage=wgpu.BufferUsage.STORAGE | wgpu.BufferUsage.COPY_SRC)
    got = run(device, code, [buf], buf)
    return None if got == want else "the words are %s, expected %s" % (got, want)


def uniform(device, structs, name, size, leaves):
    body, want = [], []
    for e in range(2):
        for kind, off, path in leaves:
            body.append("  o[%d] = bitcast<u32>(u[%d]%s);" % (len(want), e, path))
            want.append(bits(e * size + off + 1))
    code = ("%s@group(0) @binding(0) var<uniform> u: array<U_%s, 2>;\n"
            "@group(0) @binding(1) var<storage, read_write> o: array<u32>;\n"
            "@compute @workgroup_size(1) fn main() {\n%s\n}\n" % (structs, name, "\n".join(body)))
    data = struct.pack("<%df" % (2 * size), *range(1, 2 * size + 1))
    src = device.create_buffer_with_data(data=data, usage=wgpu.BufferUsage.UNIFORM)
    out = device.create_buffer(size=4 * len(want), usage=wgpu.BufferUsage.STORAGE | wgpu.BufferUsage.COPY_SRC)
    got = run(device, code, [src, out], out)
    return None if got == want else "the values read are %s, expected %s" % (got, want)


def main():
    structs, sizes, leaves = parse(open(sys.argv[1]).read())
    if not leaves:
        sys.exit("no `// leaf` line in the WGSL")
    adapter = wgpu.gpu.request_adapter_sync(power_preference="high-performance")
    device = adapter.request_device_sync()
    values = 0
    for (name, space), items in leaves.items():
        probe = storage if space == "storage" else uniform
        error = probe(device, structs, name, sizes[(name, space)], items)
        if error:
            sys.exit("%s %s: %s" % (name, space, error))
        values += len(items)
    print("%s, %d struct layouts, %d values at the expected words" % (adapter.info["device"], len(leaves), values))


if __name__ == "__main__":
    main()
