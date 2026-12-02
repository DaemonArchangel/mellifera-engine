#pragma once
namespace xof {
namespace static_symbols {
// Names and function addresses must remain valid throughout engine lifetime.
// Register on startup before worker threads read the table. No arbitrary dlopen.
bool add(const char* library, const char* symbol, void* address);
void* lookup(const char* library, const char* symbol, void* fallback);
}
}
