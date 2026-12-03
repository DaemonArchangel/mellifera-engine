// Standalone original Mellifera Engine platform test; no upstream engine code.
#include <switch.h>
#include <pthread.h>
#include <sys/stat.h>
#include <cstdio>
#include <cstdint>
#include <climits>
#include <cmath>
#include <cstring>
#include <cerrno>
#include "../platform/atomic_ops.hpp"
#include "../platform/horizon_thread_services.hpp"
#include "../platform/static_symbols.hpp"
#include "../platform/utc_time.hpp"
#include "../platform/source_module_adapter.hpp"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
namespace {
namespace a=xof::atomics;
namespace h=xof::horizon;
volatile int32_t count=0;
struct Worker {
    volatile int ready=0;
    volatile int stop=0;
    int priority=INT_MIN;
    int tls_ok=0;
};
pthread_key_t key;
void* worker(void* arg) {
    auto* w=static_cast<Worker*>(arg);
    h::ThreadScope scope;
    w->priority=h::get_priority(nullptr);
    w->tls_ok=pthread_setspecific(key,w)==0 && pthread_getspecific(key)==w;
    for(int i=0;i<50000;++i) a::increment(&count);
    a::exchange(&w->ready,1);
    // Bounded wait prevents a failed parent test from leaving a hung worker.
    for(int i=0;i<500 && !__atomic_load_n(&w->stop,__ATOMIC_SEQ_CST);++i)
        svcSleepThread(10000000);
    return nullptr;
}
int token=42;
void* factory(const char* version,int* status) {
    bool ok=version && !std::strcmp(version,"XofServices001");
    if(status) *status=ok?0:1;
    return ok?&token:nullptr;
}
unsigned run(FILE* log) {
    unsigned failures=0;
    auto check=[&](const char* name,bool ok) {
        std::printf("%s: %s\n",ok?"PASS":"FAIL",name);
        std::fprintf(log,"%s: %s\n",ok?"PASS":"FAIL",name);
        std::fflush(log);
        failures+=!ok;
        consoleUpdate(nullptr);
    };
    std::fprintf(log,"revision=%s\n",XOF_REVISION);
    std::printf("Mellifera Engine platform services\n");
    check("ARM64 pointers",sizeof(void*)==8);
    volatile int32_t v=3;
    check("32-bit atomic return semantics",a::increment(&v)==4 && a::decrement(&v)==3 &&
          a::exchange(&v,int32_t(10))==3 && a::fetch_add(&v,int32_t(5))==10 &&
          a::compare_exchange(&v,int32_t(20),int32_t(15))==15 && a::assign_if(&v,int32_t(0),int32_t(20)));
    volatile int64_t wide=INT64_C(0x100000000);
    check("64-bit atomic width",a::exchange(&wide,INT64_C(7))==INT64_C(0x100000000));
    void* volatile ptr=nullptr;
    check("Pointer atomic exchange",a::exchange(&ptr,static_cast<void*>(&token))==nullptr &&
          a::assign_if(&ptr,static_cast<void*>(nullptr),static_cast<void*>(&token)));
    int main_priority=h::get_priority(nullptr);
    s32 raw=0;
    check("Kernel priority query",R_SUCCEEDED(svcGetThreadPriority(&raw,CUR_THREAD_HANDLE)) &&
          main_priority==0 && h::get_native_priority(nullptr)==raw);
    check("Out-of-range priority rejected",!h::set_priority(nullptr,99));
    bool tls=pthread_key_create(&key,nullptr)==0;
    check("TLS key creation",tls);
    Worker w[2]; pthread_t threads[2]{}; bool started[2]{};
    if(tls) {
        for(int i=0;i<2;++i) started[i]=pthread_create(&threads[i],nullptr,worker,&w[i])==0;
        for(int attempt=0;attempt<300;++attempt) {
            bool ready=true;
            for(int i=0;i<2;++i) if(started[i] && !__atomic_load_n(&w[i].ready,__ATOMIC_SEQ_CST)) ready=false;
            if(ready) break;
            svcSleepThread(10000000);
        }
    }
    bool both=started[0]&&started[1]&&__atomic_load_n(&w[0].ready,__ATOMIC_SEQ_CST)&&__atomic_load_n(&w[1].ready,__ATOMIC_SEQ_CST);
    check("Two workers ready",both);
    check("Concurrent atomic increments",both && __atomic_load_n(&count,__ATOMIC_SEQ_CST)==100000);
    check("Thread-local values isolated",both && w[0].tls_ok && w[1].tls_ok && pthread_getspecific(key)==nullptr);
    bool lookup=both;
    bool preserved=both;
    if(both) {
        for(int i=0;i<2;++i) {
            void* id=reinterpret_cast<void*>(threads[i]);
            lookup &= w[i].priority!=INT_MIN && h::get_priority(id)==w[i].priority;
            int native=h::get_native_priority(id);
            unsigned rc=0xffffffffu;
            if(native==0x3b || native==0x3f) {
                bool refused=!h::set_priority(id,-1,&rc) && rc==0xffffffffu;
                bool same=h::get_native_priority(id)==native && h::get_priority(id)==0;
                preserved &= refused && same && h::set_priority(id,0) && h::get_native_priority(id)==native;
            } else {
                // Different libc defaults are not evidence of a special-priority test.
                preserved=false;
            }
            std::fprintf(log,"worker_%d_native=%d special_request_rc=0x%08x\n",i,native,rc);
        }
    }
    check("Worker kernel handle resolution",lookup);
    check("Special pthread priority preserved",preserved);
    std::uint64_t mask=0;
    bool have_mask=h::priority_mask(&mask);
    std::fprintf(log,"priority_mask=0x%016llx main_native=%d\n",static_cast<unsigned long long>(mask),raw);
    check("Process priority mask query",have_mask);
    int delta=0;
    if(have_mask && raw>=0x2a && raw<0x3b && (mask & (std::uint64_t(1)<<raw))) {
        for(int d=1;d<=2;++d) {
            if(raw+d<0x3b && (mask & (std::uint64_t(1)<<(raw+d)))) {delta=d;break;}
        }
    }
    if(delta) {
        unsigned set_rc=0xffffffffu,restore_rc=0xffffffffu;
        bool set=h::set_priority(nullptr,-delta,&set_rc);
        int after=h::get_native_priority(nullptr);
        bool observed=set && after==raw+delta && h::get_priority(nullptr)==-delta;
        bool restored=!set || h::set_priority(nullptr,0,&restore_rc);
        int final_native=h::get_native_priority(nullptr);
        std::fprintf(log,"main_priority_set_rc=0x%08x native_after=%d restore_rc=0x%08x native_restored=%d\n",set_rc,after,restore_rc,final_native);
        check("Ordinary priority lower and restore",observed && restored && final_native==raw && h::get_priority(nullptr)==0);
    } else {
        std::puts("SKIP: No permitted lower ordinary priority");
        std::fprintf(log,"SKIP: Ordinary priority lower and restore (no permitted candidate)\n");
        std::fflush(log);
        // Explicitly report inconclusive, not a pass.
        if(have_mask) {
            bool rejected=!h::set_priority(nullptr,-1) && h::get_native_priority(nullptr)==raw;
            check("Unavailable priority rejected",rejected);
        }
    }
    for(int i=0;i<2;++i) if(started[i]) a::exchange(&w[i].stop,1);
    bool joined=both, removed=both;
    for(int i=0;i<2;++i) if(started[i]) {
        void* id=reinterpret_cast<void*>(threads[i]);
        joined &= pthread_join(threads[i],nullptr)==0;
        removed &= h::get_priority(id)==INT_MIN;
    }
    check("Workers joined",joined);
    check("Exited worker mapping removed",removed);
    if(tls) pthread_key_delete(key);
    unsigned valid=0; float min=1,max=0;
    for(int i=0;i<20;++i) {
        float usage=h::current_core_usage();
        if(std::isfinite(usage) && usage>=0 && usage<=1) {++valid; if(usage<min)min=usage;if(usage>max)max=usage;}
        svcSleepThread(50000000);
    }
    std::fprintf(log,"cpu_samples_valid=%u/20 min=%.4f max=%.4f\n",valid,min,max);
    check("Current-core idle-tick telemetry",valid>0);
    unsigned busy_valid=0; float busy_max=0;
    for(int i=0;i<8;++i) {
        // Establish a fresh interval, then occupy the calling core for 50 ms.
        (void)h::current_core_usage();
        const u32 core=svcGetCurrentProcessorNumber();
        const u64 start=armGetSystemTick();
        while(armGetSystemTick()-start<armGetSystemTickFreq()/20) {
            __asm__ __volatile__("" ::: "memory");
        }
        float usage=h::current_core_usage();
        if(core==svcGetCurrentProcessorNumber() && std::isfinite(usage) && usage>=0 && usage<=1) {
            ++busy_valid;
            if(usage>busy_max) busy_max=usage;
        }
        svcSleepThread(50000000);
    }
    std::fprintf(log,"cpu_busy_valid=%u/8 busy_max=%.4f idle_max=%.4f\n",busy_valid,busy_max,max);
    check("CPU telemetry responds to busy interval",valid>0 && busy_valid>0 && busy_max>0.5f && busy_max>min+0.2f);
    std::tm utc{};utc.tm_year=100;utc.tm_mon=1;utc.tm_mday=29;
    check("Leap-day UTC conversion",xof::utc_time(&utc)==951782400 && utc.tm_yday==59 && utc.tm_wday==2);
    namespace s=xof::static_symbols;
    check("Static symbol lookup and fallback",s::add("probe","token",&token) &&
          s::lookup("probe","token",nullptr)==&token && s::lookup("missing","token",&token)==&token);
    namespace m=xof::source_modules;
    bool reg=m::add("probe",factory)==xof::RegisterResult::ok;
    auto handle=m::load("probe"); int status=-1; auto fn=m::factory(handle);
    check("Static module load and interface",reg && handle && fn && fn("XofServices001",&status)==&token && status==0);
    check("Static module release",m::unload(handle)&&!m::factory(handle));
    std::fprintf(log,"Failures: %u\n",failures);
    std::fflush(log);
    std::printf("Failures: %u\n",failures);
    return failures;
}
}
int main() {
    consoleInit(nullptr);
    mkdir("sdmc:/switch/mellifera-engine-services-probe",0777);
    FILE* log=std::fopen("sdmc:/switch/mellifera-engine-services-probe/mellifera-engine-services-probe.log","w");
    unsigned failures=1;
    if(log) { failures=run(log);std::fclose(log); }
    else std::puts("FAIL: log open");
    std::puts("Press + to exit.");
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);
    PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()) {
        padUpdate(&pad);
        if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;
        consoleUpdate(nullptr);
    }
    consoleExit(nullptr);
    return failures?1:0;
}
