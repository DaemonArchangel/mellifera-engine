#pragma once
// Explicit libnx mount roots; do not classify arbitrary colon-containing names
// as absolute. The engine currently mounts only SD and optional RomFS.
namespace xof { namespace horizon {
inline bool is_device_absolute(const char* path) {
    if (!path) return false;
    const char* p=path;
    const char* sd="sdmc:";
    while (*sd && *p==*sd) {++p;++sd;}
    if (!*sd && (*p=='/' || *p=='\\')) return true;
    p=path;
    const char* rom="romfs:";
    while (*rom && *p==*rom) {++p;++rom;}
    return !*rom && (*p=='/' || *p=='\\');
}
}}
