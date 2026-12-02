#include "tier1/interface.h"
#include "source_module_adapter.hpp"
#include <cstring>

namespace {
int client = 17, server = 12, local = 99;
void* local_factory() { return &local; }
InterfaceReg local_reg(local_factory, "XofLocal001");
void* client_factory(const char* version, int* status) {
    const bool ok = std::strcmp(version, "XofTest001") == 0;
    if (status) *status = ok ? IFACE_OK : IFACE_FAILED;
    return ok ? &client : nullptr;
}
void* server_factory(const char* version, int* status) {
    const bool ok = std::strcmp(version, "XofTest001") == 0;
    if (status) *status = ok ? IFACE_OK : IFACE_FAILED;
    return ok ? &server : nullptr;
}
}
int main() {
    using xof::RegisterResult;
    namespace modules = xof::source_modules;
    if (modules::add("client",client_factory)!=RegisterResult::ok ||
        modules::add("server",server_factory,true)!=RegisterResult::ok) return 1;
    if (Sys_LoadModule("client",SYS_NOLOAD) || Sys_GetFactory("client")) return 2;
    CSysModule* c = Sys_LoadModule("client");
    CSysModule* s = Sys_LoadModule("server");
    if (!c || !s || c==s || Sys_LoadModule("missing")) return 3;
    if (Sys_LoadModule("client",SYS_NOLOAD)!=c || Sys_GetFactory(c)!=client_factory ||
        Sys_GetFactory(s)!=server_factory || Sys_GetFactory("client")!=client_factory) return 4;
    int status=-1;
    if (Sys_GetFactoryThis()("XofLocal001",&status)!=&local || status!=IFACE_OK) return 5;
    CSysModule* extra=nullptr; void* value=nullptr;
    if (!Sys_LoadInterface("client","XofTest001",&extra,&value) || extra!=c || value!=&client) return 6;
    Sys_UnloadModule(extra);
    if (Sys_LoadInterface("server","bad",&extra,&value)) return 7;
    if (!modules::debug_modules_seen()) return 8;
    Sys_UnloadModule(c); Sys_UnloadModule(s);
    if (Sys_GetFactory("client") || Sys_GetFactory("server")) return 9;
    CDllDemandLoader loader("server");
    if (loader.GetFactory()!=server_factory) return 10;
    loader.Unload();
    return Sys_GetFactory("server") ? 11 : 0;
}
