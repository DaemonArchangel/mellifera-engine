ifndef DEVKITPRO
$(error DEVKITPRO must be set)
endif
include $(DEVKITPRO)/libnx/switch_rules
REVISION ?= unknown
ARCH := -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
CXXFLAGS := -std=c++17 -O2 -g -Wall -Wextra $(ARCH) -D__SWITCH__ -I$(DEVKITPRO)/libnx/include -DXOF_REVISION=\"$(REVISION)\"
LDFLAGS := $(ARCH) -specs=$(DEVKITPRO)/libnx/switch.specs -Wl,-Map,mellifera-engine-module-probe.map -L$(DEVKITPRO)/libnx/lib
.PHONY: all
all: mellifera-engine-module-probe.nro
main.o: main.cpp ../platform/module_registry.hpp
	$(CXX) $(CXXFLAGS) -c $< -o $@
module_registry.o: ../platform/module_registry.cpp ../platform/module_registry.hpp
	$(CXX) $(CXXFLAGS) -c $< -o $@
mellifera-engine-module-probe.elf: main.o module_registry.o
	$(CXX) $(LDFLAGS) $^ -lnx -o $@
mellifera-engine-module-probe.nro: mellifera-engine-module-probe.elf
	elf2nro $< $@
