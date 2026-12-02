/* ConcordFFI.h — bridging header for the ConcordiOS (app) target.
 *
 * The same `concord_ios_*` wrappers as PacketTunnel/ConcordFFI.h
 * (rust/concord-ios-ffi/src/lib.rs), which forward to the real Concord
 * C ABI in ConcordCore.framework. The app target links the
 * ConcordCore.framework and libconcord_ios_ffi.a (see project.pbxproj: FRAMEWORK_SEARCH_PATHS /
 * OTHER_LDFLAGS on the ConcordiOS target) so it can run the core
 * in-process — but ONLY for delay tests with the VPN off
 * (Models/AppCore.swift). The app target never calls tun.start and
 * never opens a packet channel; the data plane stays in the
 * PacketTunnel extension.
 *
 * The app process and the extension process are different processes,
 * so each calls concord_ios_start() once for itself; AppCore guards
 * that call so it happens once per app-process lifetime.
 *
 * Naming note: the wrappers are `concord_ios_packet_channel_open`,
 * `concord_ios_packet_write`, `concord_ios_packet_read` and
 * `concord_ios_packet_channel_close` — write/read have NO "channel"
 * infix (see rust/concord-ios-ffi/src/lib.rs). Do not "fix" the names
 * here; this header must match the Rust symbols exactly.
 *
 * Header path (registered in project.pbxproj as the ConcordiOS
 * target's SWIFT_OBJC_BRIDGING_HEADER):
 *   ConcordiOS/ConcordFFI.h
 */

#ifndef CONCORD_FFI_H
#define CONCORD_FFI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
/* v0.2.170: task_t for the watchdog's frame-pointer walk below
 * (MainThreadStackWalk.c). The extension's copy of this header
 * (PacketTunnel/ConcordFFI.h) does not have it — the watchdog
 * runs in the app process only. */
#include <mach/mach.h>

#ifdef __cplusplus
extern "C" {
#endif

/* A JSON-RPC message delivered to Swift: `data`/`len` are one complete
 * message, valid only during the call. Return false once the host is
 * gone; that ends the session. Runs on a core thread. */
typedef bool (*ConcordIOSDeliver)(void *context, const uint8_t *data, size_t len);
/* Runs once when the core no longer holds the session (or right away when
 * the open fails because the core is not up). May be NULL. */
typedef void (*ConcordIOSRelease)(void *context);

/* Starts the Concord core, once per process. Returns 0 when it runs, -1
 * on failure. Later calls only report whether it runs. */
int32_t concord_ios_start(void);

/* Opens a JSON-RPC session whose messages are handed to `deliver` with
 * `context`. Returns the session id (never 0), or 0 when the core is not
 * up. */
uint64_t concord_ios_open_session(ConcordIOSDeliver deliver, void *context,
                                  ConcordIOSRelease release);

/* Copies one complete JSON-RPC message onto a session. Returns 1 when the
 * session exists, 0 when it does not. */
int32_t concord_ios_send(uint64_t session, const uint8_t *data, size_t len);

/* Ends a session. Closing twice is harmless. */
void concord_ios_close_session(uint64_t session);

/* Creates a packet channel (Option B, patched tree only) and returns its
 * handle (never 0), or 0 when the core is not up. Declared for
 * completeness; the app target never opens one. */
uint64_t concord_ios_packet_channel_open(void);

/* Writes one IP packet (bare, no utun header) into the channel for the
 * stack to read. Returns 1 when queued, 0 when the ring is full (retry
 * the packet), -1 when the handle is unknown or the core is not up. */
int32_t concord_ios_packet_write(uint64_t handle, const uint8_t *data, size_t len);

/* Reads one packet the stack wrote, non-blocking, into `buf` (capacity
 * `cap`). Returns the byte count, 0 when no packet is waiting, -1 when
 * the handle is unknown, the core is not up, or `buf` is null. */
int32_t concord_ios_packet_read(uint64_t handle, uint8_t *buf, size_t cap);

/* Drops a packet channel. A runner that already took the device is
 * unaffected. */
void concord_ios_packet_channel_close(uint64_t handle);

/* Frame-pointer backtrace for the main-thread watchdog (v0.2.170;
 * PAC strip fixed to manual masking in v0.2.171).
 * Implemented in Models/MainThreadStackWalk.c (app target only).
 * The watchdog suspends the main thread on a stall and reads its
 * PC + LR with thread_get_state; Swift cannot strip the PAC from
 * the LR (ptrauth_strip is not importable in Swift, and is a
 * no-op on the arm64 target anyway — the strip is manual
 * masking in the C file) nor read the thread's stack
 * (vm_read_overwrite is not importable in Swift), so both live
 * here. See MainThreadStackWalk.c for the contract:
 * concord_ptrauth_strip_lr strips the PAC from one return
 * address; concord_stack_walk_fp walks the frame-pointer chain
 * starting at fp (the suspended thread's __fp on arm64, __rbp on
 * x86_64) through `task` (mach_task_self_() in-process) and
 * writes up to max_frames PAC-stripped return addresses into
 * out, current frame first, returning how many were written
 * (0 = nothing readable; the Swift caller falls back to
 * [PC, LR]). */
uint64_t concord_ptrauth_strip_lr(uint64_t address);
int32_t concord_stack_walk_fp(task_t task, uint64_t fp, uint64_t *out,
                              int32_t max_frames);

/* Samples the stacks of the task's other threads at a stall
 * (v0.2.171). Writes one record per sampled thread into `out`
 * as a flat sequence: [frame_count, pc, lr1, ...], repeated;
 * a trailing 0 marks "more threads exist than the cap".
 * `exclude` is the main thread (already sampled); the calling
 * thread is skipped internally. Returns the number of
 * uint64_t values written, 0 when nothing was sampled. */
int32_t concord_sample_other_threads(task_t task, thread_t exclude,
                                     uint64_t *out, int32_t out_capacity,
                                     int32_t max_threads,
                                     int32_t max_frames);

/* Per-thread CPU snapshot for the stall report (v0.2.174, D2).
 * Implemented in Models/MainThreadStackWalk.c. The stable key
 * is the kernel thread_id (THREAD_IDENTIFIER_INFO), not the
 * Mach port name — task_threads re-allocates port names on
 * every call, so threads cannot be matched across snapshots
 * by name. concord_thread_identifier returns one thread's id
 * (0 on failure); concord_snapshot_thread_cpu writes one
 * [thread_id, cpu_microseconds] pair per live thread into
 * `out` and returns how many uint64_t values were written
 * (0 when nothing could be read). Nothing is suspended. */
uint64_t concord_thread_identifier(thread_t thread);
int32_t concord_snapshot_thread_cpu(task_t task, uint64_t *out,
                                    int32_t out_capacity);

#ifdef __cplusplus
}
#endif

#endif /* CONCORD_FFI_H */
