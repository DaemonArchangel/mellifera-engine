// Two independent hardware probes built from one source. No game assets needed.
#include <switch.h>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <atomic>
#include <vector>
#include <pthread.h>
#include <sys/stat.h>
#include <unistd.h>
#include "filesystem.h"
#include "tier1/interface.h"
#include "tier0/icommandline.h"
#include "tier0/platform.h"
#include "tier1/checksum_crc.h"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
#ifndef MELLIFERA_ASYNC_TEST
#define MELLIFERA_ASYNC_TEST 0
#endif
#if MELLIFERA_ASYNC_TEST
#define ROOT "sdmc:/switch/mellifera-engine-async-runtime"
#define LOG ROOT "/mellifera-engine-async-runtime.log"
#else
#define ROOT "sdmc:/switch/mellifera-engine-vpk-runtime"
#define LOG ROOT "/mellifera-engine-vpk-runtime.log"
#endif
namespace {
FILE* log_file=nullptr;
unsigned failures=0;
constexpr char pathid[]="MELLIFERA_ASSET_TEST";
constexpr unsigned char data[]={0x4d,0x45,0x4c,0x00,0xff,0x11,0x22,0x33,0x44,0x55,0x66,0x77};
void stage(const char* n){std::fprintf(log_file,"BEGIN: %s\n",n);std::fflush(log_file);std::printf("BEGIN: %s\n",n);consoleUpdate(nullptr);}
void check(const char* n,bool ok){std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",n);std::fflush(log_file);std::printf("%s: %s\n",ok?"PASS":"FAIL",n);failures+=!ok;consoleUpdate(nullptr);}
bool fixture(const char* name,const void* bytes,size_t size){
    if(access(name,F_OK)==0)return false;
    FILE* f=std::fopen(name,"wb");if(!f)return false;
    bool wrote=std::fwrite(bytes,1,size,f)==size;bool closed=std::fclose(f)==0;
    if(!wrote||!closed){std::remove(name);return false;}return true;
}
#if MELLIFERA_ASYNC_TEST
constexpr char loose[]=ROOT "/mellifera-async-fixture.bin";
struct Completion{
    std::atomic<unsigned> calls{0};
    int bytes=0;FSAsyncStatus_t status=FSASYNC_STATUS_PENDING;
    bool worker=false;unsigned char buffer[sizeof(data)]{};
};
Completion results[3];
pthread_t main_thread;
void completed(const FileAsyncRequest_t& req,int bytes,FSAsyncStatus_t status){
    auto* c=static_cast<Completion*>(req.pContext);
    c->bytes=bytes;c->status=status;c->worker=pthread_self()!=main_thread;
    c->calls.fetch_add(1,std::memory_order_release);
}
bool exercise(IFileSystem* fs){
    stage("Async fixture setup");
    bool created=fixture(loose,data,sizeof(data));check("Async fixture created",created);if(!created)return true;
    fs->AddSearchPath(ROOT,pathid,PATH_ADD_TO_HEAD);
    main_thread=pthread_self();
    static const char* names[]={"mellifera-async-fixture.bin","mellifera-async-fixture.bin","mellifera-absent-async-fixture.bin"};
    FileAsyncRequest_t req[3];FSAsyncControl_t handles[3]={};
    for(int i=0;i<3;++i){req[i].pszFilename=names[i];req[i].pszPathID=pathid;req[i].pData=results[i].buffer;req[i].nBytes=i==1?5:sizeof(data);req[i].nOffset=i==1?3:0;req[i].pContext=&results[i];req[i].pfnCallback=completed;}
    stage("AsyncReadMultiple submission");
    FSAsyncStatus_t rc=fs->AsyncReadMultiple(req,3,handles);
    std::fprintf(log_file,"submit=%d handles=%d%d%d\n",int(rc),!!handles[0],!!handles[1],!!handles[2]);std::fflush(log_file);
    check("Async requests accepted",rc==FSASYNC_OK&&handles[0]&&handles[1]&&handles[2]);
    stage("Worker callbacks (no caller-side Execute)");
    const u64 start=armGetSystemTick();
    bool done=false;
    while(armGetSystemTick()-start<armGetSystemTickFreq()*8){
        done=true;for(auto& c:results)done&=c.calls.load(std::memory_order_acquire)>0;
        if(done)break;
        svcSleepThread(10000000);
    }
    check("Callbacks completed within 8 seconds",done);
    if(!done){std::fprintf(log_file,"INCOMPLETE: outstanding jobs; do not free callbacks or call shutdown\n");std::fflush(log_file);return false;}
    for(int i=0;i<3;++i){
        stage(names[i]);
        // Only wait after observing the callback: success cannot be manufactured by
        // having AsyncFinish execute an unstarted job on the caller.
        if(!handles[i]){check("Control handle present",false);continue;}
        auto finish=fs->AsyncFinish(handles[i],true);void* ptr=nullptr;int bytes=0;
        auto result=fs->AsyncGetResult(handles[i],&ptr,&bytes);
        auto& c=results[i];
        std::fprintf(log_file,"job=%d callback=%d result=%d finish=%d bytes=%d callback_bytes=%d worker=%d calls=%u\n",i,int(c.status),int(result),int(finish),bytes,c.bytes,int(c.worker),c.calls.load());std::fflush(log_file);
        check("Exactly one background callback",c.calls.load()==1&&c.worker);
        if(i==2)check("Missing async file rejected",c.status==FSASYNC_ERR_FILEOPEN&&result==FSASYNC_ERR_FILEOPEN&&c.bytes==0);
        else{int n=i==1?5:sizeof(data);int off=i==1?3:0;check("Async result payload",c.status==FSASYNC_OK&&result==FSASYNC_OK&&finish==FSASYNC_OK&&bytes==n&&c.bytes==n&&ptr==c.buffer&&std::memcmp(c.buffer,data+off,n)==0);}
        fs->AsyncRelease(handles[i]);
    }
    stage("Async queue drain");fs->AsyncFinishAll();check("Queue drained",true);
    stage("Async search path removal");fs->RemoveSearchPaths(pathid);check("Fixture no longer mounted",!fs->FileExists(names[0],pathid));
    check("Async fixture removed",std::remove(loose)==0);return true;
}
#else
constexpr char base[]=ROOT "/mellifera-vpk-fixture.vpk";
constexpr char dir[]=ROOT "/mellifera-vpk-fixture_dir.vpk";
constexpr char chunk[]=ROOT "/mellifera-vpk-fixture_000.vpk";
constexpr char external_name[]="mellifera_probe/external.bin";
constexpr char embedded_name[]="mellifera_probe/embedded.bin";
using Bytes=std::vector<unsigned char>;
void le16(Bytes& b,unsigned n){b.push_back(n&255);b.push_back((n>>8)&255);}
void le32(Bytes& b,uint32_t n){le16(b,n&65535);le16(b,n>>16);}
void str(Bytes& b,const char* s){b.insert(b.end(),s,s+std::strlen(s)+1);}
void entry(Bytes& b,const char* name,unsigned index,unsigned offset,unsigned preload){
    str(b,name);le32(b,CRC32_ProcessSingleBuffer(data,sizeof(data)));le16(b,preload);
    le16(b,index);le32(b,offset);le32(b,sizeof(data)-preload);le16(b,0xffff);
    b.insert(b.end(),data,data+preload);
}
bool exercise(IFileSystem* fs){
    stage("Generate VPK v2 directory and chunk");
    if(access(base,F_OK)==0||access(dir,F_OK)==0||access(chunk,F_OK)==0){check("VPK fixture paths unused",false);return true;}
    Bytes tree;str(tree,"bin");str(tree,"mellifera_probe");
    entry(tree,"external",0,5,3);entry(tree,"embedded",0x7fff,0,0);
    tree.insert(tree.end(),3,0);
    Bytes header;le32(header,0x55aa1234);le32(header,2);le32(header,tree.size());le32(header,sizeof(data));le32(header,0);le32(header,0);le32(header,0);
    header.insert(header.end(),tree.begin(),tree.end());header.insert(header.end(),data,data+sizeof(data));
    Bytes chunk_data(5,0xa5);chunk_data.insert(chunk_data.end(),data+3,data+sizeof(data));
    bool a=fixture(dir,header.data(),header.size());bool b=a&&fixture(chunk,chunk_data.data(),chunk_data.size());
    check("Generated VPK files",a&&b);if(!a||!b){if(a)std::remove(dir);return true;}
    stage("Mount VPK through IFileSystem");fs->AddSearchPath(base,pathid,PATH_ADD_TO_HEAD);
    char search[1024]={};int n=fs->GetSearchPath(pathid,true,search,sizeof(search));
    std::fprintf(log_file,"vpk_path=%s length=%d\n",search,n);std::fflush(log_file);
    check("VPK registered",n>1&&std::strcmp(search,base)==0);
    for(const char* name:{external_name,embedded_name}){
        stage(name);
        check("Archive entry exists",fs->FileExists(name,pathid));
        auto h=fs->Open(name,"rb",pathid);check("Archive open",h!=FILESYSTEM_INVALID_HANDLE);
        if(!h)continue;
        check("Archive entry size",fs->Size(h)==sizeof(data));
        unsigned char buf[sizeof(data)]={};
        check("Archive payload",fs->Read(buf,sizeof(buf),h)==sizeof(buf)&&std::memcmp(buf,data,sizeof(buf))==0);
        fs->Seek(h,2,FILESYSTEM_SEEK_HEAD);unsigned char part[5]={};
        check("Archive seek and partial read",fs->Tell(h)==2&&fs->Read(part,sizeof(part),h)==sizeof(part)&&std::memcmp(part,data+2,sizeof(part))==0);
        fs->Close(h);
    }
    check("Missing archive entry rejected",!fs->FileExists("mellifera_probe/absent.bin",pathid));
    stage("Unmount VPK");check("RemoveSearchPath returned true",fs->RemoveSearchPath(base,pathid));
    check("Archive entry inaccessible after unmount",!fs->FileExists(external_name,pathid));
    stage("VPK cleanup");check("Directory fixture removed",std::remove(dir)==0);check("Chunk fixture removed",std::remove(chunk)==0);return true;
}
#endif
void run(){
    stage("Source filesystem factory");
    CommandLine()->CreateCmdLine(MELLIFERA_ASYNC_TEST?"mellifera-engine":"mellifera-engine -noasync");
    int rc=-1;auto factory=Sys_GetFactoryThis();auto* fs=factory?static_cast<IFileSystem*>(factory(FILESYSTEM_INTERFACE_VERSION,&rc)):nullptr;
    check("Filesystem interface",fs&&rc==IFACE_OK);if(!fs||rc!=IFACE_OK)return;
    stage("Filesystem Connect");bool conn=fs->Connect(factory);check("Filesystem Connect",conn);if(!conn)return;
    stage("Filesystem Init");bool init=fs->Init()==INIT_OK;check("Filesystem Init",init);
    if(init){if(!exercise(fs))return;stage("Filesystem Shutdown");fs->Shutdown();check("Filesystem Shutdown returned",true);}
    stage("Filesystem Disconnect");fs->Disconnect();check("Filesystem Disconnect returned",true);
}
}
int main(){
    consoleInit(nullptr);mkdir(ROOT,0777);log_file=std::fopen(LOG,"w");
    if(log_file){std::fprintf(log_file,"revision=%s mode=%s\n",XOF_REVISION,MELLIFERA_ASYNC_TEST?"async":"vpk");std::fflush(log_file);run();std::fprintf(log_file,"Failures: %u\n",failures);std::fclose(log_file);}
    else{++failures;std::puts("FAIL: log open");}
    std::printf("Failures: %u\nPress + to exit.\n",failures);
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);}
    consoleExit(nullptr);return failures?1:0;
}
