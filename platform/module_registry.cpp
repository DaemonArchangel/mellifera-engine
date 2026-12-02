#include "module_registry.hpp"
#include <cstring>

namespace xof {
RegisterResult Registry::add(const char* module, Factory factory) {
    if (!module || !*module || !factory) return RegisterResult::invalid;
    for (std::size_t i = 0; i < count_; ++i)
        if (std::strcmp(module, entries_[i].name) == 0) return RegisterResult::duplicate;
    if (count_ == sizeof(entries_) / sizeof(entries_[0])) return RegisterResult::full;
    entries_[count_++] = {module, factory};
    return RegisterResult::ok;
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
