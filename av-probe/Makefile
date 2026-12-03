ifndef DEVKITPRO
$(error DEVKITPRO must be set)
endif
include $(DEVKITPRO)/libnx/switch_rules
REVISION ?= unknown
PORTLIBS := $(DEVKITPRO)/portlibs/switch
SDL_CONFIG := $(PORTLIBS)/bin/sdl2-config
ARCH := -march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE
CFLAGS := -O2 -g -Wall -Wextra $(ARCH) -D__SWITCH__ -I$(DEVKITPRO)/libnx/include -I$(PORTLIBS)/include $(shell $(SDL_CONFIG) --cflags) -DXOF_REVISION=\"$(REVISION)\"
LDFLAGS := $(ARCH) -specs=$(DEVKITPRO)/libnx/switch.specs -Wl,-Map,mellifera-engine-av-probe.map -L$(PORTLIBS)/lib -L$(DEVKITPRO)/libnx/lib
LIBS := $(shell $(SDL_CONFIG) --libs) -lEGL -lGLESv2 -lglapi -ldrm_nouveau -lnx -lm
.PHONY: all
all: mellifera-engine-av-probe.nro
mellifera-engine-av-probe.o: main.c
	$(CC) $(CFLAGS) -c $< -o $@
mellifera-engine-av-probe.elf: mellifera-engine-av-probe.o
	$(CC) $(LDFLAGS) $< $(LIBS) -o $@
mellifera-engine-av-probe.nro: mellifera-engine-av-probe.elf
	elf2nro $< $@
