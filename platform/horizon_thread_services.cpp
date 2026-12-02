#include "horizon_thread_services.hpp"
#include <switch.h>
#include <pthread.h>
#include <climits>
#include <limits>
#include <cstddef>

namespace xof {
namespace horizon {
namespace {
struct Entry { void* identity; Handle handle; s32 baseline; };
Entry workers[128]{};
Mutex lock{};
struct Guard {
    Guard() { mutexLock(&lock); }
    ~Guard() { mutexUnlock(&lock); }
};
void* self() { return reinterpret_cast<void*>(pthread_self()); }
struct Target { Handle handle; s32 baseline; };
Target resolve_locked(void* identity) {
    const auto current = self();
    const auto id = identity ? identity : current;
    for (const auto& worker : workers)
        if (worker.identity && worker.identity == id)
            return {id == current ? CUR_THREAD_HANDLE : worker.handle, worker.baseline};
    if (id != current) return {INVALID_HANDLE, 0};
    // An unregistered current thread (e.g. main) owns its own stable baseline.
    static thread_local s32 baseline = -1;
    if (baseline < 0 && R_FAILED(svcGetThreadPriority(&baseline,CUR_THREAD_HANDLE)))
        return {INVALID_HANDLE,0};
    return {CUR_THREAD_HANDLE,baseline};
}
float unavailable() { return std::numeric_limits<float>::quiet_NaN(); }
}
ThreadScope::ThreadScope() {
    Guard guard;
    void* id = self();
    if (!id) return;
    for (const auto& worker : workers) if (worker.identity == id) return;
    for (auto& worker : workers) {
        if (!worker.identity) {
            s32 baseline = 0;
            if (R_FAILED(svcGetThreadPriority(&baseline,CUR_THREAD_HANDLE))) return;
            worker = {id, threadGetCurHandle(), baseline};
            identity_ = id;
            return;
        }
    }
}
ThreadScope::~ThreadScope() {
    if (!identity_) return;
    Guard guard;
    for (auto& worker : workers)
        if (worker.identity == identity_) { worker = {}; return; }
}
int get_priority(void* identity) {
    Guard guard;
    const auto target = resolve_locked(identity);
    s32 priority = 0;
    if (target.handle == INVALID_HANDLE || R_FAILED(svcGetThreadPriority(&priority,target.handle))) return INT_MIN;
    return target.baseline - priority;
}
bool is_registered_thread_running(void* identity) {
    if (!identity) return false;
    Guard guard;
    if (identity == self()) return true;
    for (const auto& worker : workers)
        if (worker.identity == identity) return true;
    return false;
}
int get_native_priority(void* identity) {
    Guard guard;
    const auto target = resolve_locked(identity);
    s32 priority = 0;
    if (target.handle == INVALID_HANDLE || R_FAILED(svcGetThreadPriority(&priority,target.handle))) return INT_MIN;
    return priority;
}
bool priority_mask(std::uint64_t* mask) {
    if (!mask) return false;
    u64 native_mask=0;
    if (R_FAILED(svcGetInfo(&native_mask,InfoType_PriorityMask,CUR_PROCESS_HANDLE,0))) return false;
    *mask=native_mask;
    return true;
}
bool set_priority(void* identity, int priority, unsigned* kernel_result) {
    if (kernel_result) *kernel_result = 0xffffffffu; // rejected before syscall
    if (priority < -2 || priority > 2) return false;
    Guard guard;
    const auto target = resolve_locked(identity);
    if (target.handle == INVALID_HANDLE) return false;
    const int native = target.baseline-priority;
    s32 current=0;
    if (R_FAILED(svcGetThreadPriority(&current,target.handle))) return false;
    // A request to retain the actual priority is already satisfied.
    if (current == native) { if (kernel_result) *kernel_result=0; return true; }
    // libnx pthread defaults 0x3b/0x3f are special preemptive priorities.
    // Preserve this scheduler mode; do not convert them to normal priorities.
    if (target.baseline == 0x3b || target.baseline == 0x3f) return false;
    if (native < 0x2a || native >= 0x3b) return false;
    std::uint64_t mask=0;
    if (!priority_mask(&mask) || !(mask & (std::uint64_t(1)<<native))) return false;
    // Ensure the starting priority is also permitted so restoration is possible.
    if (target.baseline < 0 || target.baseline >= 64 ||
        !(mask & (std::uint64_t(1)<<target.baseline))) return false;
    const Result rc = svcSetThreadPriority(target.handle,static_cast<u32>(native));
    if (kernel_result) *kernel_result = rc;
    return R_SUCCEEDED(rc);
}
float current_core_usage() {
    struct Sample { u64 tick; u64 idle; bool valid; };
    static thread_local Sample previous[4]{};
    const u32 core = svcGetCurrentProcessorNumber();
    if (core >= 4) return unavailable();
    u64 idle = 0;
    const u64 start = armGetSystemTick();
    if (R_FAILED(svcGetInfo(&idle,InfoType_IdleTickCount,0,core))) return unavailable();
    const u64 end = armGetSystemTick();
    if (svcGetCurrentProcessorNumber() != core || end < start) return unavailable();
    const u64 now = start + (end-start)/2;
    auto& old = previous[core];
    const Sample before = old;
    old = {now,idle,true};
    if (!before.valid || now <= before.tick || idle < before.idle) return unavailable();
    const u64 elapsed = now-before.tick, idle_delta=idle-before.idle;
    // Reject intervals too short for a useful sample or impossible counters.
    if (elapsed < armGetSystemTickFreq()/100 || idle_delta > elapsed) return unavailable();
    return float(1.0 - double(idle_delta)/double(elapsed));
}
}
}
