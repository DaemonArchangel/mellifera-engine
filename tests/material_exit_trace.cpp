// Diagnostic-only tracing. Preserve real __cxa_atexit registration and ordering.
// No dynamic allocation or I/O during registration (including before main).
#include <cstdint>
#include <cstdio>
#include <fcntl.h>
#include <unistd.h>
#include <cstdlib>
#include <cerrno>
#include <cstring>
namespace {
constexpr char path[]="sdmc:/switch/mellifera-engine-material-runtime/mellifera-engine-material-exit.log";
using Destructor=void(*)(void*);
struct Entry { Destructor fn; void* object; };
constexpr unsigned capacity=4096;
Entry records[capacity]{};
unsigned count=0, overflow=0, rejected=0;
bool armed=false;
void append(const char* msg){
    int saved=errno;
    int fd=open(path,O_WRONLY|O_CREAT|O_APPEND,0666);
    if(fd>=0){
        size_t remaining=std::strlen(msg);
        while(remaining){
            ssize_t n=write(fd,msg,remaining);
            if(n<0&&errno==EINTR)continue;
            if(n<=0)break;
            msg+=n;remaining-=static_cast<size_t>(n);
        }
        close(fd);
    }
    errno=saved;
}
}
extern "C" int __real___cxa_atexit(Destructor,void*,void*);
extern "C" void mellifera_exit_marker(const char* label){
    if(!__atomic_load_n(&armed,__ATOMIC_ACQUIRE))return;
    char line[192];
    std::snprintf(line,sizeof(line),"STAGE %s\n",label);append(line);
}
namespace {
void dispatch(void* arg){
    Entry* e=static_cast<Entry*>(arg);
    if(!__atomic_load_n(&armed,__ATOMIC_ACQUIRE)){e->fn(e->object);return;}
    char line[192];
    unsigned index=static_cast<unsigned>(e-records);
    std::snprintf(line,sizeof(line),"DTOR BEGIN index=%u fn=0x%llx object=0x%llx\n",index,
        static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(e->fn)),
        static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(e->object)));
    append(line);
    e->fn(e->object);
    std::snprintf(line,sizeof(line),"DTOR END index=%u\n",index);append(line);
}
void late_marker(){mellifera_exit_marker("atexit callback reached");}
}
extern "C" int __wrap___cxa_atexit(Destructor fn,void* object,void* dso){
    if(!fn)return __real___cxa_atexit(fn,object,dso);
    unsigned slot=__atomic_fetch_add(&count,1,__ATOMIC_RELAXED);
    if(slot>=capacity){
        __atomic_fetch_add(&overflow,1,__ATOMIC_RELAXED);
        return __real___cxa_atexit(fn,object,dso);
    }
    records[slot]={fn,object};
    int rc=__real___cxa_atexit(dispatch,&records[slot],dso);
    if(rc)__atomic_fetch_add(&rejected,1,__ATOMIC_RELAXED);
    return rc;
}
extern "C" bool mellifera_exit_arm(const char* revision){
    int fd=open(path,O_WRONLY|O_CREAT|O_TRUNC,0666);
    if(fd<0)return false;
    close(fd);
    char line[256];
    std::snprintf(line,sizeof(line),"revision=%s anchor=mellifera_exit_marker address=0x%llx registered=%u overflow=%u rejected=%u\n",
        revision,static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(&mellifera_exit_marker)),
        __atomic_load_n(&count,__ATOMIC_RELAXED),__atomic_load_n(&overflow,__ATOMIC_RELAXED),
        __atomic_load_n(&rejected,__ATOMIC_RELAXED));
    append(line);
    __atomic_store_n(&armed,true,__ATOMIC_RELEASE);
    int rc=std::atexit(late_marker);
    mellifera_exit_marker(rc==0?"atexit marker registered":"atexit marker registration failed");
    return rc==0;
}
