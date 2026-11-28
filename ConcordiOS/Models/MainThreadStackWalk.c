/* MainThreadStackWalk.c — frame-pointer backtrace for the
 * main-thread watchdog (v0.2.170).
 *
 * The watchdog (MainThreadWatchdog.swift) suspends the main thread
 * on a stall and reads its PC + LR with thread_get_state. That is
 * only two frames, and on arm64e the LR is a PAC-signed pointer:
 * dladdr on the signed value resolves to garbage (169: the LR
 * 0xe3e1d0192f373a8 dladdr'd to libswiftCore+0xe3e1d00003c33a8, a
 * meaningless offset). Two things Swift cannot do are needed here:
 * stripping the PAC (ptrauth_strip is not importable in Swift)
 * and reading the target thread's stack (vm_read_overwritten is
 * not importable in Swift at all). Both live in this tiny C file,
 * which the app target compiles (ConcordiOS/Models) and Swift
 * calls through the bridging header (ConcordFFI.h).
 *
 * The walk follows the frame-pointer chain: on arm64 the frame
 * record at [FP] is [previous FP, saved LR]; on x86_64 the record
 * at [RBP] is the same shape. Each saved LR is PAC-stripped
 * before it is returned, and each saved FP is stripped before it
 * is followed, so the chain continues past signed frames. The
 * walk reads the suspended thread's stack through its task port
 * (same process, so vm_read_overwritten on mach_task_self_()).
 * Any failed read stops the walk — it never crashes, it just
 * returns fewer frames. A return of 0 means "no frames": the
 * Swift caller falls back to [PC, LR].
 *
 * The suspend/resume and the thread-state read stay in Swift
 * (they already work there since 169); this file only walks.
 * Called only from the watchdog's background ping thread, after
 * a stall is detected, with the main thread suspended.
 */

#include <mach/mach.h>
#include <mach/vm_map.h>
#include <stddef.h>
#include <stdint.h>

#if defined(__arm64__)
#include <ptrauth.h>
#endif

/* Strips the pointer-authentication code from a return address
 * (arm64e). On a pointer that was never signed — or on a target
 * without pointer authentication — the high bits are already zero
 * and the value comes back unchanged. Only the LR needs this: the
 * PC from thread_get_state is never signed. */
uint64_t concord_ptrauth_strip_lr(uint64_t address) {
#if defined(__arm64__)
    return (uint64_t)ptrauth_strip((void *)(uintptr_t)address,
                                  ptrauth_key_return_address);
#else
    return address;
#endif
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
        kern_return_t kr = vm_read_overwritten(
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
#if defined(__arm64__)
        lr = (uint64_t)ptrauth_strip((void *)(uintptr_t)lr,
                                    ptrauth_key_return_address);
        prev_fp = (uint64_t)ptrauth_strip((void *)(uintptr_t)prev_fp,
                                         ptrauth_key_frame_pointer);
#endif
        out[count++] = lr;
        if (prev_fp == 0 || prev_fp == cur) {
            break;
        }
        cur = prev_fp;
    }
    return count;
}
