#pragma once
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
// Source relative priority (-2..2, higher is more urgent), INT_MIN if unavailable.
int get_priority(void* identity);
bool set_priority(void* identity, int priority);
// Current core busy fraction (0..1), NaN if no valid measurement.
// Not Linux runnable-task load average or aggregate process utilization.
float current_core_usage();
}
}
