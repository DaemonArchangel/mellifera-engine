// Cold provider composition and real MaterialSystem connection lifecycle.
// No SDL video/GL Init, filesystem Init, CVar registration or full material Init.
#include <switch.h>
#include <cstdio>
#include <sys/stat.h>
#include "tier0/icommandline.h"
#include "tier1/interface.h"
#include "tier1/tier1.h"
#include "tier1/strtools.h"
#include "vstdlib/cvar.h"
#include "filesystem.h"
#include "appframework/ilaunchermgr.h"
#include "materialsystem/imaterialsystem.h"
#include "materialsystem/imaterialsystemhardwareconfig.h"
#include "shaderapi/ishaderapi.h"
#include "shaderapi/IShaderDevice.h"
#include "shaderapi/ishadershadow.h"
#include "shaderapi/ishaderutil.h"
#include "source_module_adapter.hpp"
void* CreateSDLMgr();
void* ShaderFactory(const char*,int*);
void* MelliferaEmptyShaderFactory(const char*,int*);
unsigned MelliferaTextureWorkerCount();
unsigned MelliferaRunningTextureWorkers();
extern "C" bool mellifera_exit_arm(const char*);
extern "C" void mellifera_exit_marker(const char*);
extern "C" void mellifera_exit_begin();
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
#define ROOT "sdmc:/switch/mellifera-engine-launcher-runtime"
namespace {
FILE* log_file=nullptr;
unsigned checks=0,failures=0;
void stage(const char* s){
    std::fprintf(log_file,"BEGIN: %s\n",s);std::fflush(log_file);
    std::printf("BEGIN: %s\n",s);consoleUpdate(nullptr);
}
bool check(const char* s,bool ok){
    ++checks;failures+=!ok;
    std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",s);std::fflush(log_file);
    std::printf("%s: %s\n",ok?"PASS":"FAIL",s);consoleUpdate(nullptr);return ok;
}
void* factory(const char* name,int* status){
    if(name&&!Q_strcmp(name,SDLMGR_INTERFACE_VERSION)){
        void* p=CreateSDLMgr();
        if(status)*status=p?IFACE_OK:IFACE_FAILED;
        return p;
    }
    // Explicitly reference vstdlib's real factory so its archive member and
    // static InterfaceReg constructor are retained by the linker.
    if(name && !Q_strcmp(name,CVAR_INTERFACE_VERSION)){
        CreateInterfaceFn cvFactory=VStdLib_GetICVarFactory();
        if(cvFactory)return cvFactory(name,status);
        if(status)*status=IFACE_FAILED;
        return nullptr;
    }
    return Sys_GetFactoryThis()(name,status);
}
void* query(const char* version){
    int status=IFACE_FAILED;void* p=factory(version,&status);
    return check(version,p&&status==IFACE_OK)?p:nullptr;
}
void run(){
    stage("Command line and real cold providers");
    CommandLine()->CreateCmdLine("mellifera-engine-launcher-runtime -noasync");
    auto* launcher=static_cast<ILauncherMgr*>(query(SDLMGR_INTERFACE_VERSION));
    auto* mat=static_cast<IMaterialSystem*>(query(MATERIAL_SYSTEM_INTERFACE_VERSION));
    auto* fs=static_cast<IFileSystem*>(query(FILESYSTEM_INTERFACE_VERSION));
    auto* cv=static_cast<ICvar*>(query(CVAR_INTERFACE_VERSION));
    if(!launcher||!mat||!fs||!cv)return;
    check("Real CVar QueryInterface identity",cv->QueryInterface(CVAR_INTERFACE_VERSION)==cv);
    check("CVar singleton is registered in global factory",Sys_GetFactoryThis()(CVAR_INTERFACE_VERSION,nullptr)==cv);
    check("Stable real SDL singleton",factory(SDLMGR_INTERFACE_VERSION,nullptr)==launcher);
    check("Launcher QueryInterface identity",launcher->QueryInterface(SDLMGR_INTERFACE_VERSION)==launcher);
    check("No window or GL context before Init",!launcher->GetWindowRef()&&!launcher->GetMainContext());
    check("No cold texture workers",!MelliferaTextureWorkerCount()&&!MelliferaRunningTextureWorkers());
    if(!check("Register resident empty backend",xof::source_modules::add("shaderapiempty",MelliferaEmptyShaderFactory)==xof::RegisterResult::ok))return;
    for(unsigned cycle=0;cycle<2;++cycle){
        stage(cycle?"Connect cycle 2":"Connect cycle 1");
        if(!check("Real launcher Connect",launcher->Connect(factory)))break;
        mat->SetShaderAPI("shaderapiempty");
        bool loaded=check("Material owns a loaded shader module",Sys_GetFactory("shaderapiempty")==MelliferaEmptyShaderFactory);
        bool connected=loaded&&check("Real MaterialSystem Connect",mat->Connect(factory));
        if(connected){
            check("Real filesystem dependency",ShaderFactory(FILESYSTEM_INTERFACE_VERSION,nullptr)==fs);
            check("Real cvar dependency",g_pCVar==cv);
            check("Real launcher dependency",ShaderFactory(SDLMGR_INTERFACE_VERSION,nullptr)==launcher);
            check("Shader manager identity",mat->QueryInterface(SHADER_DEVICE_MGR_INTERFACE_VERSION)==MelliferaEmptyShaderFactory(SHADER_DEVICE_MGR_INTERFACE_VERSION,nullptr));
            check("Shader device identity",mat->QueryInterface(SHADER_DEVICE_INTERFACE_VERSION)==MelliferaEmptyShaderFactory(SHADER_DEVICE_INTERFACE_VERSION,nullptr));
            check("Shader API identity",mat->QueryInterface(SHADERAPI_INTERFACE_VERSION)==MelliferaEmptyShaderFactory(SHADERAPI_INTERFACE_VERSION,nullptr));
            check("Shader shadow identity",mat->QueryInterface(SHADERSHADOW_INTERFACE_VERSION)==MelliferaEmptyShaderFactory(SHADERSHADOW_INTERFACE_VERSION,nullptr));
            check("Hardware config identity",mat->QueryInterface(MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION)==MelliferaEmptyShaderFactory(MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION,nullptr));
            check("Connect does not create window or context",!launcher->GetWindowRef()&&!launcher->GetMainContext());
            check("Connect does not start texture workers",!MelliferaTextureWorkerCount()&&!MelliferaRunningTextureWorkers());
        }
        stage("Real MaterialSystem Disconnect");
        mat->Disconnect();
        check("Shader module reference released",Sys_GetFactory("shaderapiempty")==nullptr);
        check("No stale named ShaderAPI interface",mat->QueryInterface(SHADERAPI_INTERFACE_VERSION)==nullptr);
        check("Filesystem and launcher references cleared",!ShaderFactory(FILESYSTEM_INTERFACE_VERSION,nullptr)&&!ShaderFactory(SDLMGR_INTERFACE_VERSION,nullptr));
        check("Tier1 cvar reference cleared",g_pCVar==nullptr);
        launcher->Disconnect();
        check("Launcher still cold after Disconnect",!launcher->GetWindowRef()&&!launcher->GetMainContext());
        if(!connected||failures)break;
    }
}
}
int main(){
    consoleInit(nullptr);mkdir("sdmc:/switch",0777);mkdir(ROOT,0777);
    log_file=std::fopen(ROOT "/mellifera-engine-launcher-runtime.log","w");
    if(log_file){
        std::fprintf(log_file,"revision=%s build=O0-diagnostic scope=cold-connect-only\n",XOF_REVISION);std::fflush(log_file);
        run();
        std::fprintf(log_file,"Checks: %u\nFailures: %u\n",checks,failures);std::fclose(log_file);
    }else{++failures;std::puts("FAIL: log open");}
    bool trace=mellifera_exit_arm(XOF_REVISION);
    std::printf("Checks: %u Failures: %u\nExit trace: %s\nPress + to exit.\n",checks,failures,trace?"armed":"FAILED");
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus){mellifera_exit_marker("Plus pressed");break;}consoleUpdate(nullptr);}
    mellifera_exit_marker("Before consoleExit");consoleExit(nullptr);
    mellifera_exit_marker("After consoleExit");mellifera_exit_begin();
    return failures||!trace?1:0;
}
