#pragma once
#include <cstdint>
namespace xof {
namespace horizon {
// Register a live engine worker's pthread identity and kernel handle together.
// Keep the scope alive for the whole worker entrypoint.
class ThreadScope {
public:
    ThreadScope();
    ~ThreadScope();
    ThreadScope(const ThreadScope&) = delete;
    ThreadScope& operator=(const ThreadScope&) = delete;
private:
    void* identity_ = nullptr;
};
// Relative to the thread's captured starting priority, higher is more urgent.
// INT_MIN on unavailable target; changes restricted to Source -2..2.
int get_priority(void* identity);
// Current or registered live engine worker only; foreign threads are not tracked.
bool is_registered_thread_running(void* identity);
int get_native_priority(void* identity);
bool priority_mask(std::uint64_t* mask);
// Preserve libnx special preemptive priorities (0x3b/0x3f).
// Optional raw kernel result; 0xffffffff means rejected before syscall.
bool set_priority(void* identity, int priority, unsigned* kernel_result = nullptr);
// Current core busy fraction (0..1), NaN if no valid measurement.
// Not Linux runnable-task load average or aggregate process utilization.
float current_core_usage();
}
}
