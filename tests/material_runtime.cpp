// Actual material and empty-shader module factories and device lifecycle.
// No renderer, launcher stub, game content, or full MaterialSystem Init.
#include <switch.h>
#include <cstdio>
#include <sys/stat.h>
#include "tier0/icommandline.h"
#include "tier1/interface.h"
#include "mathlib/mathlib.h"
#include "materialsystem/imaterialsystem.h"
#include "materialsystem/materialsystem_config.h"
#include "materialsystem/imaterialsystemhardwareconfig.h"
#include "materialsystem/idebugtextureinfo.h"
#include "shaderapi/ishaderapi.h"
#include "shaderapi/IShaderDevice.h"
#include "shaderapi/ishadershadow.h"
#include "shaderapi/ishaderutil.h"
#include "source_module_adapter.hpp"
void* MelliferaEmptyShaderFactory(const char*, int*);
void* ShaderFactory(const char*, int*);
bool MelliferaStartTextureWorkers();
bool MelliferaStopTextureWorkers();
unsigned MelliferaTextureWorkerCount();
unsigned MelliferaRunningTextureWorkers();
extern "C" bool mellifera_exit_arm(const char*);
extern "C" void mellifera_exit_marker(const char*);
extern "C" void mellifera_exit_begin();
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
#define ROOT "sdmc:/switch/mellifera-engine-material-runtime"
namespace {
FILE* log_file=nullptr;
unsigned checks=0,failures=0;
void stage(const char* name){
    std::fprintf(log_file,"BEGIN: %s\n",name);std::fflush(log_file);
    std::printf("BEGIN: %s\n",name);consoleUpdate(nullptr);
}
bool check(const char* name,bool ok){
    ++checks;failures+=!ok;
    std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",name);std::fflush(log_file);
    std::printf("%s: %s\n",ok?"PASS":"FAIL",name);consoleUpdate(nullptr);return ok;
}
void* query(CreateInterfaceFn f,const char* version){
    int rc=IFACE_FAILED;void* p=f(version,&rc);
    return check(version,p&&rc==IFACE_OK)?p:nullptr;
}
void run(){
    stage("Cold texture worker ownership");
    check("No texture workers before MaterialSystem Init",MelliferaTextureWorkerCount()==0&&MelliferaRunningTextureWorkers()==0);
    stage("Command line and MathLib");
    CommandLine()->CreateCmdLine("mellifera-engine-material-runtime");
    MathLib_Init(2.2f,2.2f,0.0f,2,false,false,false,false);
    stage("MaterialSystem global factory");
    auto global=Sys_GetFactoryThis();if(!check("Global factory",global!=nullptr))return;
    auto* mat=static_cast<IMaterialSystem*>(query(global,MATERIAL_SYSTEM_INTERFACE_VERSION));
    auto* config=static_cast<MaterialSystem_Config_t*>(query(global,MATERIALSYSTEM_CONFIG_VERSION));
    auto* util=static_cast<IShaderUtil*>(query(ShaderFactory,SHADER_UTIL_INTERFACE_VERSION));
    if(!mat||!config||!util)return;
    check("Material shader utility owns config",&util->GetConfig()==config);
    stage("Named shader module");
    if(!check("Register shaderapiempty",xof::source_modules::add("shaderapiempty",MelliferaEmptyShaderFactory)==xof::RegisterResult::ok))return;
    auto* module=Sys_LoadModule("shaderapiempty");
    if(!check("Load named module",module!=nullptr))return;
    auto empty=Sys_GetFactory(module);
    if(!check("Named factory distinct",empty&&empty!=global)){Sys_UnloadModule(module);return;}
    auto* mgr=static_cast<IShaderDeviceMgr*>(query(empty,SHADER_DEVICE_MGR_INTERFACE_VERSION));
    auto* dev=static_cast<IShaderDevice*>(query(empty,SHADER_DEVICE_INTERFACE_VERSION));
    auto* api=query(empty,SHADERAPI_INTERFACE_VERSION);
    auto* shadow=query(empty,SHADERSHADOW_INTERFACE_VERSION);
    auto* hw=static_cast<IMaterialSystemHardwareConfig*>(query(empty,MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION));
    auto* debug=query(empty,DEBUG_TEXTURE_INFO_VERSION);
    int rc=IFACE_OK;
    check("Named factory rejects material interface",!empty(MATERIAL_SYSTEM_INTERFACE_VERSION,&rc)&&rc==IFACE_FAILED);
    check("Global shader API not leaked",global(SHADERAPI_INTERFACE_VERSION,nullptr)==nullptr);
    check("Global hardware config remains unconnected",global(MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION,nullptr)==nullptr);
    if(mgr&&dev&&api&&shadow&&hw&&debug){
        stage("Empty device manager Connect");
        if(check("Manager Connect using real ShaderFactory",mgr->Connect(ShaderFactory))){
            stage("Empty device manager Init");
            check("Set diagnostic adapter",mgr->SetAdapter(0,0));
            if(check("Manager Init",mgr->Init()==INIT_OK)){
                check("No real graphics adapters",mgr->GetAdapterCount()==0);
                check("No real display modes",mgr->GetModeCount(0)==0);
                stage("Mode factory and device identity");
                ShaderDeviceInfo_t mode;
                auto modeFactory=mgr->SetMode(nullptr,0,mode);
                if(check("Mode factory",modeFactory!=nullptr)){
                    check("Mode device identity",modeFactory(SHADER_DEVICE_INTERFACE_VERSION,nullptr)==dev);
                    check("Mode API identity",modeFactory(SHADERAPI_INTERFACE_VERSION,nullptr)==api);
                    check("Mode shadow identity",modeFactory(SHADERSHADOW_INTERFACE_VERSION,nullptr)==shadow);
                }
                check("Manager hardware config identity",mgr->QueryInterface(MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION)==hw);
                int w=-1,h=-1;dev->GetBackBufferDimensions(w,h);
                check("Headless backbuffer metadata",w==1024&&h==768);
                dev->GetWindowSize(w,h);check("No headless window",w==0&&h==0);
                check("Headless reported DX level",hw->GetDXSupportLevel()==90&&hw->GetMaxDXSupportLevel()==90);
                stage("Live shared material config");
                const int old=config->dxSupportLevel;
                config->dxSupportLevel=60;
                check("DX60 disables cubemaps",!hw->SupportsCubeMaps());
                config->dxSupportLevel=90;
                check("DX90 enables cubemaps",hw->SupportsCubeMaps());
                config->dxSupportLevel=old;
                check("Original config restored",config->dxSupportLevel==old);
                stage("Empty manager Shutdown");
                mgr->Shutdown();check("Shutdown returned",true);
            }
            stage("Empty manager Disconnect");
            mgr->Disconnect();check("Disconnect returned",true);
            check("Material utility survives empty Disconnect",&util->GetConfig()==config);
            stage("Empty manager reconnect");
            if(check("Manager reconnect",mgr->Connect(ShaderFactory))){
                check("Reconnected config accessible",hw->SupportsCubeMaps()==!(config->dxSupportLevel>0&&config->dxSupportLevel<70));
                mgr->Disconnect();
            }
        }
    }
    stage("Actual texture worker start and join");
    for(unsigned cycle=0;cycle<2;++cycle){
        if(!check("Start both texture workers",MelliferaStartTextureWorkers()))break;
        check("Two owned worker handles",MelliferaTextureWorkerCount()==2);
        for(unsigned retry=0;retry<200&&MelliferaRunningTextureWorkers()!=2;++retry)
            svcSleepThread(1000000);
        check("Both actual worker entrypoints running",MelliferaRunningTextureWorkers()==2);
        check("Join both texture workers",MelliferaStopTextureWorkers());
        if(!check("No remaining worker handles or running workers",MelliferaTextureWorkerCount()==0&&MelliferaRunningTextureWorkers()==0))break;
    }
    stage("Named module unload");Sys_UnloadModule(module);
    check("Global MaterialSystem survives unload",global(MATERIAL_SYSTEM_INTERFACE_VERSION,nullptr)==mat);
    stage("Named module reload");
    auto* again=Sys_LoadModule("shaderapiempty");
    if(check("Reload resident module",again!=nullptr)){
        auto reloaded=Sys_GetFactory(again);
        check("Reload factory identity",reloaded==empty);
        if(reloaded)check("Reload device identity",reloaded(SHADER_DEVICE_INTERFACE_VERSION,nullptr)==dev);
        Sys_UnloadModule(again);
    }
}
}
int main(){
    consoleInit(nullptr);mkdir("sdmc:/switch",0777);mkdir(ROOT,0777);
    log_file=std::fopen(ROOT "/mellifera-engine-material-runtime.log","w");
    if(log_file){
        std::fprintf(log_file,"revision=%s build=O0-diagnostic\n",XOF_REVISION);std::fflush(log_file);
        const u64 start=armGetSystemTick();
        run();
        std::fprintf(log_file,"Checks: %u\nFailures: %u\nDiagnostic wall ms: %.3f\n",checks,failures,1000.0*double(armGetSystemTick()-start)/armGetSystemTickFreq());
        std::fclose(log_file);
    }else{++failures;std::puts("FAIL: log open");}
    bool tracing=mellifera_exit_arm(XOF_REVISION);
    std::printf("Checks: %u Failures: %u\nExit trace: %s\nPress + to exit.\n",checks,failures,tracing?"armed":"FAILED");
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus){mellifera_exit_marker("Plus pressed");break;}consoleUpdate(nullptr);}
    mellifera_exit_marker("Before consoleExit");
    consoleExit(nullptr);
    mellifera_exit_marker("After consoleExit");
    mellifera_exit_begin();
    return failures||!tracing?1:0;
}
