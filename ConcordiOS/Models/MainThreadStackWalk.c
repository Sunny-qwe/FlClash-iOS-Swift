/* MainThreadStackWalk.c — frame-pointer backtrace for the
 * main-thread watchdog (v0.2.170; PAC strip fixed v0.2.171).
 *
 * The watchdog (MainThreadWatchdog.swift) suspends the main thread
 * on a stall and reads its PC + LR with thread_get_state. That is
 * only two frames, and on arm64e the LR is a PAC-signed pointer:
 * dladdr on the signed value resolves to garbage (169: the LR
 * 0xe3e1d0192f373a8 dladdr'd to libswiftCore+0xe3e1d00003c33a8, a
 * meaningless offset). Two things Swift cannot do are needed here:
 * stripping the PAC and reading the target thread's stack
 * (vm_read_overwrite is not importable in Swift at all). Both
 * live in this tiny C file, which the app target compiles
 * (ConcordiOS/Models) and Swift calls through the bridging
 * header (ConcordFFI.h).
 *
 * v0.2.171 — the strip is MANUAL MASKING, not ptrauth_strip.
 * 170 used ptrauth_strip, but the shipped binary is arm64, not
 * arm64e, and on an arm64 target that builtin compiles to an
 * identity function: the 170 log's #1 LR (0x423489819d6994c8)
 * still carried its full PAC signature, and the frame-pointer
 * walk died after one frame because the next hop's FP was
 * likewise signed and unreadable. Building the app as arm64e
 * instead is not an option: the Rust staticlibs are built for
 * aarch64-apple-ios (arm64) and the linker refuses arm64
 * objects in an arm64e binary, and Rust has no stable
 * aarch64e-apple-ios target. So the strip clears the signature
 * bits by hand: iOS user space is a 39-bit virtual address
 * space (VM_MAX_ADDRESS = 0x8000000000; the dyld shared cache
 * sits at 0x180000000, the app binary at 0x100000000), and the
 * PAC lives in the bits above it. Masking to 39 bits restores
 * the canonical address. On a pointer that was never signed the
 * high bits are already zero and the mask is a no-op, so it is
 * safe for app-code frames too. Verified on the host against
 * the two observed LRs: 0xe3e1d0192f373a8 -> 0x192f373a8 and
 * 0x423489819d6994c8 -> 0x19d6994c8, both inside the shared
 * cache; an unsigned PC and an app-code address pass through
 * unchanged.
 *
 * The walk follows the frame-pointer chain: on arm64 the frame
 * record at [FP] is [previous FP, saved LR]; on x86_64 the record
 * at [RBP] is the same shape. Each saved LR is PAC-stripped
 * before it is returned, and each saved FP is stripped before it
 * is followed, so the chain continues past signed frames. The
 * walk reads the suspended thread's stack through its task port
 * (same process, so vm_read_overwrite on mach_task_self_()).
 * Any failed read stops the walk — it never crashes, it just
 * returns fewer frames. A return of 0 means "no frames": the
 * Swift caller falls back to [PC, LR].
 *
 * The suspend/resume and the thread-state read stay in Swift
 * (they already work there since 169); this file only walks.
 * Called only from the watchdog's background ping thread, after
 * a stall is detected, with the main thread suspended.
 *
 * v0.2.171 — other threads' stacks: the main thread is usually
 * the one WAITING on a lock, while the thread HOLDING the lock
 * is another thread entirely. concord_sample_other_threads
 * (below) samples every other thread the same way, so the next
 * stall's export shows the lock holder too.
 */

#include <mach/mach.h>
#include <mach/vm_map.h>
#include <stddef.h>
#include <stdint.h>

/* iOS user-space virtual addresses are 39 bits wide; the PAC
 * occupies the bits above. Masking to 39 bits strips the
 * signature and restores the canonical address — on an unsigned
 * pointer it is a no-op. This must NOT go through ptrauth_strip:
 * the app builds for arm64 (not arm64e), where that builtin is
 * an identity function, while the values being stripped come
 * from arm64e system frameworks and ARE signed. */
#define CONCORD_VA_MASK 0x0000007FFFFFFFFFULL

static uint64_t concord_strip_pac(uint64_t address) {
    return address & CONCORD_VA_MASK;
}

/* Strips the pointer-authentication code from a return address.
 * Only the LR needs this: the PC from thread_get_state is never
 * signed. Implemented by manual masking (see above), not by
 * ptrauth_strip — see the file header. */
uint64_t concord_ptrauth_strip_lr(uint64_t address) {
    return concord_strip_pac(address);
}

/* Walks the frame-pointer chain starting at `fp` (the suspended
 * thread's __fp on arm64, __rbp on x86_64) and writes up to
 * `max_frames` PAC-stripped return addresses into `out`, current
 * frame first. `task` is the task port owning the thread
 * (mach_task_self_() in-process). Returns the number of addresses
 * written, 0 when nothing could be read. */
int32_t concord_stack_walk_fp(task_t task, uint64_t fp, uint64_t *out,
                              int32_t max_frames) {
    if (task == TASK_NULL || out == NULL || max_frames <= 0) {
        return 0;
    }
    int32_t count = 0;
    uint64_t cur = fp;
    while (cur != 0 && count < max_frames) {
        uint64_t pair[2];
        mach_msg_type_number_t got = 0;
        kern_return_t kr = vm_read_overwrite(
            task, (vm_address_t)cur, sizeof(pair),
            (vm_address_t)pair, &got);
        if (kr != KERN_SUCCESS || got != sizeof(pair)) {
            break;
        }
        uint64_t prev_fp = pair[0];
        uint64_t lr = pair[1];
        if (lr == 0) {
            break;
        }
        lr = concord_strip_pac(lr);
        prev_fp = concord_strip_pac(prev_fp);
        out[count++] = lr;
        if (prev_fp == 0 || prev_fp == cur) {
            break;
        }
        cur = prev_fp;
    }
    return count;
}

/* Reads one thread's PC + frame pointer (v0.2.171 helper for
 * concord_sample_other_threads below). The thread must already
 * be suspended by the caller. Returns 1 and fills *pc_out /
 * *fp_out on success, 0 on any failure. The PC is never
 * PAC-signed; the FP is stripped before it is returned so the
 * caller can walk it. */
static int32_t concord_thread_pc_fp(thread_t thread, uint64_t *pc_out,
                                    uint64_t *fp_out) {
#if defined(__arm64__)
    arm_thread_state64_t tstate;
    mach_msg_type_number_t count =
        (mach_msg_type_number_t)(sizeof(tstate) / sizeof(integer_t));
    if (thread_get_state(thread, ARM_THREAD_STATE64,
                         (thread_state_t)&tstate, &count) != KERN_SUCCESS) {
        return 0;
    }
    *pc_out = tstate.__pc;
    *fp_out = concord_strip_pac(tstate.__fp);
    return 1;
#elif defined(__x86_64__)
    x86_thread_state64_t tstate;
    mach_msg_type_number_t count =
        (mach_msg_type_number_t)(sizeof(tstate) / sizeof(integer_t));
    if (thread_get_state(thread, x86_THREAD_STATE64,
                         (thread_state_t)&tstate, &count) != KERN_SUCCESS) {
        return 0;
    }
    *pc_out = tstate.__rip;
    *fp_out = tstate.__rbp;
    return 1;
#else
    (void)thread; (void)pc_out; (void)fp_out;
    return 0;
#endif
}

/* Samples the stacks of the task's other threads (v0.2.171).
 *
 * The main thread is usually the one WAITING on a lock; the
 * thread HOLDING it is another thread entirely, and sampling
 * only the main thread can never show it. This runs right after
 * the main thread's own sample, while the main thread is still
 * suspended, and writes one record per sampled thread into
 * `out` as a flat sequence:
 *   [frame_count, pc, lr1, lr2, ...]  (repeated per thread)
 * `frame_count` counts the addresses that follow it (PC first,
 * then the walked LRs, up to max_frames each). Threads that
 * fail any step are skipped silently (no record). At most
 * max_threads threads are sampled; if more threads exist, a
 * single trailing 0 is written as a sentinel meaning "more
 * threads not sampled" (a real record always starts with a
 * count >= 1, so 0 is unambiguous). Returns the number of
 * uint64_t values written, 0 when nothing was sampled.
 * `exclude` is the main thread (already sampled by the
 * caller); the calling thread itself is also skipped — it must
 * never suspend itself. Each other thread is suspended only
 * while its own state is read and is always resumed (even on
 * failure) before moving on, so at most one extra thread is
 * ever suspended at a time. All Mach calls are checked; any
 * failure skips that thread, never crashes.
 *
 * v0.2.174 — the self-skip is by KERNEL OBJECT, not by port
 * name. mach_thread_self() allocates a NEW send right (a new
 * port name) on every call, so comparing `thread ==
 * self_thread` almost never matched: the sampler could
 * suspend its own ping thread and hang the whole sample (the
 * 172 exports' stalls left no stack at all). mach_port_
 * kernel_object returns the kernel object's address, which is
 * stable for the thread's lifetime; two distinct live threads
 * never share it. If the lookup fails, fall back to the name
 * comparison (best effort, as before). */
int32_t concord_sample_other_threads(task_t task, thread_t exclude,
                                     uint64_t *out, int32_t out_capacity,
                                     int32_t max_threads,
                                     int32_t max_frames) {
    if (task == TASK_NULL || out == NULL || out_capacity <= 0 ||
        max_threads <= 0 || max_frames <= 0) {
        return 0;
    }
    thread_act_array_t list = NULL;
    mach_msg_type_number_t list_count = 0;
    if (task_threads(task, &list, &list_count) != KERN_SUCCESS ||
        list == NULL) {
        return 0;
    }
    thread_t self_thread = mach_thread_self();
    natural_t self_obj = 0;
    unsigned int self_type = 0;
    const int have_self_obj =
        (mach_port_kernel_object(task, self_thread, &self_type,
                                 &self_obj) == KERN_SUCCESS &&
         self_obj != 0);
    int32_t written = 0;
    int32_t sampled = 0;
    for (mach_msg_type_number_t i = 0; i < list_count; i++) {
        thread_t thread = list[i];
        if (thread == exclude) {
            continue;
        }
        if (have_self_obj) {
            natural_t obj = 0;
            unsigned int type = 0;
            if (mach_port_kernel_object(task, thread, &type, &obj) ==
                    KERN_SUCCESS &&
                obj == self_obj) {
                continue;
            }
        } else if (thread == self_thread) {
            continue;
        }
        if (sampled >= max_threads) {
            /* More threads exist than the cap: mark it so the
             * reader knows the lock holder may be unsampled. */
            if (written < out_capacity) {
                out[written++] = 0;
            }
            break;
        }
        if (thread_suspend(thread) != KERN_SUCCESS) {
            continue;
        }
        uint64_t pc = 0, fp = 0;
        int32_t got = concord_thread_pc_fp(thread, &pc, &fp);
        uint64_t walked[8];
        int32_t walked_count = 0;
        if (got && fp != 0) {
            int32_t cap = max_frames < 8 ? max_frames : 8;
            walked_count = concord_stack_walk_fp(task, fp, walked, cap);
        }
        thread_resume(thread);
        if (!got) {
            continue;
        }
        /* Record: [count, pc, lr1, ...]. Need 1 + 1 + walked
         * slots; if the buffer cannot hold the whole record,
         * skip the thread rather than writing a partial one. */
        int32_t need = 1 + 1 + walked_count;
        if (written + need > out_capacity) {
            break;
        }
        out[written++] = (uint64_t)(1 + walked_count);
        out[written++] = pc;
        for (int32_t j = 0; j < walked_count; j++) {
            out[written++] = walked[j];
        }
        sampled++;
    }
    /* The list holds one send right per thread; release them
     * all, then the array itself. */
    for (mach_msg_type_number_t i = 0; i < list_count; i++) {
        mach_port_deallocate(task, list[i]);
    }
    vm_deallocate(task, (vm_address_t)list,
                  (vm_size_t)list_count * sizeof(thread_t));
    mach_port_deallocate(task, self_thread);
    return written;
}

/* Per-thread CPU snapshot for the stall report (v0.2.174, D2).
 *
 * The watchdog needs to know WHICH thread is burning CPU at a
 * stall — a spin shows one thread near 100% of a core, a block
 * shows every thread near 0% — but the port names task_threads
 * returns are re-allocated on every call, so threads cannot be
 * matched across two snapshots by name. The stable key is the
 * kernel thread_id (THREAD_IDENTIFIER_INFO): unique per thread,
 * stable for the thread's lifetime. concord_thread_identifier
 * returns it for one thread (0 on failure); concord_snapshot_
 * thread_cpu writes one [thread_id, cpu_microseconds] pair per
 * live thread into `out` (user + system time, THREAD_BASIC_
 * INFO) and returns how many uint64_t values were written (0
 * when nothing could be read). Nothing is suspended — thread_
 * info on a live thread is safe — so this can run while the
 * main thread is stuck. The Swift caller takes one snapshot at
 * ping-send time and one at stall detection and diffs them
 * over the wall time; threads born or dead in between are
 * skipped (no baseline, no delta). */
uint64_t concord_thread_identifier(thread_t thread) {
    thread_identifier_info_data_t info;
    mach_msg_type_number_t count = THREAD_IDENTIFIER_INFO_COUNT;
    if (thread_info(thread, THREAD_IDENTIFIER_INFO,
                    (thread_state_t)&info, &count) != KERN_SUCCESS) {
        return 0;
    }
    return info.thread_id;
}

int32_t concord_snapshot_thread_cpu(task_t task, uint64_t *out,
                                    int32_t out_capacity) {
    if (task == TASK_NULL || out == NULL || out_capacity < 2) {
        return 0;
    }
    thread_act_array_t list = NULL;
    mach_msg_type_number_t list_count = 0;
    if (task_threads(task, &list, &list_count) != KERN_SUCCESS ||
        list == NULL) {
        return 0;
    }
    int32_t written = 0;
    for (mach_msg_type_number_t i = 0; i < list_count; i++) {
        if (written + 2 > out_capacity) {
            break;
        }
        thread_t thread = list[i];
        uint64_t tid = concord_thread_identifier(thread);
        thread_basic_info_data_t basic;
        mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;
        if (tid == 0 ||
            thread_info(thread, THREAD_BASIC_INFO,
                        (thread_state_t)&basic, &count) != KERN_SUCCESS) {
            continue;
        }
        uint64_t usec = (uint64_t)basic.user_time.seconds * 1000000ULL +
                        (uint64_t)basic.user_time.microseconds +
                        (uint64_t)basic.system_time.seconds * 1000000ULL +
                        (uint64_t)basic.system_time.microseconds;
        out[written++] = tid;
        out[written++] = usec;
    }
    for (mach_msg_type_number_t i = 0; i < list_count; i++) {
        mach_port_deallocate(task, list[i]);
    }
    vm_deallocate(task, (vm_address_t)list,
                  (vm_size_t)list_count * sizeof(thread_t));
    return written;
}
