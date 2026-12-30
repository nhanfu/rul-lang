/* rux/gpu/host/rux_gpu_vk.c: the C bridge between a Rux program built with `--gpu=vulkan` and Vulkan
 * (doc/design/gpu-rux.md, "SPIR-V").
 *
 * The functions and their meaning are those of rux_gpu.c (the host of `--gpu=wgpu`), plus rux_gpu_spv, which sends the
 * SPIR-V module that the compiler wrote, byte by byte; the module goes to the driver unchanged. The WGSL text is sent
 * too, and only its comment lines are read, which say which arrays and kernels the module holds:
 *
 *   // region NAME slot S ro|rw|uniform max M     (M in 4-byte words)
 *   // kernel NAME binding K params count:u32 A:i32 B:f32 len:ARRAY use:ARRAY
 *
 * Kernel NAME is the entry point k_NAME; its arrays are in descriptor set 0 at their slots, its parameters in set 1 at
 * binding K. Needs Vulkan 1.1 and 256 invocations in a workgroup, which every desktop GPU has.
 * Errors are negative errno values. One thread at a time: the functions work on the context that rux_gpu_use
 * (or rux_gpu_open) chose.
 */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <vulkan/vulkan.h>

#include "reduce_spv.h"

#define MAX_CTX 1 /* the data of a gpu region belongs to the program: one device at a time */
#define MAX_REGIONS 64
#define MAX_KERNELS 32
#define MAX_ARGS 16 /* parameters of a kernel */
#define MAX_NAME 128
#define GROUP 256 /* LocalSize of every kernel */
#define PARAM_WORDS (1 + MAX_ARGS + MAX_REGIONS + 3)

typedef struct {
    VkBuffer buf;
    VkDeviceMemory mem;
    VkDeviceSize size;
    void *map; /* NULL for memory of the device */
} Buffer;

typedef struct {
    char name[MAX_NAME];
    uint32_t slot;
    uint64_t max;
    int uniform; /* a uniform buffer, not a storage one */
    Buffer dev;  /* on the device */
    Buffer copy; /* the host side of a transfer */
    float *stage; /* what the program reads and writes, max elements */
    int32_t len;  /* the length the program gave for len(name) */
} Region;

typedef struct {
    char name[MAX_NAME];
    int binding;
    int nparams;
    int nlens, lens[MAX_REGIONS]; /* region indexes, in the order of the uniform block */
    int nuses, uses[MAX_REGIONS];
    VkDescriptorSetLayout sets[2];
    VkPipelineLayout layout;
    VkPipeline pipeline;
    VkDescriptorSet desc[2];
    Buffer params;
} Kernel;

typedef struct {
    int open, built, broken;
    VkInstance instance;
    VkPhysicalDevice physical;
    VkPhysicalDeviceMemoryProperties memory;
    VkDevice device;
    VkQueue queue;
    VkCommandPool commands;
    VkCommandBuffer cmd;
    VkFence fence;
    VkDescriptorPool pool;
    char *src;
    size_t src_len, src_cap;
    uint8_t *spv;
    size_t spv_len, spv_cap;
    Region regions[MAX_REGIONS];
    int nregions;
    Kernel kernels[MAX_KERNELS];
    int nkernels;
    uint32_t args[MAX_ARGS];
    /* the reductions, made at their first use */
    VkDescriptorSetLayout reduce_set;
    VkPipelineLayout reduce_layout;
    VkPipeline reduce[3];
    float total; /* the last result */
} Ctx;

static Ctx contexts[MAX_CTX];
static Ctx *cur;

/* a failed call: say which, and give the errno */
static int64_t failed(const char *what, VkResult r) {
    fprintf(stderr, "rux_gpu: %s: VkResult %d\n", what, (int)r);
    if (r == VK_ERROR_OUT_OF_HOST_MEMORY || r == VK_ERROR_OUT_OF_DEVICE_MEMORY)
        return -ENOMEM;
    if (cur)
        cur->broken = 1;
    return -EIO;
}

#define TRY(call)                        \
    do {                                 \
        VkResult r_ = (call);            \
        if (r_ != VK_SUCCESS)            \
            return failed(#call, r_);    \
    } while (0)

/* ---------------------------------------------------------------- buffers */

static int memory_type(uint32_t bits, VkMemoryPropertyFlags want) {
    for (uint32_t i = 0; i < cur->memory.memoryTypeCount; i++)
        if ((bits & (1u << i)) && (cur->memory.memoryTypes[i].propertyFlags & want) == want)
            return (int)i;
    return -1;
}

static void free_buffer(Buffer *b) {
    if (b->buf)
        vkDestroyBuffer(cur->device, b->buf, NULL);
    if (b->mem)
        vkFreeMemory(cur->device, b->mem, NULL); /* also unmaps */
    memset(b, 0, sizeof *b);
}

/* host: mapped memory the host reads and writes; else memory of the device */
static int64_t make_buffer(Buffer *b, VkDeviceSize size, VkBufferUsageFlags usage, int host) {
    memset(b, 0, sizeof *b);
    b->size = size;
    VkBufferCreateInfo bi = {.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = size, .usage = usage};
    TRY(vkCreateBuffer(cur->device, &bi, NULL, &b->buf));
    VkMemoryRequirements need;
    vkGetBufferMemoryRequirements(cur->device, b->buf, &need);
    VkMemoryPropertyFlags visible = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    int type;
    if (host) {
        /* cached memory reads much faster; not every device has it */
        type = memory_type(need.memoryTypeBits, visible | VK_MEMORY_PROPERTY_HOST_CACHED_BIT);
        if (type < 0)
            type = memory_type(need.memoryTypeBits, visible);
    } else {
        type = memory_type(need.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        if (type < 0)
            type = memory_type(need.memoryTypeBits, 0);
    }
    if (type < 0)
        return -ENOMEM;
    VkMemoryAllocateInfo ai = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = need.size, .memoryTypeIndex = (uint32_t)type};
    TRY(vkAllocateMemory(cur->device, &ai, NULL, &b->mem));
    TRY(vkBindBufferMemory(cur->device, b->buf, b->mem, 0));
    if (host)
        TRY(vkMapMemory(cur->device, b->mem, 0, VK_WHOLE_SIZE, 0, &b->map));
    return 0;
}

/* ---------------------------------------------------------------- commands */

/* every write before is visible to what follows */
static void barrier(VkPipelineStageFlags to, VkAccessFlags access) {
    VkMemoryBarrier b = {.sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER,
                         .srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT,
                         .dstAccessMask = access};
    vkCmdPipelineBarrier(cur->cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, to, 0, 1, &b, 0, NULL, 0, NULL);
}

static int64_t begin(void) {
    VkCommandBufferBeginInfo bi = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
                                   .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    TRY(vkResetCommandBuffer(cur->cmd, 0));
    TRY(vkBeginCommandBuffer(cur->cmd, &bi));
    barrier(VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT);
    return 0;
}

/* submit and wait, so that an error belongs to this operation */
static int64_t submit(void) {
    barrier(VK_PIPELINE_STAGE_HOST_BIT, VK_ACCESS_HOST_READ_BIT);
    TRY(vkEndCommandBuffer(cur->cmd));
    VkSubmitInfo si = {.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cur->cmd};
    TRY(vkResetFences(cur->device, 1, &cur->fence));
    TRY(vkQueueSubmit(cur->queue, 1, &si, cur->fence));
    TRY(vkWaitForFences(cur->device, 1, &cur->fence, VK_TRUE, UINT64_MAX));
    return 0;
}

/* ---------------------------------------------------------------- open and close */

static void release(Ctx *c) {
    cur = c;
    if (c->device) {
        vkDeviceWaitIdle(c->device);
        for (int i = 0; i < c->nregions; i++) {
            free_buffer(&c->regions[i].dev);
            free_buffer(&c->regions[i].copy);
        }
        for (int i = 0; i < c->nkernels; i++) {
            Kernel *k = &c->kernels[i];
            if (k->pipeline)
                vkDestroyPipeline(c->device, k->pipeline, NULL);
            if (k->layout)
                vkDestroyPipelineLayout(c->device, k->layout, NULL);
            for (int s = 0; s < 2; s++)
                if (k->sets[s])
                    vkDestroyDescriptorSetLayout(c->device, k->sets[s], NULL);
            free_buffer(&k->params);
        }
        for (int i = 0; i < 3; i++)
            if (c->reduce[i])
                vkDestroyPipeline(c->device, c->reduce[i], NULL);
        if (c->reduce_layout)
            vkDestroyPipelineLayout(c->device, c->reduce_layout, NULL);
        if (c->reduce_set)
            vkDestroyDescriptorSetLayout(c->device, c->reduce_set, NULL);
        if (c->pool)
            vkDestroyDescriptorPool(c->device, c->pool, NULL);
        if (c->fence)
            vkDestroyFence(c->device, c->fence, NULL);
        if (c->commands)
            vkDestroyCommandPool(c->device, c->commands, NULL);
        vkDestroyDevice(c->device, NULL);
    }
    if (c->instance)
        vkDestroyInstance(c->instance, NULL);
    for (int i = 0; i < c->nregions; i++)
        free(c->regions[i].stage);
    free(c->src);
    free(c->spv);
    memset(c, 0, sizeof *c);
}

/* a discrete GPU first, then an integrated one, and software last */
static int rank(VkPhysicalDeviceType t) {
    switch (t) {
    case VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU:
        return 4;
    case VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU:
        return 3;
    case VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU:
        return 2;
    default:
        return 1;
    }
}

static int compute_family(VkPhysicalDevice d) {
    VkQueueFamilyProperties f[16];
    uint32_t n = 16;
    vkGetPhysicalDeviceQueueFamilyProperties(d, &n, f);
    for (uint32_t i = 0; i < n; i++)
        if (f[i].queueFlags & VK_QUEUE_COMPUTE_BIT)
            return (int)i;
    return -1;
}

static int64_t init(Ctx *c) {
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_1};
    VkInstanceCreateInfo ii = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app};
    if (vkCreateInstance(&ii, NULL, &c->instance) != VK_SUCCESS)
        return -ENODEV;

    VkPhysicalDevice list[16];
    uint32_t n = 16;
    VkResult found = vkEnumeratePhysicalDevices(c->instance, &n, list);
    if (found != VK_SUCCESS && found != VK_INCOMPLETE)
        return -ENODEV;
    int best = 0, family = -1;
    VkPhysicalDeviceProperties chosen;
    memset(&chosen, 0, sizeof chosen);
    for (uint32_t i = 0; i < n; i++) {
        VkPhysicalDeviceProperties p;
        vkGetPhysicalDeviceProperties(list[i], &p);
        int q = compute_family(list[i]);
        if (p.apiVersion < VK_API_VERSION_1_1 || q < 0 || p.limits.maxComputeWorkGroupSize[0] < GROUP ||
            p.limits.maxComputeWorkGroupInvocations < GROUP)
            continue;
        if (rank(p.deviceType) > best) {
            best = rank(p.deviceType);
            family = q;
            c->physical = list[i];
            chosen = p;
        }
    }
    if (!best)
        return -ENODEV;
    if (getenv("RUX_GPU_INFO"))
        fprintf(stderr, "rux_gpu: %s: %s\n",
                chosen.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU ? "adapter (software, on the CPU)" : "adapter",
                chosen.deviceName);
    vkGetPhysicalDeviceMemoryProperties(c->physical, &c->memory);

    float priority = 1;
    VkDeviceQueueCreateInfo qi = {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
                                  .queueFamilyIndex = (uint32_t)family,
                                  .queueCount = 1,
                                  .pQueuePriorities = &priority};
    /* the compiler proves every index; this keeps a wrong one inside its buffer all the same, as WebGPU does. Every
     * Vulkan device has the feature */
    VkPhysicalDeviceFeatures features = {.robustBufferAccess = VK_TRUE};
    VkDeviceCreateInfo di = {.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
                             .queueCreateInfoCount = 1,
                             .pQueueCreateInfos = &qi,
                             .pEnabledFeatures = &features};
    if (vkCreateDevice(c->physical, &di, NULL, &c->device) != VK_SUCCESS)
        return -ENODEV;
    vkGetDeviceQueue(c->device, (uint32_t)family, 0, &c->queue);

    VkCommandPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
                                  .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
                                  .queueFamilyIndex = (uint32_t)family};
    TRY(vkCreateCommandPool(c->device, &pi, NULL, &c->commands));
    VkCommandBufferAllocateInfo ci = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
                                      .commandPool = c->commands,
                                      .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY,
                                      .commandBufferCount = 1};
    TRY(vkAllocateCommandBuffers(c->device, &ci, &c->cmd));
    VkFenceCreateInfo fi = {.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    TRY(vkCreateFence(c->device, &fi, NULL, &c->fence));
    return 0;
}

int64_t rux_gpu_open(void) {
    int h = 0;
    while (h < MAX_CTX && contexts[h].open)
        h++;
    if (h == MAX_CTX)
        return -EMFILE;
    Ctx *c = &contexts[h];
    memset(c, 0, sizeof *c);
    cur = c;
    int64_t err = init(c);
    if (err) {
        release(c);
        cur = NULL;
        return err;
    }
    c->open = 1;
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

/* ---------------------------------------------------------------- the program */

static int64_t push(void **buf, size_t *len, size_t *cap, int64_t byte) {
    if (*len + 2 > *cap) {
        size_t next = *cap ? *cap * 2 : 4096;
        void *p = realloc(*buf, next);
        if (!p)
            return -ENOMEM;
        *buf = p;
        *cap = next;
    }
    ((char *)*buf)[(*len)++] = (char)byte;
    ((char *)*buf)[*len] = 0;
    return 0;
}

int64_t rux_gpu_src(int64_t byte) {
    if (!cur)
        return -EBADF;
    return push((void **)&cur->src, &cur->src_len, &cur->src_cap, byte);
}

int64_t rux_gpu_spv(int64_t byte) {
    if (!cur)
        return -EBADF;
    return push((void **)&cur->spv, &cur->spv_len, &cur->spv_cap, byte);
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

static int64_t set_layout(const VkDescriptorSetLayoutBinding *b, uint32_t n, VkDescriptorSetLayout *out) {
    VkDescriptorSetLayoutCreateInfo li = {
        .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = n, .pBindings = b};
    TRY(vkCreateDescriptorSetLayout(cur->device, &li, NULL, out));
    return 0;
}

static int64_t pipeline(VkShaderModule module, const char *entry, VkPipelineLayout layout, VkPipeline *out) {
    VkComputePipelineCreateInfo pi = {
        .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
        .stage = {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                  .stage = VK_SHADER_STAGE_COMPUTE_BIT,
                  .module = module,
                  .pName = entry},
        .layout = layout};
    TRY(vkCreateComputePipelines(cur->device, VK_NULL_HANDLE, 1, &pi, NULL, out));
    return 0;
}

static void write_buffer(VkDescriptorSet set, uint32_t binding, VkDescriptorType type, const Buffer *b) {
    VkDescriptorBufferInfo info = {b->buf, 0, b->size};
    VkWriteDescriptorSet w = {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                              .dstSet = set,
                              .dstBinding = binding,
                              .descriptorCount = 1,
                              .descriptorType = type,
                              .pBufferInfo = &info};
    vkUpdateDescriptorSets(cur->device, 1, &w, 0, NULL);
}

static VkDescriptorType region_type(const Region *r) {
    return r->uniform ? VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
}

static int64_t build_kernel(Kernel *k, VkShaderModule module) {
    VkDescriptorSetLayoutBinding b[MAX_REGIONS];
    for (int i = 0; i < k->nuses; i++) {
        Region *r = &cur->regions[k->uses[i]];
        VkDescriptorSetLayoutBinding one = {r->slot, region_type(r), 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL};
        b[i] = one;
    }
    int64_t err = set_layout(b, (uint32_t)k->nuses, &k->sets[0]);
    if (err)
        return err;
    VkDescriptorSetLayoutBinding params = {(uint32_t)k->binding, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1,
                                           VK_SHADER_STAGE_COMPUTE_BIT, NULL};
    err = set_layout(&params, 1, &k->sets[1]);
    if (err)
        return err;
    VkPipelineLayoutCreateInfo li = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 2, .pSetLayouts = k->sets};
    TRY(vkCreatePipelineLayout(cur->device, &li, NULL, &k->layout));
    char entry[MAX_NAME + 2];
    snprintf(entry, sizeof entry, "k_%s", k->name);
    err = pipeline(module, entry, k->layout, &k->pipeline);
    if (err)
        return err;
    err = make_buffer(&k->params, PARAM_WORDS * 4, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, 1);
    if (err)
        return err;
    VkDescriptorSetAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
                                      .descriptorPool = cur->pool,
                                      .descriptorSetCount = 2,
                                      .pSetLayouts = k->sets};
    TRY(vkAllocateDescriptorSets(cur->device, &ai, k->desc));
    for (int i = 0; i < k->nuses; i++) {
        Region *r = &cur->regions[k->uses[i]];
        write_buffer(k->desc[0], r->slot, region_type(r), &r->dev);
    }
    write_buffer(k->desc[1], (uint32_t)k->binding, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, &k->params);
    return 0;
}

static int64_t shader(const uint32_t *code, size_t bytes, VkShaderModule *out) {
    VkShaderModuleCreateInfo mi = {
        .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = bytes, .pCode = code};
    TRY(vkCreateShaderModule(cur->device, &mi, NULL, out));
    return 0;
}

int64_t rux_gpu_build(void) {
    if (!cur || cur->built || !cur->src)
        return -EINVAL;
    if (cur->spv_len < 20 || cur->spv_len % 4) {
        fprintf(stderr, "rux_gpu: no SPIR-V was sent: build the program with --gpu=vulkan\n");
        return -EINVAL;
    }
    if (!read_lines(0) || !read_lines(1))
        return -EINVAL;

    for (int i = 0; i < cur->nregions; i++) {
        Region *r = &cur->regions[i];
        VkDeviceSize size = (r->max ? r->max : 1) * 4;
        VkBufferUsageFlags use = (r->uniform ? VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT : VK_BUFFER_USAGE_STORAGE_BUFFER_BIT) |
                                 VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
        int64_t err = make_buffer(&r->dev, size, use, 0);
        if (!err)
            err = make_buffer(&r->copy, size, VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT, 1);
        if (err)
            return err;
        r->stage = calloc(r->max ? r->max : 1, 4);
        if (!r->stage)
            return -ENOMEM;
    }
    /* a new buffer holds zeros, as in WebGPU and the simulator */
    int64_t err = begin();
    if (err)
        return err;
    for (int i = 0; i < cur->nregions; i++)
        vkCmdFillBuffer(cur->cmd, cur->regions[i].dev.buf, 0, VK_WHOLE_SIZE, 0);
    err = submit();
    if (err)
        return err;

    VkDescriptorPoolSize sizes[2] = {{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, MAX_KERNELS * MAX_REGIONS},
                                     {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, MAX_KERNELS * (MAX_REGIONS + 1)}};
    VkDescriptorPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
                                     .maxSets = 2 * MAX_KERNELS,
                                     .poolSizeCount = 2,
                                     .pPoolSizes = sizes};
    TRY(vkCreateDescriptorPool(cur->device, &pi, NULL, &cur->pool));

    /* the bytes are the module in the order of the file; SPIR-V words are little-endian as this host is. A program that
     * only sums or takes a minimum has no kernel, and a module without an entry point is not valid */
    VkShaderModule module = VK_NULL_HANDLE;
    if (cur->nkernels) {
        uint32_t *code = malloc(cur->spv_len);
        if (!code)
            return -ENOMEM;
        memcpy(code, cur->spv, cur->spv_len);
        err = shader(code, cur->spv_len, &module);
        free(code);
    }
    for (int i = 0; !err && i < cur->nkernels; i++)
        err = build_kernel(&cur->kernels[i], module);
    if (module)
        vkDestroyShaderModule(cur->device, module, NULL);
    if (err)
        return err;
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

/* one copy of `size` bytes between buffers, submitted and waited for */
static int64_t copy(VkBuffer from, VkBuffer to, VkDeviceSize size) {
    int64_t err = begin();
    if (err)
        return err;
    VkBufferCopy region = {0, 0, size};
    vkCmdCopyBuffer(cur->cmd, from, to, 1, &region);
    return submit();
}

/* the first n elements of the stage -> the buffer */
int64_t rux_gpu_write(int64_t slot, int64_t n) {
    Region *r = by_slot(slot);
    if (!r || !cur->built || n < 0 || (uint64_t)n > r->max)
        return -EINVAL;
    if (cur->broken)
        return -EIO;
    if (!n)
        return 0;
    memcpy(r->copy.map, r->stage, (size_t)n * 4);
    return copy(r->copy.buf, r->dev.buf, (VkDeviceSize)n * 4);
}

/* the first n elements of the buffer -> the stage */
int64_t rux_gpu_read(int64_t slot, int64_t n) {
    Region *r = by_slot(slot);
    if (!r || !cur->built || n < 0 || (uint64_t)n > r->max)
        return -EINVAL;
    if (cur->broken)
        return -EIO;
    if (!n)
        return 0;
    int64_t err = copy(r->dev.buf, r->copy.buf, (VkDeviceSize)n * 4);
    if (!err)
        memcpy(r->stage, r->copy.map, (size_t)n * 4);
    return err;
}

/* ---------------------------------------------------------------- the reductions */

/* The shaders of reduce.spvasm: one pass gives dst[i] from src[64 i .. 64 i + 63], in that order. Passes repeat until
 * one value is left, as in rux_gpu.c and the CPU simulator, so the three give the same values. */
#define SUM_BLOCK 64
#define SUM_PASSES 8 /* 64^8 elements, more than a buffer holds */

static const char *const REDUCTIONS[3] = {"reduce_sum", "reduce_min", "reduce_max"};

static int64_t reduce_pipeline(int op) {
    if (cur->reduce[op])
        return 0;
    if (!cur->reduce_layout) {
        VkDescriptorSetLayoutBinding b[3] = {
            {0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL},
            {1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL},
            {2, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL}};
        int64_t err = set_layout(b, 3, &cur->reduce_set);
        if (err)
            return err;
        VkPipelineLayoutCreateInfo li = {
            .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &cur->reduce_set};
        TRY(vkCreatePipelineLayout(cur->device, &li, NULL, &cur->reduce_layout));
    }
    VkShaderModule module;
    int64_t err = shader(REDUCE_SPV, sizeof REDUCE_SPV, &module);
    if (err)
        return err;
    err = pipeline(module, REDUCTIONS[op], cur->reduce_layout, &cur->reduce[op]);
    vkDestroyShaderModule(cur->device, module, NULL);
    return err;
}

typedef struct {
    Buffer temps[SUM_PASSES], counts[SUM_PASSES], back;
    VkDescriptorPool pool;
} Reduction;

static int64_t reduce_passes(Reduction *x, int op, Region *r, uint64_t n) {
    VkDescriptorPoolSize sizes[2] = {{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 2 * SUM_PASSES},
                                     {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, SUM_PASSES}};
    VkDescriptorPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
                                     .maxSets = SUM_PASSES,
                                     .poolSizeCount = 2,
                                     .pPoolSizes = sizes};
    TRY(vkCreateDescriptorPool(cur->device, &pi, NULL, &x->pool));
    int64_t err = make_buffer(&x->back, 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT, 1);
    if (!err)
        err = begin();
    if (err)
        return err;
    vkCmdBindPipeline(cur->cmd, VK_PIPELINE_BIND_POINT_COMPUTE, cur->reduce[op]);
    const Buffer *from = &r->dev;
    Buffer source = r->dev;
    uint64_t have = n;
    int passes = 0;
    do {
        uint64_t next = (have + SUM_BLOCK - 1) / SUM_BLOCK;
        VkBufferUsageFlags use = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT;
        err = make_buffer(&x->temps[passes], next * 4, use, 0);
        if (!err)
            err = make_buffer(&x->counts[passes], 4, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, 1);
        if (err)
            return err;
        uint32_t count = (uint32_t)have;
        memcpy(x->counts[passes].map, &count, 4);
        VkDescriptorSet set;
        VkDescriptorSetAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
                                          .descriptorPool = x->pool,
                                          .descriptorSetCount = 1,
                                          .pSetLayouts = &cur->reduce_set};
        TRY(vkAllocateDescriptorSets(cur->device, &ai, &set));
        source = *from;
        source.size = have * 4;
        write_buffer(set, 0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, &source);
        write_buffer(set, 1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, &x->temps[passes]);
        write_buffer(set, 2, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, &x->counts[passes]);
        vkCmdBindDescriptorSets(cur->cmd, VK_PIPELINE_BIND_POINT_COMPUTE, cur->reduce_layout, 0, 1, &set, 0, NULL);
        vkCmdDispatch(cur->cmd, (uint32_t)((next + SUM_BLOCK - 1) / SUM_BLOCK), 1, 1);
        barrier(VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT,
                VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_TRANSFER_READ_BIT);
        from = &x->temps[passes];
        have = next;
        passes++;
    } while (have > 1 && passes < SUM_PASSES);
    VkBufferCopy one = {0, 0, 4};
    vkCmdCopyBuffer(cur->cmd, from->buf, x->back.buf, 1, &one);
    err = submit();
    if (!err)
        memcpy(&cur->total, x->back.map, 4);
    return err;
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
    Reduction x;
    memset(&x, 0, sizeof x);
    err = reduce_passes(&x, op, r, (uint64_t)n);
    for (int i = 0; i < SUM_PASSES; i++) {
        free_buffer(&x.temps[i]);
        free_buffer(&x.counts[i]);
    }
    free_buffer(&x.back);
    if (x.pool)
        vkDestroyDescriptorPool(cur->device, x.pool, NULL);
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

    /* the parameter block: count, the parameters, the lengths */
    uint32_t block[PARAM_WORDS];
    int words = 0;
    memset(block, 0, sizeof block);
    block[words++] = (uint32_t)count;
    for (int i = 0; i < k->nparams; i++)
        block[words++] = cur->args[i];
    for (int i = 0; i < k->nlens; i++)
        block[words++] = (uint32_t)cur->regions[k->lens[i]].len;
    memcpy(k->params.map, block, sizeof block);

    int64_t err = begin();
    if (err)
        return err;
    vkCmdBindPipeline(cur->cmd, VK_PIPELINE_BIND_POINT_COMPUTE, k->pipeline);
    vkCmdBindDescriptorSets(cur->cmd, VK_PIPELINE_BIND_POINT_COMPUTE, k->layout, 0, 2, k->desc, 0, NULL);
    vkCmdDispatch(cur->cmd, (uint32_t)((count + GROUP - 1) / GROUP), 1, 1);
    return submit();
}
