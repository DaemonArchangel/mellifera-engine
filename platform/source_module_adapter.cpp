#include "source_module_adapter.hpp"
namespace xof {
namespace source_modules {
namespace {
Registry& registry() { static Registry instance; return instance; }
bool seen_debug = false;
}
RegisterResult add(const char* name, Factory fn, bool debug) {
    return registry().add(name, fn, debug);
}
Registry::Handle load(const char* name, bool no_load) {
    auto h = registry().acquire(name, no_load);
    if (h && registry().is_debug(h)) seen_debug = true;
    return h;
}
bool unload(Registry::Handle h) { return registry().release(h); }
Factory factory(Registry::Handle h) { return registry().factory(h); }
Factory factory(const char* name) { return registry().factory(registry().acquire(name, true)); }
bool debug_modules_seen() { return seen_debug; }
}
}
