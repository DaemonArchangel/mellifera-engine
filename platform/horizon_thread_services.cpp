#include "horizon_thread_services.hpp"
#include <switch.h>
#include <pthread.h>
#include <climits>
#include <limits>
#include <cstddef>

namespace xof {
namespace horizon {
namespace {
struct Entry { void* identity; Handle handle; };
Entry workers[128]{};
Mutex lock{};
struct Guard {
    Guard() { mutexLock(&lock); }
    ~Guard() { mutexUnlock(&lock); }
};
void* self() { return reinterpret_cast<void*>(pthread_self()); }
Handle resolve_locked(void* identity) {
    if (!identity || identity == self()) return CUR_THREAD_HANDLE;
    for (const auto& worker : workers)
        if (worker.identity == identity) return worker.handle;
    return INVALID_HANDLE;
}
constexpr int normal_priority = 0x2c;
float unavailable() { return std::numeric_limits<float>::quiet_NaN(); }
}
ThreadScope::ThreadScope() {
    Guard guard;
    void* id = self();
    if (!id) return;
    for (const auto& worker : workers) if (worker.identity == id) return;
    for (auto& worker : workers) {
        if (!worker.identity) {
            worker = {id, threadGetCurHandle()};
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
    Handle h = resolve_locked(identity);
    s32 priority = 0;
    if (h == INVALID_HANDLE || R_FAILED(svcGetThreadPriority(&priority,h))) return INT_MIN;
    return normal_priority - priority;
}
bool set_priority(void* identity, int priority) {
    // Keep requests within the Source enum and ordinary application priorities.
    if (priority < -2 || priority > 2) return false;
    Guard guard;
    Handle h = resolve_locked(identity);
    return h != INVALID_HANDLE && R_SUCCEEDED(svcSetThreadPriority(h,normal_priority-priority));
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
