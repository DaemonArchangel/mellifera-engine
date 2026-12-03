// Link-only: real provider composition, no execution in CI or NRO packaging.
#include "tier1/interface.h"
#include "appframework/ilaunchermgr.h"
#include "materialsystem/imaterialsystem.h"
#include "source_module_adapter.hpp"
#include "tier1/strtools.h"
#include "vstdlib/cvar.h"
void* CreateSDLMgr();
void* MelliferaEmptyShaderFactory(const char*, int*);
static void* LauncherMaterialFactory(const char* name,int* status){
    if(name && !Q_strcmp(name,SDLMGR_INTERFACE_VERSION)){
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
int main(){
    auto* launcher=static_cast<ILauncherMgr*>(LauncherMaterialFactory(SDLMGR_INTERFACE_VERSION,nullptr));
    auto* mat=static_cast<IMaterialSystem*>(LauncherMaterialFactory(MATERIAL_SYSTEM_INTERFACE_VERSION,nullptr));
    auto* cv=static_cast<ICvar*>(LauncherMaterialFactory(CVAR_INTERFACE_VERSION,nullptr));
    if(!launcher||!mat||!cv)return 1;
    if(xof::source_modules::add("shaderapiempty",MelliferaEmptyShaderFactory)!=xof::RegisterResult::ok)return 2;
    if(!launcher->Connect(LauncherMaterialFactory))return 3;
    mat->SetShaderAPI("shaderapiempty");
    bool connected=mat->Connect(LauncherMaterialFactory);
    mat->Disconnect();
    launcher->Disconnect();
    return connected?0:4;
}
