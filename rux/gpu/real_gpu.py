#!/usr/bin/env python3
"""Run the GPU checks of rul-lang on a real GPU and write real-gpu-report.txt.

  python3 rux/gpu/real_gpu.py                  Linux x86-64 where Vulkan sees the GPU: build, then every
                                               check of rux/check_gpu.sh (simulator, WGSL, struct offsets,
                                               the programs built with --gpu=wgpu, and, with spirv-val and the
                                               Vulkan headers, the SPIR-V and --gpu=vulkan)
  python3 rux/gpu/real_gpu.py --bundle DIR     Linux or WSL: build, then write the WGSL, the simulator
                                               outputs and the check scripts to DIR
  python real_gpu.py --check DIR               Windows, macOS or Linux: run DIR on this GPU (the WGSL and
                                               the struct offsets; not the C bridge and not gpu_sum)
  python3 rux/gpu/real_gpu.py --bench          Linux: time rux/gpu/bench.rux, the same work on the CPU and on
                                               the GPU with the copies, into gpu-bench-report.txt

--bench also times --gpu=vulkan when its library can be built (Debian and Ubuntu: libvulkan-dev).
The interpreter that runs it needs the Python package wgpu, in a virtual environment:
    python3 -m venv ~/rux-gpu && ~/rux-gpu/bin/pip install wgpu           (Linux, macOS)
    py -m venv %USERPROFILE%\\rux-gpu && %USERPROFILE%\\rux-gpu\\Scripts\\pip install wgpu   (Windows)
The script installs nothing. It refuses a software adapter (--allow-software accepts it, to try the
script itself).
"""
import argparse
import glob
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
REPORT = "real-gpu-report.txt"
BENCH_REPORT = "gpu-bench-report.txt"
CHECKERS = ("wgsl_check.py", "layout_check.py", "real_gpu.py")


class Report:
    def __init__(self, name=REPORT):
        self.name = name
        self.lines = []

    def say(self, text):
        # no paths of this machine in a report that is meant to be sent on
        repo = REPO if os.path.isfile(os.path.join(REPO, "rux", "check_gpu.sh")) else ""
        for path, name in ((repo, "<repo>"), (os.path.expanduser("~"), "~")):
            if len(path) > 3:
                text = text.replace(path, name)
        print(text, flush=True)
        self.lines.append(text)

    def save(self):
        with open(self.name, "w", encoding="utf-8") as f:
            f.write("\n".join(self.lines) + "\n")
        print("report written to " + self.name)


def stop(message):
    sys.exit("real_gpu: " + message)


def command(args, **kw):
    return subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                          errors="replace", **kw)


def adapter(report, allow_software):
    """Name the adapter the checks will use; stop when it is not a GPU."""
    if command([sys.executable, "-I", "-c", "import wgpu"]).returncode != 0:
        stop("this Python cannot import wgpu. Make a virtual environment as the top of this file says, "
             "and run the script with its python.")
    import wgpu

    found = wgpu.gpu.request_adapter_sync(power_preference="high-performance")
    if found is None:
        stop("wgpu finds no adapter. Install the GPU driver (on Linux also its Vulkan driver).")
    info = found.info
    kind = info.get("adapter_type", "Unknown")
    report.say("adapter: %s (%s, %s)" % (info.get("device"), kind, info.get("backend_type")))
    report.say("driver: %s" % (info.get("description") or "unknown"))
    report.say("system: %s %s %s, wgpu %s" % (platform.system(), platform.release(), platform.machine(),
                                              wgpu.__version__))
    if kind == "CPU" and not allow_software:
        report.say("result: NOT RUN, the only adapter is software on the CPU")
        report.save()
        stop("no GPU is visible here (WSL often shows only a software adapter: use --bundle here and "
             "--check on Windows). --allow-software runs anyway.")
    if kind == "CPU":
        report.say("warning: SOFTWARE adapter, this is not a test of a GPU")


def linux_tools():
    if platform.system() != "Linux" or platform.machine() not in ("x86_64", "AMD64"):
        stop("the Rux compiler builds x86-64 Linux programs: run this on Linux x86-64 or WSL "
             "(--bundle there), then --check on this system.")
    for tool in ("bash", "cc", "sha256sum", "awk"):
        if not shutil.which(tool):
            stop("`%s` is not installed" % tool)


def build(report):
    print("building the toolchain (a few minutes)...", flush=True)
    done = command(["bash", os.path.join(REPO, "rux", "bootstrap.sh")])
    if done.returncode != 0:
        report.say("result: FAIL, rux/bootstrap.sh\n" + done.stdout[-3000:])
        report.save()
        sys.exit(1)


def commit(report):
    done = command(["git", "-C", REPO, "rev-parse", "--short", "HEAD"]) if shutil.which("git") else None
    report.say("commit: %s" % (done.stdout.strip() if done and done.returncode == 0 else "unknown"))


def full(report):
    """Every check, on Linux."""
    build(report)
    print("running rux/check_gpu.sh (several minutes)...", flush=True)
    # --need-vulkan: without spirv-val or the Vulkan headers the gate is FAIL, not PASS with SPIR-V skipped
    done = command(["sh", os.path.join(REPO, "rux", "check_gpu.sh"), "--need-wgsl", "--need-host", "--need-vulkan"],
                   env=dict(os.environ, PYTHON=sys.executable))
    report.say(done.stdout.rstrip())
    ok = done.returncode == 0
    # which adapter the C bridge takes: it prints it when RUX_GPU_INFO is set
    with tempfile.TemporaryDirectory() as work:
        lib, run = host_library(work)
        program = os.path.join(work, "map_scale")
        if run.returncode != 0:
            report.say("C bridge: FAIL\n" + run.stdout[-2000:])
            return False
        steps = ([os.path.join(REPO, "rux", "build", "ruxc"), "--gpu=wgpu",
                  os.path.join(REPO, "rux", "tests", "gpu", "map_scale.rux"), program],
                 [program])
        for step in steps:
            run = command(step, env=dict(os.environ, RUX_GPU_INFO="1", LD_LIBRARY_PATH=lib))
            if run.returncode != 0:
                report.say("C bridge: FAIL\n" + run.stdout[-2000:])
                return False
        for line in run.stdout.splitlines():
            if line.startswith("rux_gpu:"):
                report.say("C bridge: " + line[len("rux_gpu: "):])
        lib, done = vulkan_library(work)
        if done.returncode != 0:
            report.say("Vulkan bridge: not built (are the Vulkan headers installed?): SPIR-V runs not covered")
            return ok
        steps = ([os.path.join(REPO, "rux", "build", "ruxc"), "--gpu=vulkan",
                  os.path.join(REPO, "rux", "tests", "gpu", "map_scale.rux"), program],
                 [program])
        for step in steps:
            run = command(step, env=dict(os.environ, RUX_GPU_INFO="1", LD_LIBRARY_PATH=lib))
            if run.returncode != 0:
                report.say("Vulkan bridge: FAIL\n" + run.stdout[-2000:])
                return False
        for line in run.stdout.splitlines():
            if line.startswith("rux_gpu:"):
                report.say("Vulkan bridge: " + line[len("rux_gpu: "):])
    return ok


def vulkan_library(work):
    """librux_gpu.so of --gpu=vulkan, in work/libvk."""
    lib = os.path.join(work, "libvk")
    return lib, command(["sh", os.path.join(HERE, "host", "build_vk.sh"), lib])


def host_library(work):
    """librux_gpu.so built against the wgpu-native of the Python package, in work/lib."""
    import wgpu

    lib = os.path.join(work, "lib")
    done = command(["sh", os.path.join(HERE, "host", "build.sh"),
                    os.path.join(os.path.dirname(wgpu.__file__), "resources"), lib])
    return lib, done


NAMES = {"sx": "y = 2x + y", "pol": "64 steps per element", "sum": "sum"}


def bench(report):
    """The same work on the CPU and on the GPU, from rux/gpu/bench.rux."""
    build(report)
    ok = timed(report, "wgpu")
    with tempfile.TemporaryDirectory() as work:
        built = vulkan_library(work)[1].returncode == 0
    if not built:
        report.say("\n--gpu=vulkan: not timed, its library does not build (are the Vulkan headers installed?)")
        return ok
    return timed(report, "vulkan") and ok


def timed(report, gpu):
    """The table of one of the two hosts, --gpu=wgpu or --gpu=vulkan."""
    report.say("\n--gpu=%s" % gpu)
    with tempfile.TemporaryDirectory() as work:
        lib, done = host_library(work) if gpu == "wgpu" else vulkan_library(work)
        program = os.path.join(work, "bench")
        if done.returncode == 0:
            done = command([os.path.join(REPO, "rux", "build", "ruxc"), "--gpu=" + gpu,
                            os.path.join(HERE, "bench.rux"), program])
        if done.returncode == 0:
            print("timing (about a minute)...", flush=True)
            done = command([program], env=dict(os.environ, LD_LIBRARY_PATH=lib))
        if done.returncode != 0:
            report.say("FAIL (exit %d):\n%s" % (done.returncode, done.stdout[-3000:]))
            return False
    report.say("best of 3, milliseconds. The CPU loop is Rux's own x64 code (one thread, no vector")
    report.say("instructions, no register allocation), so a C compiler would give a faster CPU side.")
    report.say("%-22s %9s %10s %10s %10s %10s %10s" % ("work", "elements", "CPU", "upload", "run",
                                                       "download", "CPU/GPU"))
    wins = {}
    for line in done.stdout.splitlines():
        w = line.split()
        if len(w) != 7 or w[0] != "bench":
            continue
        name, n, cpu, up, run, down = w[1], int(w[2]), *(int(x) / 1e6 for x in w[3:])
        gpu = up + run + down
        ratio = cpu / gpu if gpu else 0.0
        report.say("%-22s %9d %10.3f %10.3f %10.3f %10.3f %9.2fx" % (NAMES.get(name, name), n, cpu, up,
                                                                     run, down, ratio))
        if ratio > 1.0:
            wins.setdefault(name, n)
    for name, label in NAMES.items():
        where = "from %d elements" % wins[name] if name in wins else "at none of these sizes"
        report.say("%s: the GPU is faster %s" % (label, where))
    return True


def bundle(report, out):
    """Everything --check needs, from a Linux machine."""
    build(report)
    os.makedirs(out, exist_ok=True)
    ruxc = os.path.join(REPO, "rux", "build", "ruxc")
    count = 0
    with tempfile.TemporaryDirectory() as work:
        for source in sorted(glob.glob(os.path.join(REPO, "rux", "tests", "gpu", "*.rux"))):
            name = os.path.basename(source)[:-4]
            with open(source, encoding="utf-8") as f:
                text = f.read()
            if name.startswith("err_") or "\ngpu kernel" not in text:
                continue
            wgsl = os.path.join(out, name + ".wgsl")
            program = os.path.join(work, name)
            # the same options as rux/check_gpu.sh gives the program (`# ruxc-flags:`, e.g. a simulated failure)
            flags = re.search(r"^# ruxc-flags: (.*)$", text, re.M)
            done = command([ruxc] + (flags.group(1).split() if flags else []) + ["--wgsl=" + wgsl, source, program])
            if done.returncode != 0:
                report.say("FAIL %s: does not compile\n%s" % (name, done.stdout[-2000:]))
                return False
            sim = subprocess.run([program], stdout=subprocess.PIPE)
            m = re.search(r"^# expect-exit: (-?[0-9]+)", text, re.M)
            want = int(m.group(1)) if m else 0
            if sim.returncode != want:
                report.say("FAIL %s: the simulator exits %d, expected %d (the bundle would miss its runs)"
                           % (name, sim.returncode, want))
                return False
            with open(wgsl, "rb") as f:
                structs = b"\n// leaf " in f.read()
            if not structs and not (b"\n" + sim.stdout).count(b"\nrun "):
                os.remove(wgsl)  # nothing --check could compare
                continue
            with open(os.path.join(out, name + ".out"), "wb") as f:
                f.write(sim.stdout)
            count += 1
    for script in CHECKERS:
        shutil.copy(os.path.join(HERE, script), out)
    head = command(["git", "-C", REPO, "rev-parse", "--short", "HEAD"]) if shutil.which("git") else None
    with open(os.path.join(out, "commit.txt"), "w", encoding="utf-8") as f:
        f.write((head.stdout.strip() if head and head.returncode == 0 else "unknown") + "\n")
    report.say("bundle: %d programs written to %s" % (count, out))
    report.say("next, on the system with the GPU: python real_gpu.py --check . (inside that folder)")
    return True


def check(report, directory):
    """The WGSL and the struct offsets of a bundle, on this adapter."""
    path = os.path.join(directory, "commit.txt")
    if not os.path.isfile(path):
        stop("%s is not a folder written by --bundle" % directory)
    with open(path, encoding="utf-8") as f:
        report.say("commit: " + f.read().strip())
    passed = failed = 0
    for wgsl in sorted(glob.glob(os.path.join(directory, "*.wgsl"))):
        name = os.path.basename(wgsl)[:-5]
        sim = wgsl[:-5] + ".out"
        with open(wgsl, encoding="utf-8") as f:
            has_struct = "\n// leaf " in f.read()
        with open(sim, encoding="utf-8", errors="replace") as f:
            has_runs = any(line.startswith("run ") for line in f)
        checks = []
        if has_struct:
            checks.append(("layout", "layout_check.py", [wgsl]))
        if has_runs:
            checks.append(("wgsl", "wgsl_check.py", [wgsl, sim]))
        for kind, script, args in checks:
            done = command([sys.executable, "-I", os.path.join(directory, script)] + args)
            lines = done.stdout.strip().splitlines()
            if done.returncode == 0:
                passed += 1
                report.say("  %s %s: %s" % (kind, name, lines[-1] if lines else ""))
            else:
                failed += 1
                report.say("FAIL %s %s:\n%s" % (kind, name, "\n".join(lines[-8:])))
    report.say("checks: pass=%d fail=%d (not covered here: the C bridge and gpu_sum)" % (passed, failed))
    return passed > 0 and failed == 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--bundle", metavar="DIR")
    mode.add_argument("--check", metavar="DIR")
    mode.add_argument("--bench", action="store_true")
    parser.add_argument("--allow-software", action="store_true")
    options = parser.parse_args()
    report = Report(BENCH_REPORT if options.bench else REPORT)
    if options.bundle:
        # only the compiler and the simulator run here: no adapter is needed
        linux_tools()
        sys.exit(0 if bundle(report, os.path.abspath(options.bundle)) else 1)
    if not options.check:
        linux_tools()
    adapter(report, options.allow_software)
    if options.check:
        ok = check(report, os.path.abspath(options.check))
    else:
        commit(report)
        ok = bench(report) if options.bench else full(report)
    report.say("result: %s" % ("PASS" if ok else "FAIL"))
    report.save()
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
