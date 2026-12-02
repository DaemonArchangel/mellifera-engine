// Included only by the Horizon branch of upstream tier1/interface.cpp.
// The upstream local CreateInterface implementation remains intact.
// Multi-module InterfaceReg symbol isolation is a separate future link step.
bool Sys_IsDebuggerPresent() { return Plat_IsInDebugSession(); }

HMODULE Sys_LoadLibrary(const char* name, Sys_Flags flags) {
    return reinterpret_cast<HMODULE>(xof::source_modules::load(name, (flags & SYS_NOLOAD) != 0));
}
CSysModule* Sys_LoadModule(const char* name, Sys_Flags flags) {
    return reinterpret_cast<CSysModule*>(Sys_LoadLibrary(name, flags));
}
void Sys_UnloadModule(CSysModule* module) {
    if (module) xof::source_modules::unload(module);
}
CreateInterfaceFn Sys_GetFactory(CSysModule* module) {
    return xof::source_modules::factory(static_cast<xof::Registry::Handle>(module));
}
CreateInterfaceFn Sys_GetFactory(const char* name) {
    return xof::source_modules::factory(name);
}
CreateInterfaceFn Sys_GetFactoryThis() { return &CreateInterfaceInternal; }
bool Sys_RunningWithDebugModules() { return xof::source_modules::debug_modules_seen(); }
