#include "../platform/module_registry.hpp"
#include <cstdio>
#include <cstring>
#ifdef __SWITCH__
#include <switch.h>
#include <sys/stat.h>
#endif
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif

namespace {
struct Interface { virtual int value() const = 0; };
struct Client final : Interface { int value() const override { return 617; } };
struct Server final : Interface { int value() const override { return 42; } };
Client client;
Server server;

void* client_factory(const char* version, int* status) {
    if (std::strcmp(version, "XofProbe001") == 0) { *status = 0; return static_cast<Interface*>(&client); }
    *status = 1; return nullptr;
}
void* server_factory(const char* version, int* status) {
    if (std::strcmp(version, "XofProbe001") == 0) { *status = 0; return static_cast<Interface*>(&server); }
    *status = 1; return nullptr;
}
int run(FILE* log) {
    unsigned failures = 0;
    auto check = [&](const char* name, bool pass) {
        std::printf("%s: %s\n", pass ? "PASS" : "FAIL", name);
        if (log) { std::fprintf(log, "%s: %s\n", pass ? "PASS" : "FAIL", name); std::fflush(log); }
        failures += !pass;
    };
    std::printf("Mellifera Engine module registry / %s\n", XOF_REVISION);
    if (log) std::fprintf(log, "Mellifera Engine module registry / %s\n", XOF_REVISION);
    using namespace xof;
    Registry r;
    check("Client registration", r.add("client", client_factory) == RegisterResult::ok);
    check("Server registration", r.add("server", server_factory) == RegisterResult::ok);
    check("Duplicate rejected", r.add("client", server_factory) == RegisterResult::duplicate);
    check("Invalid registration rejected", r.add(nullptr, client_factory) == RegisterResult::invalid &&
          r.add("invalid", nullptr) == RegisterResult::invalid);
    void* out = nullptr; int status = -1;
    auto a = r.find("client", "XofProbe001", out, status);
    check("Client factory and C++ virtual dispatch", a == LookupResult::ok && status == 0 &&
          out && static_cast<Interface*>(out)->value() == 617);
    auto b = r.find("server", "XofProbe001", out, status);
    check("Same interface name in distinct module", b == LookupResult::ok && status == 0 &&
          out && static_cast<Interface*>(out)->value() == 42);
    check("Exact interface version required", r.find("server", "XofProbe002", out, status) ==
          LookupResult::rejected && !out && status == 1);
    check("Unknown module rejected", r.find("engine", "XofProbe001", out, status) ==
          LookupResult::missing_module && !out);
    check("Invalid lookup rejected", r.find("server", nullptr, out, status) ==
          LookupResult::invalid && !out);
    Registry capacity;
    char names[33][16]{};
    bool filled = true;
    for (unsigned i = 0; i < 32; ++i) {
        std::snprintf(names[i], sizeof(names[i]), "module%u", i);
        filled &= capacity.add(names[i], client_factory) == RegisterResult::ok;
    }
    check("Registry bounds", filled && capacity.add("overflow", client_factory) == RegisterResult::full);
    std::printf("Failures: %u\n", failures);
    if (log) std::fprintf(log, "Failures: %u\n", failures);
    return failures ? 1 : 0;
}
}

int main() {
#ifdef __SWITCH__
    consoleInit(nullptr);
    mkdir("sdmc:/switch/mellifera-engine-module-probe", 0777);
    FILE* log = std::fopen("sdmc:/switch/mellifera-engine-module-probe/mellifera-engine-module-probe.log", "w");
    int rc = run(log);
    if (log) std::fclose(log);
    else { std::puts("FAIL: SD log open"); rc = 1; }
    std::puts("Press + to exit.");
    padConfigureInput(1, HidNpadStyleSet_NpadStandard);
    PadState pad;
    padInitializeDefault(&pad);
    while (appletMainLoop()) {
        padUpdate(&pad);
        if (padGetButtonsDown(&pad) & HidNpadButton_Plus) break;
        consoleUpdate(nullptr);
    }
    consoleExit(nullptr);
    return rc;
#else
    return run(nullptr);
#endif
}
