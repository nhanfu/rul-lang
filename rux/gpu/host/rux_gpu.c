/* rux/gpu/host/rux_gpu.c: the C bridge between a Rux program built with `--gpu=wgpu` and wgpu-native
 * (doc/design/gpu-rux.md, "Host").
 *
 * Rux FFI passes i64 and f64 values and simple buffers, not the structs with pointers and the callbacks of
 * webgpu.h, so every function here takes and returns plain numbers. The program sends the WGSL text byte by byte,
 * the data element by element, and the parameters one at a time. The comment lines of the WGSL, written by
 * rux/rx/wgsl.rux, say which arrays and kernels it holds:
 *
 *   // region NAME slot S ro|rw|uniform max M     (M in 4-byte words)
 *   // kernel NAME binding K params count:u32 A:i32 B:f32 len:ARRAY use:ARRAY
 *
 * Errors are negative errno values. One thread at a time: the functions work on the context that rux_gpu_use
 * (or rux_gpu_open) chose.
 */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "webgpu.h"
#include "wgpu.h"

#define MAX_CTX 1 /* the data of a gpu region belongs to the program: one device at a time */
#define MAX_REGIONS 64
#define MAX_KERNELS 32
#define MAX_ARGS 16 /* parameters of a kernel */
#define MAX_NAME 128
#define GROUP 256 /* @workgroup_size of every kernel */

typedef struct {
    char name[MAX_NAME];
    uint32_t slot;
    uint64_t max;
    int uniform; /* a uniform buffer, not a storage one */
    WGPUBuffer buf;
    float *stage; /* the host side of a copy, max elements */
    int32_t len;  /* the length the program gave for len(name) */
} Region;

typedef struct {
    char name[MAX_NAME];
    int binding;
    int nparams;
    int nlens, lens[MAX_REGIONS]; /* region indexes, in the order of the uniform block */
    int nuses, uses[MAX_REGIONS];
    WGPUComputePipeline pipeline;
} Kernel;

typedef struct {
    int open, built, broken;
    WGPUInstance instance;
    WGPUAdapter adapter;
    WGPUDevice device;
    WGPUQueue queue;
    char *src;
    size_t src_len, src_cap;
    Region regions[MAX_REGIONS];
    int nregions;
    Kernel kernels[MAX_KERNELS];
    int nkernels;
    uint32_t args[MAX_ARGS];
    WGPUComputePipeline reduce[3]; /* sum, min, max, each made at its first use */
    float total;                   /* the last result */
} Ctx;

static Ctx contexts[MAX_CTX];
static Ctx *cur;

static WGPUStringView sv(const char *s) {
    WGPUStringView v = {s, WGPU_STRLEN};
    return v;
}

static void report(const char *what, WGPUStringView m) {
    size_t n = m.length == WGPU_STRLEN ? (m.data ? strlen(m.data) : 0) : m.length;
    fprintf(stderr, "rux_gpu: %s: %.*s\n", what, (int)n, m.data ? m.data : "");
}

/* ---------------------------------------------------------------- callbacks */

typedef struct {
    int done;
    void *result;
} Wait;

static void on_adapter(WGPURequestAdapterStatus status, WGPUAdapter adapter, WGPUStringView message, void *u1, void *u2) {
    Wait *w = u1;
    (void)u2;
    if (status == WGPURequestAdapterStatus_Success)
        w->result = adapter;
    else
        report("no adapter", message);
    w->done = 1;
}

static void on_device(WGPURequestDeviceStatus status, WGPUDevice device, WGPUStringView message, void *u1, void *u2) {
    Wait *w = u1;
    (void)u2;
    if (status == WGPURequestDeviceStatus_Success)
        w->result = device;
    else
        report("no device", message);
    w->done = 1;
}

static void on_error(WGPUDevice const *device, WGPUErrorType type, WGPUStringView message, void *u1, void *u2) {
    Ctx *c = u1;
    (void)device;
    (void)type;
    (void)u2;
    report("device error", message);
    c->broken = 1;
}

static void on_map(WGPUMapAsyncStatus status, WGPUStringView message, void *u1, void *u2) {
    Wait *w = u1;
    (void)u2;
    if (status == WGPUMapAsyncStatus_Success)
        w->result = u1;
    else
        report("map failed", message);
    w->done = 1;
}

/* ---------------------------------------------------------------- open and close */

static void release(Ctx *c) {
    for (int i = 0; i < c->nregions; i++) {
        if (c->regions[i].buf)
            wgpuBufferRelease(c->regions[i].buf);
        free(c->regions[i].stage);
    }
    for (int i = 0; i < c->nkernels; i++)
        if (c->kernels[i].pipeline)
            wgpuComputePipelineRelease(c->kernels[i].pipeline);
    for (int i = 0; i < 3; i++)
        if (c->reduce[i])
            wgpuComputePipelineRelease(c->reduce[i]);
    if (c->queue)
        wgpuQueueRelease(c->queue);
    if (c->device)
        wgpuDeviceRelease(c->device);
    if (c->adapter)
        wgpuAdapterRelease(c->adapter);
    if (c->instance)
        wgpuInstanceRelease(c->instance);
    free(c->src);
    memset(c, 0, sizeof *c);
}

int64_t rux_gpu_open(void) {
    int h = 0;
    while (h < MAX_CTX && contexts[h].open)
        h++;
    if (h == MAX_CTX)
        return -EMFILE;
    Ctx *c = &contexts[h];
    memset(c, 0, sizeof *c);
    c->instance = wgpuCreateInstance(NULL);
    if (!c->instance)
        return -ENODEV;

    Wait wait = {0, NULL};
    WGPURequestAdapterOptions options = WGPU_REQUEST_ADAPTER_OPTIONS_INIT;
    options.powerPreference = WGPUPowerPreference_HighPerformance;
    WGPURequestAdapterCallbackInfo ai = WGPU_REQUEST_ADAPTER_CALLBACK_INFO_INIT;
    ai.mode = WGPUCallbackMode_AllowProcessEvents;
    ai.callback = on_adapter;
    ai.userdata1 = &wait;
    wgpuInstanceRequestAdapter(c->instance, &options, ai);
    while (!wait.done)
        wgpuInstanceProcessEvents(c->instance);
    if (!wait.result) {
        release(c);
        return -ENODEV;
    }
    c->adapter = wait.result;

    if (getenv("RUX_GPU_INFO")) {
        WGPUAdapterInfo info = WGPU_ADAPTER_INFO_INIT;
        if (wgpuAdapterGetInfo(c->adapter, &info) == WGPUStatus_Success) {
            report(info.adapterType == WGPUAdapterType_CPU ? "adapter (software, on the CPU)" : "adapter", info.device);
            wgpuAdapterInfoFreeMembers(info);
        }
    }

    wait.done = 0;
    wait.result = NULL;
    WGPUDeviceDescriptor dd = WGPU_DEVICE_DESCRIPTOR_INIT;
    /* what the adapter can do, not the small WebGPU defaults (8 storage buffers, 128 MiB) */
    WGPULimits limits = WGPU_LIMITS_INIT;
    if (wgpuAdapterGetLimits(c->adapter, &limits) == WGPUStatus_Success)
        dd.requiredLimits = &limits;
    dd.uncapturedErrorCallbackInfo.callback = on_error;
    dd.uncapturedErrorCallbackInfo.userdata1 = c;
    WGPURequestDeviceCallbackInfo di = WGPU_REQUEST_DEVICE_CALLBACK_INFO_INIT;
    di.mode = WGPUCallbackMode_AllowProcessEvents;
    di.callback = on_device;
    di.userdata1 = &wait;
    wgpuAdapterRequestDevice(c->adapter, &dd, di);
    while (!wait.done)
        wgpuInstanceProcessEvents(c->instance);
    if (!wait.result) {
        release(c);
        return -ENODEV;
    }
    c->device = wait.result;
    c->queue = wgpuDeviceGetQueue(c->device);
    c->open = 1;
    cur = c;
    return h + 1;
}

int64_t rux_gpu_use(int64_t h) {
    if (h < 1 || h > MAX_CTX || !contexts[h - 1].open)
        return -EBADF;
    cur = &contexts[h - 1];
    return 0;
}

int64_t rux_gpu_close(int64_t h) {
    if (rux_gpu_use(h))
        return -EBADF;
    release(cur);
    cur = NULL;
    return 0;
}

/* ---------------------------------------------------------------- the WGSL program */

int64_t rux_gpu_src(int64_t byte) {
    if (!cur)
        return -EBADF;
    if (cur->src_len + 2 > cur->src_cap) {
        size_t cap = cur->src_cap ? cur->src_cap * 2 : 4096;
        char *p = realloc(cur->src, cap);
        if (!p)
            return -ENOMEM;
        cur->src = p;
        cur->src_cap = cap;
    }
    cur->src[cur->src_len++] = (char)byte;
    cur->src[cur->src_len] = 0;
    return 0;
}

static int find_region(const char *name) {
    for (int i = 0; i < cur->nregions; i++)
        if (!strcmp(cur->regions[i].name, name))
            return i;
    return -1;
}

static Region *by_slot(int64_t slot) {
    if (!cur)
        return NULL;
    for (int i = 0; i < cur->nregions; i++)
        if (cur->regions[i].slot == slot)
            return &cur->regions[i];
    return NULL;
}

/* the next word of a line, at most MAX_NAME - 1 bytes */
static int word(const char **p, char *out) {
    int n = 0;
    while (**p == ' ')
        (*p)++;
    while (**p && **p != ' ' && **p != '\n') {
        if (n == MAX_NAME - 1)
            return 0;
        out[n++] = *(*p)++;
    }
    out[n] = 0;
    return n;
}

/* read the `// region` lines (pass 0) or the `// kernel` lines (pass 1) */
static int read_lines(int kernels) {
    const char *tag = kernels ? "// kernel " : "// region ";
    for (const char *p = strstr(cur->src, tag); p; p = strstr(p, tag)) {
        char w[MAX_NAME];
        p += strlen(tag);
        if (!kernels) {
            if (cur->nregions == MAX_REGIONS)
                return 0;
            Region *r = &cur->regions[cur->nregions];
            if (!word(&p, r->name) || !word(&p, w) || !word(&p, w))
                return 0;
            r->slot = (uint32_t)strtoul(w, NULL, 10);
            if (!word(&p, w))
                return 0;
            r->uniform = !strcmp(w, "uniform");
            if (!word(&p, w) || !word(&p, w))
                return 0;
            r->max = strtoull(w, NULL, 10);
            cur->nregions++;
        } else {
            if (cur->nkernels == MAX_KERNELS)
                return 0;
            Kernel *k = &cur->kernels[cur->nkernels];
            /* NAME binding K params count:u32 */
            if (!word(&p, k->name) || !word(&p, w) || !word(&p, w))
                return 0;
            k->binding = atoi(w);
            if (!word(&p, w) || !word(&p, w))
                return 0;
            while (word(&p, w)) {
                int is_len = !strncmp(w, "len:", 4), is_use = !strncmp(w, "use:", 4);
                if (is_len || is_use) {
                    int r = find_region(w + 4);
                    int *n = is_len ? &k->nlens : &k->nuses;
                    if (r < 0 || *n == MAX_REGIONS)
                        return 0;
                    (is_len ? k->lens : k->uses)[(*n)++] = r;
                } else if (++k->nparams > MAX_ARGS) {
                    return 0;
                }
            }
            cur->nkernels++;
        }
    }
    return 1;
}

int64_t rux_gpu_build(void) {
    if (!cur || cur->built || !cur->src)
        return -EINVAL;
    if (!read_lines(0) || !read_lines(1))
        return -EINVAL;

    for (int i = 0; i < cur->nregions; i++) {
        Region *r = &cur->regions[i];
        WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT;
        bd.usage = (r->uniform ? WGPUBufferUsage_Uniform : WGPUBufferUsage_Storage) | WGPUBufferUsage_CopyDst |
                   WGPUBufferUsage_CopySrc;
        bd.size = (r->max ? r->max : 1) * 4; /* WebGPU zeroes a new buffer */
        r->buf = wgpuDeviceCreateBuffer(cur->device, &bd);
        r->stage = calloc(r->max ? r->max : 1, 4);
        if (!r->buf || !r->stage)
            return -ENOMEM;
    }

    WGPUShaderSourceWGSL wgsl = WGPU_SHADER_SOURCE_WGSL_INIT;
    wgsl.code = sv(cur->src);
    WGPUShaderModuleDescriptor md = WGPU_SHADER_MODULE_DESCRIPTOR_INIT;
    md.nextInChain = &wgsl.chain;
    WGPUShaderModule module = wgpuDeviceCreateShaderModule(cur->device, &md);
    if (!module || cur->broken)
        return -EIO;

    for (int i = 0; i < cur->nkernels; i++) {
        Kernel *k = &cur->kernels[i];
        char entry[MAX_NAME + 2];
        snprintf(entry, sizeof entry, "k_%s", k->name);
        WGPUComputePipelineDescriptor pd = WGPU_COMPUTE_PIPELINE_DESCRIPTOR_INIT;
        pd.compute.module = module;
        pd.compute.entryPoint = sv(entry);
        k->pipeline = wgpuDeviceCreateComputePipeline(cur->device, &pd);
        if (!k->pipeline || cur->broken) {
            wgpuShaderModuleRelease(module);
            return -EIO;
        }
    }
    wgpuShaderModuleRelease(module);
    cur->built = 1;
    return 0;
}

/* ---------------------------------------------------------------- copies */

int64_t rux_gpu_put(int64_t slot, int64_t i, double v) {
    Region *r = by_slot(slot);
    if (!r || i < 0 || (uint64_t)i >= r->max)
        return -EINVAL;
    r->stage[i] = (float)v;
    return 0;
}

double rux_gpu_get(int64_t slot, int64_t i) {
    Region *r = by_slot(slot);
    if (!r || i < 0 || (uint64_t)i >= r->max)
        return 0;
    return r->stage[i];
}

/* an i32 word of a gpu struct: its bits, in the same stage as the f32 words */
int64_t rux_gpu_puti(int64_t slot, int64_t i, int64_t v) {
    Region *r = by_slot(slot);
    if (!r || i < 0 || (uint64_t)i >= r->max)
        return -EINVAL;
    int32_t x = (int32_t)v;
    memcpy(&r->stage[i], &x, 4);
    return 0;
}

int64_t rux_gpu_geti(int64_t slot, int64_t i) {
    Region *r = by_slot(slot);
    if (!r || i < 0 || (uint64_t)i >= r->max)
        return 0;
    int32_t x;
    memcpy(&x, &r->stage[i], 4);
    return x;
}

/* the first n elements of the stage -> the buffer */
int64_t rux_gpu_write(int64_t slot, int64_t n) {
    Region *r = by_slot(slot);
    if (!r || !cur->built || n < 0 || (uint64_t)n > r->max)
        return -EINVAL;
    if (n)
        wgpuQueueWriteBuffer(cur->queue, r->buf, 0, r->stage, (size_t)n * 4);
    return cur->broken ? -EIO : 0;
}

/* copy `size` bytes of `from` into dst: the copy goes at the end of `enc`, which is submitted and released here */
static int64_t fetch(WGPUCommandEncoder enc, WGPUBuffer from, uint64_t size, void *dst) {
    WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT;
    bd.usage = WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst;
    bd.size = size;
    WGPUBuffer back = wgpuDeviceCreateBuffer(cur->device, &bd);
    if (!back) {
        wgpuCommandEncoderRelease(enc);
        return -ENOMEM;
    }
    wgpuCommandEncoderCopyBufferToBuffer(enc, from, 0, back, 0, size);
    WGPUCommandBuffer cmd = wgpuCommandEncoderFinish(enc, NULL);
    wgpuQueueSubmit(cur->queue, 1, &cmd);
    wgpuCommandBufferRelease(cmd);
    wgpuCommandEncoderRelease(enc);

    Wait wait = {0, NULL};
    WGPUBufferMapCallbackInfo mi = WGPU_BUFFER_MAP_CALLBACK_INFO_INIT;
    mi.mode = WGPUCallbackMode_AllowProcessEvents;
    mi.callback = on_map;
    mi.userdata1 = &wait;
    wgpuBufferMapAsync(back, WGPUMapMode_Read, 0, (size_t)size, mi);
    while (!wait.done)
        wgpuDevicePoll(cur->device, 1, NULL);
    int64_t result = -EIO;
    if (wait.result) {
        const void *data = wgpuBufferGetConstMappedRange(back, 0, (size_t)size);
        if (data) {
            memcpy(dst, data, (size_t)size);
            result = cur->broken ? -EIO : 0;
        }
        wgpuBufferUnmap(back);
    }
    wgpuBufferRelease(back);
    return result;
}

/* the first n elements of the buffer -> the stage */
int64_t rux_gpu_read(int64_t slot, int64_t n) {
    Region *r = by_slot(slot);
    if (!r || !cur->built || n < 0 || (uint64_t)n > r->max)
        return -EINVAL;
    if (!n)
        return cur->broken ? -EIO : 0;
    return fetch(wgpuDeviceCreateCommandEncoder(cur->device, NULL), r->buf, (uint64_t)n * 4, r->stage);
}

/* ---------------------------------------------------------------- the reductions */

/* One pass: dst[i] is the sum, the smallest or the largest of src[64 i .. 64 i + 63], taken in that order; the sum
 * adds from 0, min and max keep the first of equal values. Passes repeat until one value is left. The CPU simulator
 * (rux/rx/gpu.rux) gives the same values. */
#define SUM_BLOCK 64
#define SUM_PASSES 8 /* 64^8 elements, more than a buffer holds */

#define REDUCE_WGSL(FIRST, STEP)                                                                                       \
    "@group(0) @binding(0) var<storage, read> src: array<f32>;\n"                                                     \
    "@group(0) @binding(1) var<storage, read_write> dst: array<f32>;\n"                                               \
    "@group(0) @binding(2) var<uniform> count: vec4<u32>;\n"                                                          \
    "@compute @workgroup_size(64)\n"                                                                                  \
    "fn reduce(@builtin(global_invocation_id) id: vec3<u32>) {\n"                                                     \
    "  let first = id.x * 64u;\n"                                                                                     \
    "  if (first >= count.x) { return; }\n"                                                                           \
    "  let last = min(first + 64u, count.x);\n" FIRST                                                                 \
    "  for (var k = first; k < last; k++) { " STEP " }\n"                                                             \
    "  dst[id.x] = s;\n"                                                                                              \
    "}\n"

static const char *const REDUCTIONS[3] = {
    REDUCE_WGSL("  var s = 0.0;\n", "s = s + src[k];"),
    REDUCE_WGSL("  var s = src[first];\n", "if (src[k] < s) { s = src[k]; }"),
    REDUCE_WGSL("  var s = src[first];\n", "if (src[k] > s) { s = src[k]; }"),
};

static int64_t reduce_pipeline(int op) {
    if (cur->reduce[op])
        return 0;
    WGPUShaderSourceWGSL wgsl = WGPU_SHADER_SOURCE_WGSL_INIT;
    wgsl.code = sv(REDUCTIONS[op]);
    WGPUShaderModuleDescriptor md = WGPU_SHADER_MODULE_DESCRIPTOR_INIT;
    md.nextInChain = &wgsl.chain;
    WGPUShaderModule module = wgpuDeviceCreateShaderModule(cur->device, &md);
    if (!module || cur->broken)
        return -EIO;
    WGPUComputePipelineDescriptor pd = WGPU_COMPUTE_PIPELINE_DESCRIPTOR_INIT;
    pd.compute.module = module;
    pd.compute.entryPoint = sv("reduce");
    cur->reduce[op] = wgpuDeviceCreateComputePipeline(cur->device, &pd);
    wgpuShaderModuleRelease(module);
    return !cur->reduce[op] || cur->broken ? -EIO : 0;
}

/* the reduction of the first n elements of the buffer; rux_gpu_total gives it */
static int64_t reduce(int op, int64_t slot, int64_t n) {
    Region *r = by_slot(slot);
    if (!r || !cur->built || n < 0 || (uint64_t)n > r->max)
        return -EINVAL;
    cur->total = 0;
    if (cur->broken)
        return -EIO;
    if (!n)
        return 0;
    int64_t err = reduce_pipeline(op);
    if (err)
        return err;

    WGPUBuffer temps[SUM_PASSES], counts[SUM_PASSES];
    WGPUBindGroup groups[SUM_PASSES];
    int passes = 0;
    WGPUBindGroupLayout layout = wgpuComputePipelineGetBindGroupLayout(cur->reduce[op], 0);
    WGPUCommandEncoder enc = wgpuDeviceCreateCommandEncoder(cur->device, NULL);
    WGPUComputePassEncoder pass = wgpuCommandEncoderBeginComputePass(enc, NULL);
    wgpuComputePassEncoderSetPipeline(pass, cur->reduce[op]);
    WGPUBuffer from = r->buf;
    uint64_t have = (uint64_t)n;
    do {
        uint64_t next = (have + SUM_BLOCK - 1) / SUM_BLOCK;
        WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT;
        bd.usage = WGPUBufferUsage_Storage | WGPUBufferUsage_CopySrc;
        bd.size = next * 4;
        temps[passes] = wgpuDeviceCreateBuffer(cur->device, &bd);
        bd.usage = WGPUBufferUsage_Uniform | WGPUBufferUsage_CopyDst;
        bd.size = 16;
        counts[passes] = wgpuDeviceCreateBuffer(cur->device, &bd);
        uint32_t block[4] = {(uint32_t)have, 0, 0, 0};
        wgpuQueueWriteBuffer(cur->queue, counts[passes], 0, block, sizeof block);

        WGPUBindGroupEntry e[3];
        WGPUBuffer bound[3] = {from, temps[passes], counts[passes]};
        uint64_t sizes[3] = {have * 4, next * 4, 16};
        for (int i = 0; i < 3; i++) {
            WGPUBindGroupEntry one = WGPU_BIND_GROUP_ENTRY_INIT;
            one.binding = (uint32_t)i;
            one.buffer = bound[i];
            one.size = sizes[i];
            e[i] = one;
        }
        WGPUBindGroupDescriptor gd = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
        gd.layout = layout;
        gd.entryCount = 3;
        gd.entries = e;
        groups[passes] = wgpuDeviceCreateBindGroup(cur->device, &gd);
        wgpuComputePassEncoderSetBindGroup(pass, 0, groups[passes], 0, NULL);
        wgpuComputePassEncoderDispatchWorkgroups(pass, (uint32_t)((next + SUM_BLOCK - 1) / SUM_BLOCK), 1, 1);

        from = temps[passes];
        have = next;
        passes++;
    } while (have > 1 && passes < SUM_PASSES);
    wgpuComputePassEncoderEnd(pass);
    wgpuComputePassEncoderRelease(pass);
    err = fetch(enc, from, 4, &cur->total);
    for (int i = 0; i < passes; i++) {
        wgpuBindGroupRelease(groups[i]);
        wgpuBufferRelease(temps[i]);
        wgpuBufferRelease(counts[i]);
    }
    wgpuBindGroupLayoutRelease(layout);
    return err;
}

int64_t rux_gpu_sum(int64_t slot, int64_t n) {
    return reduce(0, slot, n);
}

int64_t rux_gpu_min(int64_t slot, int64_t n) {
    return reduce(1, slot, n);
}

int64_t rux_gpu_max(int64_t slot, int64_t n) {
    return reduce(2, slot, n);
}

double rux_gpu_total(void) {
    return cur ? cur->total : 0;
}

/* ---------------------------------------------------------------- run */

int64_t rux_gpu_arg(int64_t i, int64_t v) {
    if (!cur || i < 0 || i >= MAX_ARGS)
        return -EINVAL;
    cur->args[i] = (uint32_t)(int32_t)v;
    return 0;
}

int64_t rux_gpu_argf(int64_t i, double v) {
    if (!cur || i < 0 || i >= MAX_ARGS)
        return -EINVAL;
    float f = (float)v;
    memcpy(&cur->args[i], &f, 4);
    return 0;
}

int64_t rux_gpu_len(int64_t slot, int64_t n) {
    Region *r = by_slot(slot);
    if (!r || n < 0 || (uint64_t)n > r->max)
        return -EINVAL;
    r->len = (int32_t)n;
    return 0;
}

int64_t rux_gpu_run(int64_t kernel, int64_t count) {
    if (!cur || !cur->built || kernel < 0 || kernel >= cur->nkernels || count < 0 || count > 65535 * (int64_t)GROUP)
        return -EINVAL;
    if (cur->broken)
        return -EIO;
    if (!count)
        return 0;
    Kernel *k = &cur->kernels[kernel];

    /* the parameter block: count, the parameters, the lengths; a multiple of 16 bytes */
    uint32_t block[1 + MAX_ARGS + MAX_REGIONS + 3];
    int words = 0;
    memset(block, 0, sizeof block);
    block[words++] = (uint32_t)count;
    for (int i = 0; i < k->nparams; i++)
        block[words++] = cur->args[i];
    for (int i = 0; i < k->nlens; i++)
        block[words++] = (uint32_t)cur->regions[k->lens[i]].len;
    words = (words + 3) & ~3;

    WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT;
    bd.usage = WGPUBufferUsage_Uniform | WGPUBufferUsage_CopyDst;
    bd.size = (uint64_t)words * 4;
    WGPUBuffer uniform = wgpuDeviceCreateBuffer(cur->device, &bd);
    if (!uniform)
        return -ENOMEM;
    wgpuQueueWriteBuffer(cur->queue, uniform, 0, block, (size_t)words * 4);

    /* the automatic layout holds only the bindings that the entry point uses */
    WGPUBindGroupEntry entries[MAX_REGIONS];
    for (int i = 0; i < k->nuses; i++) {
        Region *r = &cur->regions[k->uses[i]];
        WGPUBindGroupEntry e = WGPU_BIND_GROUP_ENTRY_INIT;
        e.binding = r->slot;
        e.buffer = r->buf;
        e.size = (r->max ? r->max : 1) * 4;
        entries[i] = e;
    }
    WGPUBindGroupEntry params = WGPU_BIND_GROUP_ENTRY_INIT;
    params.binding = (uint32_t)k->binding;
    params.buffer = uniform;
    params.size = (uint64_t)words * 4;

    WGPUBindGroup groups[2] = {NULL, NULL};
    for (int g = 0; g < 2; g++) {
        /* group 0: the arrays (absent when the kernel uses none); group 1: the parameters */
        if (g == 0 && !k->nuses)
            continue;
        WGPUBindGroupLayout layout = wgpuComputePipelineGetBindGroupLayout(k->pipeline, (uint32_t)g);
        WGPUBindGroupDescriptor gd = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
        gd.layout = layout;
        gd.entryCount = g == 0 ? (size_t)k->nuses : 1;
        gd.entries = g == 0 ? entries : &params;
        groups[g] = wgpuDeviceCreateBindGroup(cur->device, &gd);
        wgpuBindGroupLayoutRelease(layout);
    }

    if (!cur->broken && groups[1]) {
        WGPUCommandEncoder enc = wgpuDeviceCreateCommandEncoder(cur->device, NULL);
        WGPUComputePassEncoder pass = wgpuCommandEncoderBeginComputePass(enc, NULL);
        wgpuComputePassEncoderSetPipeline(pass, k->pipeline);
        for (int g = 0; g < 2; g++)
            if (groups[g])
                wgpuComputePassEncoderSetBindGroup(pass, (uint32_t)g, groups[g], 0, NULL);
        wgpuComputePassEncoderDispatchWorkgroups(pass, (uint32_t)((count + GROUP - 1) / GROUP), 1, 1);
        wgpuComputePassEncoderEnd(pass);
        WGPUCommandBuffer cmd = wgpuCommandEncoderFinish(enc, NULL);
        wgpuQueueSubmit(cur->queue, 1, &cmd);
        /* wait, so that an error belongs to this run */
        wgpuDevicePoll(cur->device, 1, NULL);
        wgpuCommandBufferRelease(cmd);
        wgpuComputePassEncoderRelease(pass);
        wgpuCommandEncoderRelease(enc);
    }
    for (int g = 0; g < 2; g++)
        if (groups[g])
            wgpuBindGroupRelease(groups[g]);
    wgpuBufferRelease(uniform);
    return cur->broken ? -EIO : 0;
}
