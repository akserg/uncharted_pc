/* BB_HEAP_CHECK=<ms> (diagnosis, off unless set): a checker for the heaps of the games' own allocator.
 * The allocator's alloc and free are hooked (runtime_pad.c, "heap check"); at most every <ms> milliseconds (1 = 16 ms)
 * every heap seen so far is walked under the game's own lock, with the rules of the validator the game
 * carries (U3 0xd9ca60):
 *   heap:  +0x00 a list node (next at +0x10, prev at +0x18), +0x20 base, +0x28 size (u32), +0x44 id,
 *          +0x50 lock (0 free, -1 held)
 *   block: +0 the previous block's size word (or the sentinel), +4 size (negative: in use), +8 id;
 *          the next block is |size| further; the last one has the sentinel as its size.
 *          A free block keeps its list links at +0x10 (next) and +0x18 (prev).
 * Memory is read through the backing view, so no GPU page protection is touched. The first time a heap
 * is found broken, the bytes then and at the last good walk are printed with every write the GPU
 * emulation made there since (bbport_write_log.h). */
#include "runtime.h"
#include <inttypes.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <x86intrin.h>

int runtime_memory_read_backing(uintptr_t address, void *data, uint64_t size);
/* libbbgpu (bbport_write_log.cpp) */
void bbgpu_heap_check_writers(uint64_t begin, uint64_t end, uint64_t since_tsc);
uint32_t bbgpu_guest_frame(void);
uint64_t bbgpu_heap_check_logged(void);

enum { SENTINEL = 0x4ababeef, MAX_HEAPS = 32, MAX_BLOCKS = 1 << 20, MAX_REPORTS = 40 };

typedef struct { uint64_t address; uint32_t tag, size, id, pad; uint64_t next, prev; } Block;
typedef struct {
    uint64_t address, base, size;
    uint32_t id;
    Block *good, *now;
    size_t good_count, good_capacity, now_capacity;
    uint64_t good_tsc, good_ms, bad_block;
    uint32_t good_frame;
    int dead;
} Heap;

static Heap heaps[MAX_HEAPS];
static size_t heap_count;
static pthread_mutex_t check_mutex=PTHREAD_MUTEX_INITIALIZER;
static uint64_t last_check, last_stats, walks, walk_ns, reports, corruptions, lock_busy;

int runtime_heap_check_ms(void) {
    static int ms=-1;
    if (ms<0) {
        const char *env=getenv("BB_HEAP_CHECK");
        ms=env ? atoi(env) : 0;
        if (ms==1) ms=16;
        if (ms<0) ms=0;
    }
    return ms;
}

static uint64_t monotonic_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC,&t);
    return (uint64_t)t.tv_sec*1000000000u+(uint64_t)t.tv_nsec;
}

static int peek(uint64_t address, void *data, uint64_t size) {
    return runtime_memory_read_backing((uintptr_t)address,data,size);
}
/* The heap objects the hook hands over can lie in the image (no backing view): read where the guest does. */
static int peek_object(uint64_t address, void *data, uint64_t size) {
    if (runtime_memory_read_backing((uintptr_t)address,data,size)) return 1;
    if (address<0x10000 || address>=0x100000000ull) return 0;
    memcpy(data,(const void *)(uintptr_t)address,size);
    return 1;
}

static void dump_bytes(const char *what, uint64_t begin, uint64_t end) {
    for (uint64_t at=begin; at<end; at+=16) {
        uint32_t w[4];
        if (!peek(at,w,16)) continue;
        printf("HEAP CHECK:   %s %#" PRIx64 ": %08x %08x %08x %08x\n",what,at,w[0],w[1],w[2],w[3]);
    }
}

static const Block *last_good(const Heap *h, uint64_t address) {
    size_t lo=0, hi=h->good_count;
    while (lo<hi) {                                     /* the last block at or below address */
        const size_t mid=(lo+hi)/2;
        if (h->good[mid].address<=address) lo=mid+1; else hi=mid;
    }
    return lo ? &h->good[lo-1] : NULL;
}

/* `block` is the block whose header or links are wrong, `field` the address of the wrong bytes. */
static void report(Heap *h, uint64_t block, uint64_t field, const char *what, uint64_t found, uint64_t expected) {
    if (h->bad_block==block) return;                    /* reported already, and still broken */
    h->bad_block=block;
    ++corruptions;
    if (++reports>MAX_REPORTS) return;
    printf("HEAP CHECK: corruption %" PRIu64 ": heap %#" PRIx64 " (base %#" PRIx64 " +%#" PRIx64 ", id %#x), block "
           "%#" PRIx64 ": %s at %#" PRIx64 ": %#" PRIx64 ", expected %#" PRIx64 "; frame %u, last good walk "
           "%.3f s ago (frame %u)\n",
           corruptions,h->address,h->base,h->size,h->id,block,what,field,found,expected,bbgpu_guest_frame(),
           h->good_tsc ? (monotonic_ns()/1000000u-h->good_ms)/1e3 : -1.0,h->good_frame);
    const Block *g=last_good(h,field);
    if (g) printf("HEAP CHECK:   at the last good walk %#" PRIx64 " lay in the block %#" PRIx64 " (+%#" PRIx64 "): "
                  "tag %08x size %08x id %08x next %#" PRIx64 " prev %#" PRIx64 "\n",
                  field,g->address,field-g->address,g->tag,g->size,g->id,g->next,g->prev);
    dump_bytes("now",(block & ~15ull)-0x40,(block & ~15ull)+0x60);
    bbgpu_heap_check_writers((field & ~15ull)-0x40,(field & ~15ull)+0x40,h->good_tsc);
    fflush(stdout);
}

/* 1 when the heap is whole. Called with the heap's lock held. */
static int walk(Heap *h, size_t *count) {
    size_t n=0;
    uint32_t previous=SENTINEL;
    const uint64_t end=h->base+h->size;
    for (uint64_t at=h->base;;) {
        uint32_t w[4]={0};
        if (!peek(at,w,16)) { report(h,at,at,"unreadable block",0,0); return 0; }
        /* The game zeroes a heap it sets up anew, outside the lock: not a heap at the moment. */
        if (at==h->base && !(w[0]|w[1]|w[2]|w[3])) return 0;
        if (w[0]!=SENTINEL && w[0]!=previous) { report(h,at,at,"boundary tag",w[0],previous); return 0; }
        if (w[1]==SENTINEL) break;
        const int32_t size=(int32_t)w[1];
        const uint64_t bytes=(uint64_t)(size<0 ? -(int64_t)size : size);
        if (bytes<0x10 || (bytes & 3) || at+bytes>end) { report(h,at,at+4,"block size",w[1],0); return 0; }
        if (w[2]!=h->id) { report(h,at,at+8,"heap id",w[2],h->id); return 0; }
        if (n==h->now_capacity) {
            h->now_capacity=h->now_capacity ? h->now_capacity*2 : 1024;
            h->now=realloc(h->now,h->now_capacity*sizeof(Block));
            if (!h->now) abort();
        }
        Block *b=&h->now[n];
        *b=(Block){at,w[0],w[1],w[2],0,0,0};
        if (size>0) {
            uint64_t links[2], back=0;
            peek(at+0x10,links,16);
            b->next=links[0]; b->prev=links[1];
            /* the next node's prev and the previous node's next point back at this block */
            if (!peek_object(links[0]+0x18,&back,8) || back!=at) { report(h,at,at+0x10,"free list next",links[0],0); return 0; }
            back=0;
            if (!peek_object(links[1]+0x10,&back,8) || back!=at) { report(h,at,at+0x18,"free list prev",links[1],0); return 0; }
        }
        if (++n==MAX_BLOCKS) return 0;
        previous=w[1];
        at+=bytes;
    }
    *count=n;
    return 1;
}

static void check_heaps(void) {
    for (size_t i=0;i<heap_count;++i) {
        Heap *h=&heaps[i];
        uint64_t base=0; uint32_t size=0, id=0;
        if (h->dead || !peek_object(h->address+0x20,&base,8) || !peek_object(h->address+0x28,&size,4) ||
            !peek_object(h->address+0x44,&id,4) || base!=h->base || size!=h->size || id!=h->id) continue;
        uint64_t *lock=(uint64_t *)(uintptr_t)(h->address+0x50), expected=0;
        if (!__atomic_compare_exchange_n(lock,&expected,~0ull,0,__ATOMIC_ACQUIRE,__ATOMIC_RELAXED)) { ++lock_busy; continue; }
        const uint64_t tsc=__rdtsc(), start=monotonic_ns();
        size_t count=0;
        const int whole=walk(h,&count);
        __atomic_exchange_n(lock,0,__ATOMIC_RELEASE);
        ++walks; walk_ns+=monotonic_ns()-start;
        if (whole) {
            Block *t=h->good; h->good=h->now; h->now=t;
            size_t c=h->good_capacity; h->good_capacity=h->now_capacity; h->now_capacity=c;
            h->good_count=count;
            h->good_tsc=tsc; h->good_ms=start/1000000u; h->good_frame=bbgpu_guest_frame();
            h->bad_block=0;
        }
    }
}

void runtime_heap_check_on_call(uint64_t address) {
    const int ms=runtime_heap_check_ms();
    if (!ms || pthread_mutex_trylock(&check_mutex)) return;
    uint64_t base=0; uint32_t size=0, id=0;
    size_t i=0;
    while (i<heap_count && heaps[i].address!=address) ++i;
    if ((i==heap_count || heaps[i].dead) && peek_object(address+0x20,&base,8) && peek_object(address+0x28,&size,4) &&
        peek_object(address+0x44,&id,4) && base && size>=0x1000 && i<MAX_HEAPS) {
        heaps[i]=(Heap){.address=address,.base=base,.size=size,.id=id};
        if (i==heap_count) ++heap_count;
        printf("HEAP CHECK: heap %#" PRIx64 ": base %#" PRIx64 " +%#x, id %#x\n",address,base,size,id);
    } else if (i<heap_count && peek_object(address+0x20,&base,8) && peek_object(address+0x28,&size,4) && peek_object(address+0x44,&id,4) &&
               (base!=heaps[i].base || size!=heaps[i].size || id!=heaps[i].id)) {
        /* the same heap object set up anew */
        heaps[i].base=base; heaps[i].size=size; heaps[i].id=id;
        heaps[i].good_count=0; heaps[i].good_tsc=0; heaps[i].bad_block=0;
    }
    if (i==heap_count || heaps[i].dead) {                /* not taken in: say why, once per address */
        static uint64_t seen[64]; static size_t seen_count;
        size_t k=0;
        while (k<seen_count && seen[k]!=address) ++k;
        if (k==seen_count && seen_count<64) {
            seen[seen_count++]=address;
            printf("HEAP CHECK: not a heap: %#" PRIx64 " base %#" PRIx64 " size %#x id %#x\n",address,base,size,id);
        }
    }
    const uint64_t now=monotonic_ns();
    if (now-last_check>=(uint64_t)ms*1000000u) {
        check_heaps();
        last_check=monotonic_ns();
        if (now-last_stats>=30000000000ull) {
            size_t blocks=0;
            for (size_t k=0;k<heap_count;++k) blocks+=heaps[k].good_count;
            if (last_stats) printf("HEAP CHECK: %zu heaps, %zu blocks; %" PRIu64 " walks, %.0f us each, %.2f%% of the "
                                   "time; lock busy %" PRIu64 " times; %" PRIu64 " corruptions; frame %u, %" PRIu64 " GPU-side writes logged\n",
                                   heap_count,blocks,walks,walks ? walk_ns/1e3/walks : 0.0,
                                   walk_ns*100.0/(now-last_stats),lock_busy,corruptions,bbgpu_guest_frame(),bbgpu_heap_check_logged());
            fflush(stdout);
            last_stats=now; walks=0; walk_ns=0;
        }
    }
    pthread_mutex_unlock(&check_mutex);
}
