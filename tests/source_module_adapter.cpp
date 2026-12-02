#include "../platform/source_module_adapter.hpp"
#include <cassert>
#include <cstring>
#include <cstdio>
static int value=42;
static void* f(const char* name,int* status) {
    bool ok=std::strcmp(name,"Probe001")==0;
    if(status) *status=ok?0:1;
    return ok?&value:nullptr;
}
int main() {
    namespace m=xof::source_modules;
    assert(m::add("engine",f,true)==xof::RegisterResult::ok);
    assert(!m::debug_modules_seen() && !m::factory("engine") && !m::load("engine",true));
    auto h=m::load("engine"); assert(h && m::debug_modules_seen());
    assert(m::load("engine",true)==h && m::factory(h)==f && m::factory("engine")==f);
    assert(!m::load("bin/engine") && !m::load("missing"));
    assert(m::unload(h) && !m::factory(h) && !m::factory("engine") && !m::unload(h));
    assert(m::debug_modules_seen());
    std::puts("PASS: static Source adapter lifecycle and explicit module identity");
}
