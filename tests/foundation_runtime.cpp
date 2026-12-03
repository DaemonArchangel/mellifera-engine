// Runtime diagnostic using the linked upstream APIs; never uploaded by CI.
#include <switch.h>
#include <sys/stat.h>
#include <cstdio>
#include <cstring>
#include <ctime>
#include "tier0/platform.h"
#include "tier0/threadtools.h"
#include "tier0/icommandline.h"
#include "tier1/checksum_crc.h"
#include "tier1/utlbuffer.h"
#include "tier1/interface.h"
#include "source_module_adapter.hpp"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
namespace {
int token=42;
void* local() { return &token; }
InterfaceReg local_reg(local,"XofRuntime001");
void* factory(const char* version,int* status) {
    bool ok=version && std::strcmp(version,"XofRuntime001")==0;
    if(status) *status=ok?IFACE_OK:IFACE_FAILED;
    return ok?&token:nullptr;
}
unsigned run(FILE* log) {
    unsigned failures=0;
    auto begin=[&](const char* name) {
        std::fprintf(log,"BEGIN: %s\n",name); std::fflush(log);
        std::printf("BEGIN: %s\n",name); consoleUpdate(nullptr);
    };
    auto check=[&](const char* name,bool pass) {
        std::fprintf(log,"%s: %s\n",pass?"PASS":"FAIL",name);std::fflush(log);
        std::printf("%s: %s\n",pass?"PASS":"FAIL",name);consoleUpdate(nullptr);
        failures+=!pass;
    };
    std::fprintf(log,"revision=%s\n",XOF_REVISION);std::fflush(log);
    begin("Source atomic operations");
    volatile int32 n=4;
    check("Source atomic operations",ThreadInterlockedIncrement(&n)==5 &&
        ThreadInterlockedDecrement(&n)==4 && ThreadInterlockedExchange(&n,8)==4 &&
        ThreadInterlockedExchangeAdd(&n,2)==8 && ThreadInterlockedCompareExchange(&n,12,10)==10 &&
        ThreadInterlockedAssignIf(&n,0,12));
    begin("CRC32 reference vector");
    check("CRC32 reference vector",CRC32_ProcessSingleBuffer("123456789",9)==0xcbf43926u);
    begin("CUtlBuffer allocation and roundtrip");
    {
        CUtlBuffer buf(0,64,0);
        buf.PutInt(0x12345678);buf.PutInt(-71);
        const bool written=buf.IsValid()&&buf.TellPut()==8;
        buf.SeekGet(CUtlBuffer::SEEK_HEAD,0);
        int first=buf.GetInt(),second=buf.GetInt();
        check("CUtlBuffer allocation and roundtrip",written&&buf.IsValid()&&first==0x12345678&&second==-71);
    }
    begin("Source command line");
    auto* command=CommandLine();
    if(command) command->CreateCmdLine("xof -probe 17");
    check("Source command line",command && command->CheckParm("-probe") && command->ParmValue("-probe",0)==17);
    begin("Source platform timer and sleep");
    double start=Plat_FloatTime();ThreadSleep(50);double elapsed=Plat_FloatTime()-start;
    std::fprintf(log,"elapsed_seconds=%.6f\n",elapsed);
    check("Source platform timer and sleep",elapsed>=0.04&&elapsed<2.0);
    begin("Source UTC wrapper");
    std::tm utc{};utc.tm_year=100;utc.tm_mon=1;utc.tm_mday=29;
    check("Source UTC wrapper",Plat_timegm(&utc)==951782400&&utc.tm_yday==59);
    begin("Source local interface");
    int status=-1;auto local_fn=Sys_GetFactoryThis();
    check("Source local interface",local_fn&&local_fn("XofRuntime001",&status)==&token&&status==IFACE_OK);
    begin("Source static module lifecycle");
    bool reg=xof::source_modules::add("runtime",factory)==xof::RegisterResult::ok;
    auto* module=Sys_LoadModule("runtime");auto fn=module?Sys_GetFactory(module):nullptr;
    status=-1;bool loaded=fn&&fn("XofRuntime001",&status)==&token&&status==IFACE_OK;
    if(module)Sys_UnloadModule(module);
    check("Source static module lifecycle",reg&&loaded&&!Sys_GetFactory("runtime"));
    std::fprintf(log,"Failures: %u\n",failures);std::fflush(log);
    std::printf("Failures: %u\n",failures);
    return failures;
}
}
int main() {
    consoleInit(nullptr);
    mkdir("sdmc:/switch/mellifera-engine-foundation-runtime",0777);
    FILE* log=std::fopen("sdmc:/switch/mellifera-engine-foundation-runtime/mellifera-engine-foundation-runtime.log","w");
    unsigned failures=1;
    if(log){failures=run(log);std::fclose(log);}else std::puts("FAIL: SD log open");
    std::puts("Press + to exit.");
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){
        padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);
    }
    consoleExit(nullptr);return failures?1:0;
}
