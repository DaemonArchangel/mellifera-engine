#pragma once
#include <cstddef>

namespace xof {
using Factory = void* (*)(const char*, int*);
enum class RegisterResult { ok, invalid, duplicate, full };
enum class LookupResult { ok, invalid, missing_module, rejected };

// Startup-only registration. Names must outlive Registry (normally static literals).
// No filesystem loading, implicit symbol lookup, or cross-module ownership transfer.
// Synchronization/lifetime policy belongs to the eventual engine integration.
class Registry {
public:
    // Stable opaque handles refer to registry entries, not executable mappings.
    // Registration and load/unload are single-threaded; a loaded handle remains
    // valid until its last release. Registered code stays resident permanently.
    using Handle = const void*;
    Handle acquire(const char* module, bool no_load = false);
    bool release(Handle handle);
    Factory factory(Handle handle) const;
    Registry() = default;
    Registry(const Registry&) = delete;
    Registry& operator=(const Registry&) = delete;
    RegisterResult add(const char* module, Factory factory, bool debug = false);
    bool is_debug(Handle handle) const;
    LookupResult find(const char* module, const char* version, void*& result, int& factory_status) const;
private:
    struct Entry { const char* name; Factory factory; std::size_t refs; bool debug; };
    Entry entries_[32]{};
    std::size_t count_ = 0;
};
}
