// Link-only interface probe. CI does not execute this binary.
#include "tier1/interface.h"
#include "materialsystem/imaterialsystem.h"
#if MELLIFERA_EMPTY_FACTORY
#include "shaderapi/ishaderapi.h"
#include "shaderapi/IShaderDevice.h"
#include "shaderapi/ishadershadow.h"
#include "materialsystem/idebugtextureinfo.h"
#include "materialsystem/imaterialsystemhardwareconfig.h"
#include "source_module_adapter.hpp"
void* MelliferaEmptyShaderFactory(const char*, int*);
#endif
int main(){
    CreateInterfaceFn factory=Sys_GetFactoryThis();
    if(!factory)return 1;
    int status=IFACE_FAILED;
#if MELLIFERA_EMPTY_FACTORY != 1
    auto* mat=static_cast<IMaterialSystem*>(factory(MATERIAL_SYSTEM_INTERFACE_VERSION,&status));
    if(!mat||status!=IFACE_OK)return 2;
#endif
#if MELLIFERA_EMPTY_FACTORY
    // Use the existing static-module loader, not the global InterfaceReg list.
    if(xof::source_modules::add("shaderapiempty",MelliferaEmptyShaderFactory)!=xof::RegisterResult::ok)return 3;
    auto* module=Sys_LoadModule("shaderapiempty");
    if(!module)return 4;
    CreateInterfaceFn empty=Sys_GetFactory(module);
    if(!empty||empty==factory)return 5;
    const char* versions[]={SHADER_DEVICE_MGR_INTERFACE_VERSION,SHADERAPI_INTERFACE_VERSION,
        SHADER_DEVICE_INTERFACE_VERSION,SHADERSHADOW_INTERFACE_VERSION,
        MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION,DEBUG_TEXTURE_INFO_VERSION};
    for(const char* version:versions){
        status=IFACE_FAILED;
        if(!empty(version,&status)||status!=IFACE_OK)return 6;
    }
    status=IFACE_OK;
    if(empty(MATERIAL_SYSTEM_INTERFACE_VERSION,&status)||status!=IFACE_FAILED)return 7;
    // The empty backend must not leak its interface registrations into the
    // material/global factory. Hardware config is special: MaterialSystem
    // owns its own forwarding registration, which is null before Connect.
    if(factory(SHADERAPI_INTERFACE_VERSION,nullptr))return 8;
#if MELLIFERA_EMPTY_FACTORY == 2
    if(factory(MATERIALSYSTEM_HARDWARECONFIG_INTERFACE_VERSION,nullptr))return 9;
#endif
    Sys_UnloadModule(module);
#endif
    return 0;
}
