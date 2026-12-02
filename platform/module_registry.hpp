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
    RegisterResult add(const char* module, Factory factory);
    LookupResult find(const char* module, const char* version, void*& result, int& factory_status) const;
private:
    struct Entry { const char* name; Factory factory; };
    Entry entries_[32]{};
    std::size_t count_ = 0;
};
}
