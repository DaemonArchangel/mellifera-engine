// Link-only interface probe. Never executes in CI and does not initialize a renderer.
#include "tier1/interface.h"
#include "materialsystem/imaterialsystem.h"
#if MELLIFERA_EMPTY_FACTORY
#include "shaderapi/ishaderapi.h"
#include "shaderapi/IShaderDevice.h"
#include "shaderapi/ishadershadow.h"
#endif
int main(){
    CreateInterfaceFn factory=Sys_GetFactoryThis();
    if(!factory)return 1;
    int status=IFACE_FAILED;
#if MELLIFERA_EMPTY_FACTORY
    auto* mgr=static_cast<IShaderDeviceMgr*>(factory(SHADER_DEVICE_MGR_INTERFACE_VERSION,&status));
    if(!mgr||status!=IFACE_OK)return 2;
    if(!factory(SHADERAPI_INTERFACE_VERSION,nullptr))return 3;
    if(!factory(SHADER_DEVICE_INTERFACE_VERSION,nullptr))return 4;
    if(!factory(SHADERSHADOW_INTERFACE_VERSION,nullptr))return 5;
#else
    auto* mat=static_cast<IMaterialSystem*>(factory(MATERIAL_SYSTEM_INTERFACE_VERSION,&status));
    if(!mat||status!=IFACE_OK)return 2;
#endif
    return 0;
}
