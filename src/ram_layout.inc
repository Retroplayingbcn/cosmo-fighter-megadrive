| RAM used by the compat layer: 0xFF0580-0xFF09FF.
| v0.01/v0.02-dev used 0xFFE580-0xFFE9FF, but a full play-through with a MAME
| write tap (tools/mame/sync_capture.lua WTAP=) showed the game clearing
| 0xFFE200-0xFFF1FF at 0x4748 on scene changes (and so wiping the palette
| shadow and allocator state on MD).  Same run, arcade: 0xFF0000-0xFF7FFF was
| never written after boot, and the boot clear (0x3C00) only covers
| 0xFF8000-0xFFFBFF.  Status: VERIFIED for one full game (attract, coin, all
| stages, final boss, ending) - see docs/test/RAM_CHECK_v0.02.txt.
        .equ    COMPAT_RAM_START, 0xFF0580
        .equ    COMPAT_RAM_SIZE,  0x0A80    | v0.03: + 0xFF0A00-0xFF0BFF; v0.04: + 0xFF0C00-0xFF0FFF
        .equ    SH_IO,      0xFF0580    | 315-5296 image: reg n at SH_IO+n (odd lanes used)
        .equ    SH_PROT,    0xFF05A1    | was 0x800001 (prot / palette base latch)
        .equ    SH_CTRL,    0xFF05A3    | was 0x800201 (display enable / prot reset)
        .equ    SH_UPD,     0xFF05A5    | was 0x880001 (uPD7759 data port)
        .equ    MD_FRAMES,  0xFF05A8    | long, VBlank counter of the compat layer
        .equ    PAL_SHADOW, 0xFF0600    | 0x400 bytes = C-2 colour RAM bank 0 (0x200 words)
| v0.02 palette allocator state (inside the same verified-quiet region)
        .equ    SPR_CNT,    0xFF05B0    | 4 words: sprite cells per C-2 sprite line (this frame)
        .equ    SPR_USE,    0xFF05B8    | 4 words: same, last complete frame
        .equ    BG_ACC,     0xFF05C0    | 4 words: bg cells per line (scan in progress)
        .equ    BG_USE,     0xFF05C8    | 4 words: bg cells per line (last full scan)
        .equ    SPR_MAP,    0xFF05D0    | 4 words: OR mask (MD line << 13) per C-2 sprite line
        .equ    MD_SRC,     0xFF05D8    | 4 words: PAL_SHADOW byte offset shown in MD line m
        .equ    SPR_ORDER,  0xFF05E0    | 4 bytes
        .equ    SCAN_POS,   0xFF05E4    | word
        .equ    SPR_SEEN,   0xFF05E6    | word
        .equ    STEAL_FLAG, 0xFF05E8    | word
        .equ    VDP_OK,     0xFF05EA    | word: VDP may be touched this VBlank
        .equ    ALLOC_KEY,  0xFF05EC    | word
        .equ    PAL_DIRTY,  0xFF05EE    | word
        .equ    ASG,        0xFF05F0    | 4 words (mode 3)
        .equ    UPD_REQS,   0xFF05F8    | byte: uPD7759 requests forwarded to the Z80 (test counter)
        | 0xFF05F9-0xFF05FF free
| v0.03 additions (0xFF0A00-0xFF0AFF, same never-written 0xFF0000-0xFF7FFF block)
        .equ    SPR_YACC,   0xFF0A00    | 4 words top (min Y) + 4 words bottom (max Y+h), SAT coords, this frame
        .equ    SPR_YLO,    0xFF0A10    | 4 words: top edge per C-2 sprite line, last complete frame
        .equ    SPR_YHI,    0xFF0A18    | 4 words: bottom edge (exclusive)
        .equ    SEPOK,      0xFF0A80    | 64 bytes: [s*16+t*2] != 0 if sprite lines s,t are vertically apart (matrix layout)
        .equ    SEP_MASK,   0xFF0A40    | word: 6 pair bits of SEPOK (this frame)
        .equ    SEP_KEY,    0xFF0A42    | word: SEP_MASK used by the last allocation
        .equ    SPLIT_S,    0xFF0A44    | word: sprite line*2 that follows SPLIT_T in a split line, -1 none
        .equ    SPLIT_T,    0xFF0A46    | word
        .equ    SPLIT_M,    0xFF0A48    | word: MD line*2 shared by the split pair, -1 none
        .equ    HINT_ARM,   0xFF0A4A    | word: 2 armed, 1 ours (done/failed), 0 not ours
        .equ    HINT_CMD,   0xFF0A4C    | long: CRAM write command, colour 1 of SPLIT_M
        .equ    HINT_BUF,   0xFF0A50    | 15 words: bottom-band palette (CRAM words)
        .equ    SPLIT_OK,   0xFF0A70    | long: frames where the H-int wrote the bottom palette
        .equ    SPLIT_MISS, 0xFF0A74    | long: H-int found the main loop busy (bottom band wrong)
        .equ    SPLIT_ARMS, 0xFF0A78    | long: frames armed
        .equ    SPLIT_LINE, 0xFF0A7C    | word: screen line of the last switch (test info)


| profiling counters (read by tools/mame/sync_capture.lua)
.equ PROF_ALLOC,  0xFF0AC0      | AllocPalettes runs (long)
.equ PROF_VLINES, 0xFF0AC4      | scan lines spent in MD_VInt before the arcade handler (long)
.equ PROF_HLINES, 0xFF0AC8      | scan lines spent in HInt (long)
.equ PROF_V0,     0xFF0ACC      | byte
.equ PROF_H0,     0xFF0ACD      | byte
.equ SPLIT_BUFS,  0xFF0AD0      | 15 words: CRAM colours of sprite line SPLIT_S
.equ HINT_PTR,    0xFF0AF0      | long: bottom-band colours for the H-int (SPLIT_BUFS or SPLIT_BUFT)
.equ SPLIT_CKEY,  0xFF0AF4      | long: key of the cached buffers
.equ SPLIT_BUFT,  HINT_BUF      | 15 words: CRAM colours of sprite line SPLIT_T
.equ DMAT,        0xFF0B00      | 64 bytes: Alloc3 distance matrix (cached)
.equ DKEY,        0xFF0B40      | 12 bytes: PAL_GEN, used-line mask, MD_SRC of DMAT
.equ PAL_GEN,     0xFF0B4C      | word: bumped whenever the game is about to write colours
.equ PROF_DMAT,   0xFF0B50      | long: matrix rebuilds
.equ SPLIT_FALLS, 0xFF0B54      | long: VBlanks where the split pair touched (one line shown)
.equ SEP_FORCE,   0xFF0B58      | byte: run SepScan next VBlank
.equ PROF_LATE,   0xFF0B5C      | long: VBlank handler entered at V < 224 (arcade code held IRQ6 back)
.equ SPLIT_LOST,  0xFF0B60      | long: split armed but no H-int before the next VBlank
.equ SPLIT_SKIP,  0xFF0B64      | long: split active but the VBlank could not touch the VDP
.equ Z80_ACTIVE,  0xFF0B68      | byte: Z80 playing or command pending (YM writes need the bus)
.equ SPLIT_LATE,  0xFF0B6C      | long: splits armed after the VBlank (poll mode)

| ---- v0.04 (0xFF0C00-0xFF0FFF) ----
.equ IDLE_LAST,   0xFF0C00      | word: idle iterations of the game's frame wait loop (0x3E16), PROFILE builds
.equ IDLE_SUM,    0xFF0C04      | long: sum of IDLE_LAST
.equ IDLE_N,      0xFF0C08      | long: game frames
.equ HV_STAMP,    0xFF0C10      | 8 words: HV counter stamps (PROFILE builds)
.equ PROF_MARK,   0xFF0C20      | word: profiler marks id*2 / id*2+1 (PROFILE builds, MAME PROFMARK)
.equ YM_CNT,      0xFF0C30      | long: YM writes by the game (PROFILE builds)
.equ DCACHE,      0xFF0C40      | 8x8 words: palette distance per source-line pair, -1 = unknown (v0.04)
.equ HB_OVR,      0xFF0CE0      | long: H-int CRAM groups still writing after the blank (PROFILE builds)
.equ ALLOC_MERGED, 0xFF0CE4     | byte: last allocation merged two different palettes (v0.04)
.equ DIRTY_SEP,   0xFF0CE5      | byte (PROFILE)
.equ R_KEY,       0xFF0CE8      | long (PROFILE): allocations caused by an AllocKey change
.equ R_PAL,       0xFF0CEC      | long (PROFILE): ... by a colour RAM write
.equ R_SEP,       0xFF0CF0      | long (PROFILE): ... by a separation change
.equ SEP_CAND,    0xFF0CF4      | word: separation pattern waiting for confirmation (v0.04)
.equ SEP_CNT,     0xFF0CF6      | byte: scans that saw SEP_CAND
.equ LCOPY,       0xFF0D00      | 8 x 32 bytes: colours of each source line when DCACHE was filled
.equ KEY_CAND,    0xFF0CF8      | word: AllocKey waiting for confirmation (v0.04)
.equ KEY_CNT,     0xFF0CFA      | byte
.equ PRESSURE,    0xFF0CFB      | byte: last allocation had more palettes than MD lines (v0.04)
.equ COOL_END,    0xFF0CFC      | long: MD_FRAMES until which COOL_S/COOL_T are not split (v0.04)
.equ COOL_S,      0xFF0E00      | word
.equ COOL_T,      0xFF0E02      | word
.equ Y_ON,        0xFF0E04      | byte: ObjOut measures sprite Y edges this frame (v0.04)
.equ SPLIT_TU,    0xFF0E06      | byte: v0.06 tight split of the current record (0x80 | u*2), 0 none
.equ DUCK_CUR,    0xFF0E05      | byte: current ducking (TL steps of 0.75 dB) (v0.04)
.equ DUCK_SH,     0xFF0E10      | 2 x 32 bytes: FM TL/algorithm shadow per part (ducking)
| ---- v0.05 ----
.equ YMQ_N,       0xFF0E50      | word: bytes in YMQ_BUF (4 per YM write)
.equ YMQ_LOST,    0xFF0E54      | long: flushes that found the Z80 queue full (retried)
.equ YMQ_PEAK,    0xFF0E58      | word: largest batch handed to YMFlush (bytes)
.equ PAUSED,      0xFF0E5A      | byte: game paused with Start (v0.05)
.equ PAD_PREV,    0xFF0E5B      | byte: last TH=0 pad read (Start edge)
.equ TITLE_ON,    0xFF0E5C      | byte: title credit shown (v0.05)
.equ TXT_LINE,    0xFF0E5D      | byte: its MD palette line
.equ TXT_IDX,     0xFF0E5E      | byte: text colour index
.equ TXT_SH,      0xFF0E5F      | byte: shadow colour index
.equ TXT_SAVE,    0xFF0E80      | 28 words: plane A cells under the title credit
.equ YMQ_BUF,     0xFF0EC0      | 80 x (port 0/2, reg, data, -): YM writes waiting for the next flush
.equ YMQ_MAX,     80
| ---- v0.05 mode 5 (precomputed palette plans) ----
.equ M5_GEN,      0xFF0E60      | word: PAL_GEN of the cached lookup
.equ M5_MASK,     0xFF0E62      | word: used-line mask of the cached lookup
.equ M5_REC,      0xFF0E64      | long: record of the cached lookup (0 = miss)
.equ M5_HIT,      0xFF0E68      | long: allocations served by the table
.equ M5_MISS,     0xFF0E6C      | long: allocations left to the dynamic allocator
.equ M5_VALID,    0xFF0E70      | byte: cache valid
| ---- v0.05.1 mode 5 plan C (bg lines covered once the scene has settled) ----
.equ M5_TWAIT,    0xFF0E78      | word: BG_AGE at which the cached record switches to plan C (0xFFFF none)
.equ BG_AGE,      0xFF0E7A      | word: game frames since the bg state (used bg lines + colours) changed
.equ LAST_GF,     0xFF0E7C      | word: game frame counter (0xFF8004) seen by the last VBlank
.equ M5_CNOW,     0xFF0E7E      | byte: plan C applied by the last allocation (statistics/tests)
.equ BG_SIG,      0xFF0EB8      | long: signature of the bg state
.equ M5_CHIT,     0xFF0EBC      | long: allocations that applied a plan C
| ---- v0.05 PAL compensation (experimental) ----
.equ PAL_ACC,     0xFF0E71      | byte: VBlank count modulo 5
.equ PAL_TWICE,   0xFF0E72      | byte: this VBlank runs the arcade handler twice
.equ PAL_BONUS,   0xFF0E73      | byte: logic frames owed to the main loop
.equ PAL_EXTRA,   0xFF0E74      | long: doubled VBlanks (statistics)
| ---- v0.06 H-int investigation builds (HDIAG) ----
.equ HSP_N,       0xFF0B70      | word: colours that differ between the two palettes of the split (HDIAG 1)
.equ HSP_LIST,    0xFF0B72      | 15 x (CRAM command.l, colour.w) (HDIAG 1), up to 0xFF0BCB
.equ BACKDROP,    0xFF0BCC      | word: CRAM colour of the backdrop, restored after the marker (HDIAG 2)
| ---- v0.07 ----
.equ SPLIT_STALE, 0xFF0BD0      | long: pending H-ints of the previous frame ignored
.equ ECH_BUF,     0xFF0540      | 16 x (a2.w, objects-1.w): sprite chains of this VBlank, for EdgePass
.equ ECH_N,       0xFF05FA      | word: bytes used in ECH_BUF
.equ ECH_SLOTS,   0xFF05FC      | word: SAT slots at the first chain
.equ FUSE_MASK,   0xFF0BD4      | word: mode 5 mix, colours (bits 1-15) taken from sprite line x, 0 = none
.equ FUSE_X,      0xFF0BD6      | word: x*2
.equ SPLIT2,      0xFF0BD8      | byte: 0x80 | v*2 = double split running (u above / v below in v's line)
.equ S2_CMD,      0xFF053C      | long: CRAM command, colour 1 of v's line
.equ S2_LOW,      0xFF0500      | 15 words: colours of v
.equ S2_UP,       0xFF051E      | 15 words: colours of u
| ---- v1.0.1 ----
.equ SAT_END,     0xFF05FE      | word: sprite list in use when the SAT filled up (0 = none), for VInt_Post
