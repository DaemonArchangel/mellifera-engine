#pragma once
#include "module_registry.hpp"
namespace xof {
namespace source_modules {
// Explicit, canonical module names. No path search or implicit DLL aliases.
// Registered code is resident; only logical references are released.
// Registration and module lifecycle must run on the engine startup/shutdown thread.
RegisterResult add(const char* name, Factory factory, bool debug = false);
Registry::Handle load(const char* name, bool no_load = false);
bool unload(Registry::Handle handle);
Factory factory(Registry::Handle handle);
Factory factory(const char* name);
bool debug_modules_seen();
}
}
