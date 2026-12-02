#include "module_registry.hpp"
#include <cstring>
#include <limits>

namespace xof {
RegisterResult Registry::add(const char* module, Factory factory, bool debug) {
    if (!module || !*module || !factory) return RegisterResult::invalid;
    for (std::size_t i = 0; i < count_; ++i)
        if (std::strcmp(module, entries_[i].name) == 0) return RegisterResult::duplicate;
    if (count_ == sizeof(entries_) / sizeof(entries_[0])) return RegisterResult::full;
    entries_[count_++] = {module, factory, 0, debug};
    return RegisterResult::ok;
}

Registry::Handle Registry::acquire(const char* module, bool no_load) {
    if (!module || !*module) return nullptr;
    for (std::size_t i = 0; i < count_; ++i) {
        Entry& e = entries_[i];
        if (std::strcmp(module, e.name) != 0) continue;
        if (no_load) return e.refs ? &e : nullptr;
        if (e.refs == std::numeric_limits<std::size_t>::max()) return nullptr;
        ++e.refs;
        return &e;
    }
    return nullptr;
}
bool Registry::release(Handle handle) {
    for (std::size_t i = 0; i < count_; ++i) {
        Entry& e = entries_[i];
        if (handle != &e) continue;
        if (!e.refs) return false;
        --e.refs;
        return true;
    }
    return false;
}
Factory Registry::factory(Handle handle) const {
    for (std::size_t i = 0; i < count_; ++i)
        if (handle == &entries_[i] && entries_[i].refs) return entries_[i].factory;
    return nullptr;
}

bool Registry::is_debug(Handle handle) const {
    for (std::size_t i = 0; i < count_; ++i)
        if (handle == &entries_[i] && entries_[i].refs) return entries_[i].debug;
    return false;
}

LookupResult Registry::find(const char* module, const char* version,
                            void*& result, int& factory_status) const {
    result = nullptr;
    factory_status = 1;
    if (!module || !*module || !version || !*version) return LookupResult::invalid;
    for (std::size_t i = 0; i < count_; ++i) {
        if (std::strcmp(module, entries_[i].name) != 0) continue;
        void* candidate = entries_[i].factory(version, &factory_status);
        if (!candidate || factory_status != 0) return LookupResult::rejected;
        result = candidate;
        return LookupResult::ok;
    }
    return LookupResult::missing_module;
}
}
