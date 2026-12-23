# CosmoFighter MD port - build v1.0.1
# Needs: python3, binutils-m68k-linux-gnu (m68k-linux-gnu-as / -ld / -objcopy)
# Input:  ROMSET = MAME set "sonicfgt" (zip, or zip containing sonicfgt.zip, or folder)
ROMSET  ?= roms/sonicfgt.zip
VERSION ?= 1.0.1
AS      = m68k-linux-gnu-as
LD      = m68k-linux-gnu-ld
OBJCOPY = m68k-linux-gnu-objcopy
Z80AS   = z80-unknown-coff-as
Z80COPY = z80-unknown-coff-objcopy
OUT     = build
ALLOC_MODE ?= 5
EXPERIMENT ?= 0
# voices (v0.04): VOICE_RATE = DAC data rate in Hz (7850 = 2 NTSC lines per sample, no
# jitter; 15700 = 1 line; 8000 = v0.03), VOICE_INTERP = sinc (band-limited) or hold,
# ROM4M=1 = 4 MiB cartridge (needed above ~10 kHz)
VOICE_RATE ?= 8000
VOICE_INTERP ?= sinc
ROM4M ?= 0
# PACE_TIMED=1: Z80 player paced by counted T-states (DLY/FRAC per region); 0 = V counter pacing
PACE_TIMED ?= 1
# YMQ=1 (v0.05): music YM writes go through a queue in Z80 RAM, written by the Z80 (one bus grab per frame)
YMQ ?= $(if $(filter 1,$(PACE_TIMED)),$(shell python3 -c "print(1 if $(VOICE_RATE) <= 12000 else 0)"),0)
# DUCK_TL: music FM carrier attenuation while a voice plays, in 0.75 dB steps (0 = off)
DUCK_TL ?= 4
DUCK_RATE ?= 2
STEP_NTSC = $(shell python3 -c "r=$(VOICE_RATE); print(0 if r>=15700 else round(r*256/15700))")
PACE = $(shell python3 -c "import math;r=$(VOICE_RATE);\
B=168+52*$(YMQ);f=lambda c:(lambda P:(int((P-B)//13),min(255,round(((P-B)-13*int((P-B)//13))/12*256))))(c/r-3);\
a=f(3579545);b=f(3546895);print(a[0],a[1],b[0],b[1])")
DLY_NTSC = $(word 1,$(PACE))
FRAC_NTSC = $(word 2,$(PACE))
DLY_PAL = $(word 3,$(PACE))
FRAC_PAL = $(word 4,$(PACE))
STEP_PAL = $(shell python3 -c "r=$(VOICE_RATE); print(0 if r>=15556 else min(255,round(r*256/15556)))")
ROM4M_ARG = $(if $(filter 1,$(ROM4M)),--rom4m,)
# PROFILE=1: test-only build that counts the idle time of the game's frame loop (patches 0x3E1C)
PROFILE ?= 0
# HGROUP: CRAM colours written per horizontal blank by the palette-split H-int (4 = v0.03)
HGROUP ?= 4
# SEP_FILTER=1: separation changes re-allocate only when they can change the result
SEP_FILTER ?= 1
SEP_HOLD ?= 2
# KEY_FILTER=1: usage changes that cannot change the picture do not re-allocate
KEY_FILTER ?= 1
KEY_HOLD ?= 8
# SPLIT_COOL: VBlanks a pair that touched during its split stays merged
SPLIT_COOL ?= 0
# Y_EVERY: measure sprite Y edges every n VBlanks (1, 2 or 4); SPLIT_GAP: minimum gap (lines)
Y_EVERY ?= 2
SPLIT_GAP ?= 12
# mode 4 experiment (v0.04): merge cost below which a lossy merge is preferred to an H-int split
SPLIT_PEN ?= 0
# mode 5: 1 = use the precomputed H-int split plans, 0 = never split (plans A only)
M5_SPLIT ?= 1
# OBJ_FAST (v0.07): 1 = fast sprite piece loop (same output), 0 = v0.06 loop
OBJ_FAST ?= 1
# HINT_STALE (v0.07): 1 = ignore an H-int left pending by a VBlank handler longer than a frame
HINT_STALE ?= 1
# EDGE_LATE (v0.07): 1 = measure sprite edges / separation after the arcade VBlank work, not before its DMA
EDGE_LATE ?= $(OBJ_FAST)
# HDIAG (v0.06, hardware investigation of the H-int split): 0 normal, 1 write only the colours that change,
# 2 mark the split lines (backdrop magenta while the H-int writes)
HDIAG ?= 0
# PAL compensation (experimental): 0 off, 1 arcade VBlank handler 6 times per 5 VBlanks, 2 = 1 + extra logic frames
PALCOMP ?= 0
PATCH_EXTRA = $(if $(filter 1,$(PROFILE)),--profile,)
ALLOC_FLOOR ?= 32
# colour LUT: lab = nearest MD colour in CIELAB (default), chan = per-channel rounding
COLOR_QUANT ?= lab
export COLOR_QUANT
ROM     = $(OUT)/CosmoFighter_MD_v$(VERSION).bin

all: $(ROM)

$(OUT)/sonicfgt_68k.bin: tools/rebuild_rom.py
	mkdir -p $(OUT)
	python3 -I tools/rebuild_rom.py $(ROMSET) $(OUT)

# every build option goes into the stamp: a changed option rebuilds the compat layer
# (v0.04 fix: before, "make VOICE_RATE=... " or "DUCK_TL=..." could reuse a stale md_compat.o)
CONFIG = $(EDGE_LATE) $(HINT_STALE) $(OBJ_FAST) $(HDIAG) $(PALCOMP) $(M5_SPLIT) $(ALLOC_MODE) $(ALLOC_FLOOR) $(EXPERIMENT) $(PROFILE) $(HGROUP) $(SEP_FILTER) $(SEP_HOLD) $(KEY_FILTER) $(KEY_HOLD) $(SPLIT_PEN) $(SPLIT_COOL) $(Y_EVERY) $(SPLIT_GAP) $(DUCK_TL) $(DUCK_RATE) $(STEP_NTSC) $(STEP_PAL) $(PACE_TIMED) $(PACE) $(VOICE_RATE) $(VOICE_INTERP) $(ROM4M) $(YMQ)
$(OUT)/config.stamp: FORCE
	@mkdir -p $(OUT); echo '$(CONFIG)' | cmp -s - $@ || echo '$(CONFIG)' > $@

$(OUT)/title_text.bin: tools/mktitletext.py
	mkdir -p $(OUT)
	python3 -I tools/mktitletext.py $@

$(OUT)/md_compat.o: src/md_compat.s src/ram_layout.inc $(OUT)/config.stamp $(OUT)/title_text.bin src/mode5_table.bin
	mkdir -p $(OUT)
	$(AS) -m68000 -I src -I $(OUT) --defsym ALLOC_MODE=$(ALLOC_MODE) --defsym M5_SPLIT=$(M5_SPLIT) --defsym HDIAG=$(HDIAG) --defsym OBJ_FAST=$(OBJ_FAST) --defsym HINT_STALE=$(HINT_STALE) --defsym EDGE_LATE=$(EDGE_LATE) --defsym PALCOMP=$(PALCOMP) --defsym ALLOC_FLOOR=$(ALLOC_FLOOR) --defsym EXPERIMENT=$(EXPERIMENT) --defsym PROFILE=$(PROFILE) --defsym HGROUP=$(HGROUP) --defsym SEP_FILTER=$(SEP_FILTER) --defsym SEP_HOLD=$(SEP_HOLD) --defsym KEY_FILTER=$(KEY_FILTER) --defsym KEY_HOLD=$(KEY_HOLD) --defsym SPLIT_PEN=$(SPLIT_PEN) --defsym SPLIT_COOL=$(SPLIT_COOL) --defsym Y_EVERY=$(Y_EVERY) --defsym SPLIT_GAP=$(SPLIT_GAP) --defsym DUCK_TL=$(DUCK_TL) --defsym DUCK_RATE=$(DUCK_RATE) --defsym Z80STEP_NTSC=$(STEP_NTSC) --defsym Z80STEP_PAL=$(STEP_PAL) --defsym YMQ=$(YMQ) --defsym PACE_TIMED=$(PACE_TIMED) --defsym Z80DLY_NTSC=$(DLY_NTSC) --defsym Z80FRAC_NTSC=$(FRAC_NTSC) --defsym Z80DLY_PAL=$(DLY_PAL) --defsym Z80FRAC_PAL=$(FRAC_PAL) -a=$(OUT)/md_compat.lst -o $@ $<

$(OUT)/md_compat.bin: $(OUT)/md_compat.o
	$(LD) -Ttext=0x080000 -e MD_Reset -o $(OUT)/md_compat.elf $<
	$(OBJCOPY) -O binary -j .text $(OUT)/md_compat.elf $@
	m68k-linux-gnu-nm -n $(OUT)/md_compat.elf > $(OUT)/md_compat.sym

# uPD7759 samples: decode (MAME algorithm) -> 8-bit PCM 8000 Hz -> ROM gaps + Z80 table
$(OUT)/sound.stamp: FORCE
	@mkdir -p $(OUT); echo '$(VOICE_RATE) $(VOICE_INTERP) $(ROM4M) $(PACE_TIMED) $(EXPERIMENT) $(YMQ)' | cmp -s - $@ || echo '$(VOICE_RATE) $(VOICE_INTERP) $(ROM4M) $(PACE_TIMED) $(EXPERIMENT) $(YMQ)' > $@

$(OUT)/sound/pcm_md.bin: $(OUT)/sonicfgt_68k.bin tools/upd7759_extract.py $(OUT)/sound.stamp
	mkdir -p $(OUT)/sound
	python3 -I tools/upd7759_extract.py $(OUT)/sonicfgt_upd7759.bin $(OUT)/sonicfgt_68k.bin $(OUT)/sound --pcm-rate $(VOICE_RATE) --interp $(VOICE_INTERP)

$(OUT)/sound/z80_table.inc: $(OUT)/sound/pcm_md.bin tools/build_sound.py
	python3 -I tools/build_sound.py $(OUT)/sound/pcm_md.json $(OUT)/sound/pcm_md.bin $(OUT)/sound $(ROM4M_ARG)

$(OUT)/z80drv.bin: src/z80_driver.s $(OUT)/sound/z80_table.inc $(OUT)/sound.stamp
	$(Z80AS) --defsym YMQ=$(YMQ) --defsym PACE_TIMED=$(PACE_TIMED) --defsym EXPERIMENT=$(EXPERIMENT) -I $(OUT)/sound -a=$(OUT)/z80_driver.lst -o $(OUT)/z80_driver.o $<
	$(Z80COPY) -O binary $(OUT)/z80_driver.o $@
	python3 -I -c "import sys; d=open(sys.argv[1],'rb').read(); assert len(d)<=0x2000; open(sys.argv[1],'wb').write(d+bytes(0x2000-len(d)))" $@

$(ROM): $(OUT)/sonicfgt_68k.bin $(OUT)/md_compat.bin $(OUT)/z80drv.bin tools/patch_md.py src/ram_layout.json
	python3 -I tools/patch_md.py $(OUT)/sonicfgt_68k.bin $(OUT)/md_compat.bin src/ram_layout.json $@ $(OUT)/patchlog_v$(VERSION).txt \
		--blob 0A0000:$(OUT)/z80drv.bin:"Z80 sample player image" \
		--blob 0A2000:$(OUT)/sound/pcm_region0.bin:"uPD7759 samples as 8-bit PCM, part 1" \
		--blob 180000:$(OUT)/sound/pcm_region1.bin:"uPD7759 samples as 8-bit PCM, part 2" $(PATCH_EXTRA) \
		$(if $(filter 1,$(ROM4M)),--rom4m --blob 200000:$(OUT)/sound/pcm_region2.bin:"uPD7759 samples as 8-bit PCM part 3",)
	python3 -I tools/make_ips.py $(OUT)/sonicfgt_68k.bin $@ $(OUT)/CosmoFighter_MD_v$(VERSION).ips
	python3 -I tools/patch_md.py $(OUT)/sonicfgt_68k.bin $(OUT)/md_compat.bin src/ram_layout.json $(OUT)/code_only.bin $(OUT)/code_only_patchlog.txt \
		--blob 0A0000:$(OUT)/z80drv.bin:"Z80 sample player image" $(PATCH_EXTRA) $(ROM4M_ARG) > /dev/null
	python3 -I tools/make_ips.py $(OUT)/sonicfgt_68k.bin $(OUT)/code_only.bin $(OUT)/CosmoFighter_MD_v$(VERSION)_code.ips
	rm -f $(OUT)/code_only.bin $(OUT)/code_only_patchlog.txt
	sha256sum $@ $(OUT)/CosmoFighter_MD_v$(VERSION).ips $(OUT)/CosmoFighter_MD_v$(VERSION)_code.ips > $(OUT)/SHA256SUMS_v$(VERSION).txt

# experimental palette allocators: 0 = v0.01 (bg lines only), 1 = share/free/nearest,
# 2 = 1 + bg-line steal, 3 = cheapest merge with distance matrix, 4 = 3 + H-int palette split (default)
variants:
	for m in 0 1 2 3 4 5; do $(MAKE) -s clean-compat; $(MAKE) -s ALLOC_MODE=$$m $(ROM) && cp $(ROM) $(OUT)/variant_alloc$$m.bin; done
	$(MAKE) -s clean-compat; $(MAKE) -s $(ROM)

clean-sound:
	rm -rf $(OUT)/sound $(OUT)/z80drv.bin $(OUT)/z80_driver.o

clean-compat:
	rm -f $(OUT)/md_compat.o $(OUT)/md_compat.bin $(ROM)

clean:
	rm -rf $(OUT)

.PHONY: all clean clean-compat clean-sound variants FORCE
FORCE:
