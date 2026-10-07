SHELL := /bin/bash

ROOT := $(abspath $(CURDIR)/../..)
OUT ?= $(ROOT)/.build/ai_model
CROSS ?= riscv64-unknown-elf
CC := $(CROSS)-gcc
OBJDUMP := $(CROSS)-objdump
READELF := $(CROSS)-readelf

MODEL_REPEAT ?= 1

CFLAGS := -march=rv32im_zicsr_zifencei -mabi=ilp32 -mcmodel=medany \
           -O2 -ffreestanding -fno-builtin -fno-pic -fno-stack-protector \
           -fno-asynchronous-unwind-tables -nostdlib -nostartfiles -static \
           -mno-relax -I$(CURDIR) -DMODEL_REPEAT=$(MODEL_REPEAT)
LDFLAGS := -T$(CURDIR)/link_ai_model.ld -Wl,--no-relax -Wl,--build-id=none

ELF := $(OUT)/operator_graph_smoke.elf

.PHONY: all clean info

all: $(ELF)

$(OUT):
	mkdir -p $@

$(ELF): $(CURDIR)/start.S $(CURDIR)/operator_graph_smoke.c \
        $(CURDIR)/link_ai_model.ld | $(OUT)
	$(CC) $(CFLAGS) $(LDFLAGS) $(CURDIR)/start.S \
        $(CURDIR)/operator_graph_smoke.c -lgcc -o $@
	$(OBJDUMP) -d $@ > $(@:.elf=.dump)
	$(READELF) -h -S $@ > $(@:.elf=.readelf)

info:
	@echo "ELF=$(ELF) MODEL_REPEAT=$(MODEL_REPEAT)"
	@echo "CFLAGS=$(CFLAGS)"

clean:
	rm -rf $(OUT)
