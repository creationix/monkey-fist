/* core-ffi.c: see core-ffi.h. Written by encantis lib. */
#include <stdlib.h>
#if defined(_WIN32)
#include <windows.h>
#endif
#include "wasm-rt-impl.h"
#include "core.h"
#include "core-ffi.h"

struct core_ffi {
  w2c_core m;
  int32_t trap;
};

/* (A wabt before 1.0.33 has no WASM_RT_THREAD_LOCAL) */
#ifndef WASM_RT_THREAD_LOCAL
#if defined(_MSC_VER)
#define WASM_RT_THREAD_LOCAL __declspec(thread)
#else
#define WASM_RT_THREAD_LOCAL __thread
#endif
#endif

/* The runtime is set up once per process, and once per other thread that
 * calls in. */
static WASM_RT_THREAD_LOCAL int thread_ready;
static void init_process(void) {
  wasm_rt_init();
  thread_ready = 1;
}
#if defined(_WIN32)
static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
static BOOL CALLBACK init_once(PINIT_ONCE o, PVOID a, PVOID* c) {
  (void)o; (void)a; (void)c;
  init_process();
  return TRUE;
}
#else
#include <pthread.h>
static pthread_once_t once = PTHREAD_ONCE_INIT;
#endif
static void ready(void) {
  if (thread_ready) return;
#if defined(_WIN32)
  InitOnceExecuteOnce(&once, init_once, NULL, NULL);
#else
  pthread_once(&once, init_process);
#endif
  if (!thread_ready) {
    wasm_rt_init_thread();
    thread_ready = 1;
  }
}

/* What the runtime set up for this thread (with guard pages,
 * a signal stack). Not done when a thread ends by itself: the runtime
 * keeps that in thread-local storage, which a platform may free first. */
void core_ffi_thread_end(void) {
  if (!thread_ready) return;
  wasm_rt_free_thread();
  thread_ready = 0;
}

/* What instantiating allocated before it trapped (a data or element segment
 * that does not fit). Its memories and tables are allocated one by one, into
 * an instance that starts zeroed, so one with no data was not allocated, and
 * is not freed (wasm2c_core_free() frees each; with guard pages, a wabt that
 * frees a memory that was never mapped unmaps its reservation from address 0). */
static void free_started(w2c_core* m) {
  if (m->w2c_memory.data) wasm_rt_free_memory(&m->w2c_memory);
}

core_ffi* core_ffi_new(void) {
  ready();
  /* volatile: set before wasm_rt_impl_try(), a setjmp, and read after a trap */
  core_ffi* volatile p = calloc(1, sizeof(core_ffi));
  if (!p) return NULL;
  if (wasm_rt_impl_try() != WASM_RT_TRAP_NONE) {
    free_started(&p->m);
    free(p);
    return NULL;
  }
  wasm2c_core_instantiate(&p->m);
  return p;
}

void core_ffi_delete(core_ffi* p) {
  if (!p) return;
  wasm2c_core_free(&p->m);
  free(p);
}

int32_t core_ffi_trap(const core_ffi* p) { return p->trap; }

const char* core_ffi_trap_text(int32_t trap) { return wasm_rt_strerror((wasm_rt_trap_t)trap); }

uint8_t* core_ffi_memory(core_ffi* p) { return w2c_core_memory(&p->m)->data; }

uint64_t core_ffi_memory_size(core_ffi* p) { return w2c_core_memory(&p->m)->size; }

void core_in_reset(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return; /* trapped before: it stays so */
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) w2c_core_in_reset(&p->m);
}

void core_in_push(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return; /* trapped before: it stays so */
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) w2c_core_in_push(&p->m, a0);
}

uint32_t core_out_len(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_out_len(&p->m);
  return r;
}

uint32_t core_out_get(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_out_get(&p->m, a0);
  return r;
}

double core_outf_get(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile double r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_outf_get(&p->m, a0);
  return r;
}

uint32_t core_generate(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_generate(&p->m, a0);
  return r;
}

uint32_t core_generate_spec(core_ffi* p, uint32_t a0, uint32_t a1, uint32_t a2, double a3, uint32_t a4, uint32_t a5, uint32_t a6, uint32_t a7, uint32_t a8, uint32_t a9) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_generate_spec(&p->m, a0, a1, a2, a3, a4, a5, a6, a7, a8, a9);
  return r;
}

double core_measure(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile double r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_measure(&p->m, a0);
  return r;
}

double core_target_challenge(core_ffi* p, double a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile double r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_target_challenge(&p->m, a0);
  return r;
}

double core_win_ceiling(core_ffi* p, double a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile double r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_win_ceiling(&p->m, a0);
  return r;
}

uint32_t core_tap(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_tap(&p->m, a0);
  return r;
}

uint32_t core_all_free(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_all_free(&p->m);
  return r;
}

uint32_t core_replay(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_replay(&p->m);
  return r;
}

void core_frozen(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return; /* trapped before: it stays so */
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) w2c_core_frozen(&p->m);
}

void core_guide(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return; /* trapped before: it stays so */
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) w2c_core_guide(&p->m);
}

void core_wander(core_ffi* p, uint32_t a0, uint32_t a1) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return; /* trapped before: it stays so */
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) w2c_core_wander(&p->m, a0, a1);
}

uint32_t core_knotted(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_knotted(&p->m);
  return r;
}

void core_features(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return; /* trapped before: it stays so */
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) w2c_core_features(&p->m, a0);
}

double core_bench_casual(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile double r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_bench_casual(&p->m, a0);
  return r;
}

uint32_t core_bench_par(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_bench_par(&p->m);
  return r;
}

uint32_t core_bench_solve(core_ffi* p, uint32_t a0) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_bench_solve(&p->m, a0);
  return r;
}

uint32_t core_stack_peak(core_ffi* p) {
  ready();
  if (p->trap != WASM_RT_TRAP_NONE) return 0; /* trapped before: it stays so */
  volatile uint32_t r = 0;
  p->trap = (int32_t)wasm_rt_impl_try();
  if (p->trap == WASM_RT_TRAP_NONE) r = w2c_core_stack_peak(&p->m);
  return r;
}
