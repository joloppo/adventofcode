// Memory latency on Apple Silicon: clock, load latency by working-set size,
// store-to-load round trip, system call and first-touch page fault.
// Build: clang -O2 -o tmp/memory_latency scripts/memory_latency.c
// Run:   ./tmp/memory_latency [max_size_mb]   (default 4096)

#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <time.h>

#define LINE_BYTES 128           // hw.cachelinesize on Apple Silicon
#define PAGE_BYTES 16384         // hw.pagesize
#define MINIMUM_SECONDS 0.25     // per measurement, long enough to hide timer noise
#define MINIMUM_LOADS 50000000ULL

static uint64_t time_now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

// A random 64-bit generator; quality only needs to defeat the prefetchers.
static uint64_t random_state = 0x9E3779B97F4A7C15ULL;
static uint64_t random_next(void) {
  random_state ^= random_state << 13;
  random_state ^= random_state >> 7;
  random_state ^= random_state << 17;
  return random_state;
}

// 100 dependent adds per pass. Each add needs the result of the one before,
// so the chain runs at 1 add per cycle and gives the clock frequency.
static double clock_cycles_per_ns(void) {
  const uint64_t pass_count = 20000000;
  double best = 0;
  for (int attempt = 0; attempt < 5; attempt++) {
    uint64_t value = 0, pass = pass_count;
    uint64_t start = time_now_ns();
    __asm__ volatile(
        "1:\n"
        ".rept 100\n"
        "add %0, %0, #1\n"
        ".endr\n"
        "subs %1, %1, #1\n"
        "b.ne 1b\n"
        : "+r"(value), "+r"(pass));
    double elapsed = (double)(time_now_ns() - start);
    double rate = (double)(pass_count * 100) / elapsed;
    if (rate > best) best = rate;
  }
  return best;
}

// Store a value, load it back, use it for the next store: the store buffer
// forwards the value, so this is the store-to-load forwarding round trip.
static double store_load_ns(void) {
  const uint64_t pass_count = 20000000;
  uint64_t slot = 0;
  double best = 1e9;
  for (int attempt = 0; attempt < 5; attempt++) {
    uint64_t value = 1, pass = pass_count;
    uint64_t *address = &slot;
    uint64_t start = time_now_ns();
    __asm__ volatile(
        "1:\n"
        ".rept 10\n"
        "str %0, [%2]\n"
        "ldr %0, [%2]\n"
        ".endr\n"
        "subs %1, %1, #1\n"
        "b.ne 1b\n"
        : "+r"(value), "+r"(pass)
        : "r"(address)
        : "memory");
    double per = (double)(time_now_ns() - start) / (double)(pass_count * 10);
    if (per < best) best = per;
  }
  return best;
}

static void order_shuffle(uint32_t *order, size_t count) {
  for (size_t index = count - 1; index > 0; index--) {
    size_t other = random_next() % (index + 1);
    uint32_t swap = order[index]; order[index] = order[other]; order[other] = swap;
  }
}

// Link nodes of the buffer into 1 random cycle, so each load address
// depends on the load before and no prefetcher can guess it.
// CHASE_RANDOM: every line of the buffer is a node. Large sizes also miss
// the TLB (16 KB pages).
// CHASE_PAGE_STRIDE: 1 node per 16 KB page, at a random line in the page.
// The data is small (128 bytes per page), but each load needs a new page
// translation, so the steps show the TLB reach, not the cache size.
enum chase_kind { CHASE_RANDOM, CHASE_PAGE_STRIDE };

static void **chase_build(size_t size_bytes, enum chase_kind kind) {
  size_t lines_per_page = PAGE_BYTES / LINE_BYTES;
  size_t node_count = kind == CHASE_RANDOM ? size_bytes / LINE_BYTES : size_bytes / PAGE_BYTES;
  char *buffer = mmap(NULL, size_bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  if (buffer == MAP_FAILED) { perror("mmap"); exit(1); }
  uint32_t *order = malloc(node_count * sizeof(uint32_t));
  for (size_t index = 0; index < node_count; index++) order[index] = (uint32_t)index;
  order_shuffle(order, node_count);
  // Byte offset of each node: its line, or its page plus a random line, so
  // the nodes do not all fall into the same cache set.
  for (size_t index = 0; index < node_count; index++) {
    size_t node = order[index];
    size_t next = order[(index + 1) % node_count];
    size_t node_offset = kind == CHASE_RANDOM ? node * LINE_BYTES
                         : node * PAGE_BYTES + (node * 37 % lines_per_page) * LINE_BYTES;
    size_t next_offset = kind == CHASE_RANDOM ? next * LINE_BYTES
                         : next * PAGE_BYTES + (next * 37 % lines_per_page) * LINE_BYTES;
    *(void **)(buffer + node_offset) = buffer + next_offset;
  }
  free(order);
  return (void **)buffer;
}

static void **chase_run(void **pointer, uint64_t load_count) {
  for (uint64_t index = 0; index < load_count; index += 16) {
#define STEP pointer = (void **)*pointer;
    STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP STEP
#undef STEP
  }
  return pointer;
}

static double chase_ns_per_load(size_t size_bytes, enum chase_kind kind) {
  void **buffer = chase_build(size_bytes, kind);
  // Node 0 is at byte offset 0 in both kinds, so the chase starts there.
  void **pointer = buffer;
  size_t node_count = kind == CHASE_RANDOM ? size_bytes / LINE_BYTES : size_bytes / PAGE_BYTES;
  // Warm up: 1 full cycle brings the lines into the caches and maps the TLB.
  pointer = chase_run(pointer, (node_count + 15) & ~15ULL);
  uint64_t chunk = 1 << 20, loads = 0;
  uint64_t start = time_now_ns(), elapsed;
  do {
    pointer = chase_run(pointer, chunk);
    loads += chunk;
    elapsed = time_now_ns() - start;
  } while (loads < MINIMUM_LOADS && elapsed < MINIMUM_SECONDS * 1e9);
  // Keep the result alive so the compiler cannot remove the chase.
  if (pointer == NULL) puts("");
  munmap(buffer, size_bytes);
  return (double)elapsed / (double)loads;
}

// syscall() is deprecated on macOS, so call the kernel directly with svc.
// getppid is not cached in user space, so each call enters the kernel.
static double system_call_ns(void) {
  const uint64_t call_count = 2000000;
  double best = 1e9;
  for (int attempt = 0; attempt < 3; attempt++) {
    uint64_t start = time_now_ns();
    for (uint64_t index = 0; index < call_count; index++) {
      register uint64_t result __asm__("x0");
      __asm__ volatile("mov x16, %1\n svc #0x80" : "=r"(result) : "i"(SYS_getppid) : "x16", "x1", "memory", "cc");
      (void)result;
    }
    double per = (double)(time_now_ns() - start) / (double)call_count;
    if (per < best) best = per;
  }
  return best;
}

// Write 1 byte into each new 16 KB page: each write is a page fault that
// gets a zeroed page from the kernel.
static double page_fault_ns(void) {
  const size_t size_bytes = 1ULL << 30;
  double best = 1e9;
  for (int attempt = 0; attempt < 3; attempt++) {
    volatile char *buffer = mmap(NULL, size_bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    uint64_t start = time_now_ns();
    for (size_t offset = 0; offset < size_bytes; offset += PAGE_BYTES) buffer[offset] = 1;
    double per = (double)(time_now_ns() - start) / (double)(size_bytes / PAGE_BYTES);
    munmap((void *)buffer, size_bytes);
    if (per < best) best = per;
  }
  return best;
}

int main(int argument_count, char **arguments) {
  // Ask for a performance core: the scheduler puts this QoS class there.
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
  size_t size_max_mb = argument_count > 1 ? strtoull(arguments[1], NULL, 10) : 4096;

  double cycles_per_ns = clock_cycles_per_ns();
  printf("clock_ghz %.3f\n", cycles_per_ns);
  double round_trip = store_load_ns();
  printf("store_load_ns %.3f cycles %.2f\n", round_trip, round_trip * cycles_per_ns);
  double call = system_call_ns();
  printf("syscall_getppid_ns %.1f cycles %.0f\n", call, call * cycles_per_ns);
  double fault = page_fault_ns();
  printf("page_fault_16k_ns %.1f cycles %.0f\n", fault, fault * cycles_per_ns);

  printf("random_chase\n%10s %10s %8s\n", "size_kb", "ns_load", "cycles");
  // Quarter steps (x 2^0.25) from 1 MB to 256 MB, where the L2, SLC and TLB
  // steps are; powers of 2 elsewhere.
  size_t size_max = size_max_mb * 1024 * 1024;
  for (size_t size = 16 * 1024; size <= size_max;) {
    double per = chase_ns_per_load(size, CHASE_RANDOM);
    printf("%10zu %10.2f %8.1f\n", size / 1024, per, per * cycles_per_ns);
    fflush(stdout);
    size_t octave = 1;
    while (octave * 2 <= size) octave *= 2;
    int quarter_steps = octave >= (1u << 20) && octave < (256u << 20);
    if (!quarter_steps) { size = octave * 2; continue; }
    size_t next = (size_t)((double)size * 1.189207115);
    next = (next + PAGE_BYTES / 2) / PAGE_BYTES * PAGE_BYTES;
    if (next >= octave * 2 * 0.95) next = octave * 2;
    size = next;
  }

  // TLB reach: span = pages x 16 KB, data = pages x 128 bytes.
  printf("page_stride_chase\n%10s %10s %10s %10s %8s\n", "pages", "span_kb", "data_kb", "ns_load", "cycles");
  // Start at 32 pages: a cycle of only 16 loads is short enough for the
  // core to predict the addresses (0.6 cycles per load measured).
  for (size_t page_count = 32; page_count <= 65536; page_count *= 2) {
    double per = chase_ns_per_load(page_count * PAGE_BYTES, CHASE_PAGE_STRIDE);
    printf("%10zu %10zu %10zu %10.2f %8.1f\n", page_count, page_count * PAGE_BYTES / 1024,
           page_count * LINE_BYTES / 1024, per, per * cycles_per_ns);
    fflush(stdout);
  }
  return 0;
}
