| ============================================================================
|  SegaSonic Cosmo Fighter -> Mega Drive : compatibility layer (build v0.01)
|  GNU as (m68k-linux-gnu-as -m68000) syntax.  Linked at 0x080000, which is an
|  unused gap (MAME fill 0x00) of the original 2 MiB System C-2 program space.
|
|  Strategy (see docs/PHASE1_REPORT.md):
|   * Every System C-2 I/O register the original code touches (315-5296 I/O,
|     protection/palette-select latch, control latch, uPD7759 port) is redirected
|     by binary patch to a RAM "shadow" block with the SAME byte layout, so the
|     original instructions (including MOVEP accesses) run unchanged.
|   * External C-2 palette RAM (0x8C0000) is redirected to a RAM shadow; the
|     VBlank wrapper converts 64 entries (xBGRBBBBGGGGRRRR -> 0000BBB0GGG0RRR0)
|     into the VDP CRAM.
|   * YM3438 writes (0x840101..0x840107) are rerouted to the YM2612 at 0xA04000
|     while the Z80 bus is held by the 68000 for the whole session.
|   * IRQ6: on C-2 it comes from the VDP Z80-INT line and needs no IE0; here the
|     VDP reg #1 writes are patched to set IE0 and IRQ6 goes through MD_VInt.
| ============================================================================

        .equ    VDP_DATA,   0xC00000
        .equ    VDP_CTRL,   0xC00004
        .equ    Z80_RAM,    0xA00000
        .equ    YM_A0,      0xA04000
        .equ    YM_D0,      0xA04001
        .equ    YM_A1,      0xA04002
        .equ    YM_D1,      0xA04003
        .equ    IO_VER,     0xA10001
        .equ    IO_DATA1,   0xA10003
        .equ    IO_CTRL1,   0xA10009
        .equ    IO_CTRL2,   0xA1000B
        .equ    Z80_BUSREQ, 0xA11100
        .equ    Z80_RESET,  0xA11200
        .equ    Z80_IMAGE,  0x000A0000      | 8 KiB Z80 driver image (build/z80drv.bin)
        .equ    Z80_CMD,    0xA01F00        | mailbox, see src/z80_driver.s
        .equ    Z80_STATUS, 0xA01F01
        .equ    Z80_LATCH,  0xA01F02
        .equ    Z80_STEP,   0xA01F05
        .equ    Z80_DLY,    0xA01F0C
        .equ    Z80_FRAC,   0xA01F0D
        .equ    PSG_PORT,   0xC00011
        .equ    Z80_QW,     0xA01F0E        | v0.05 YM queue indices and buffer (z80_driver.s)
        .equ    Z80_QR,     0xA01F0F
        .equ    Z80_QBUF,   0xA01000
        .equ    TMSS_REG,   0xA14000

        .include "ram_layout.inc"
        .equ    DIST_RG, 0x1E0000           | 64 KiB tables written by tools/patch_md.py (v0.04)
        .equ    DIST_B,  0x1F0000


| one group of H-int CRAM writes: wait for the horizontal blank flag, set the
| CRAM address, write n colours (unrolled), then (not last) wait for the blank
| to end.  PROFILE builds count groups that ran past the blank (HB_OVR).
        .macro  HGRP n, last
        move.w  #400,%d2
1\@:    btst    #2,1(%a1)
        dbne    %d2,1\@b
        move.l  %d0,(%a1)
        .rept   \n
        move.w  (%a0)+,(%a2)
        .endr
        .if PROFILE
        btst    #2,1(%a1)
        bne.s   3\@f
        addq.l  #1,HB_OVR
3\@:
        .endif
        .if \last == 0
        addi.l  #(\n)<<17,%d0
        move.w  #400,%d2
2\@:    btst    #2,1(%a1)
        dbeq    %d2,2\@b
        .endif
        .endm
| profiler marks (PROFILE builds only): id*2 = start, id*2+1 = end
        .macro  PSTART id
        .if PROFILE
        move.w  #(\id)*2,PROF_MARK
        .endif
        .endm
        .macro  PEND id
        .if PROFILE
        move.w  #(\id)*2+1,PROF_MARK
        .endif
        .endm

        .equ    ORIG_RESET, 0x0000020E
        .equ    ORIG_IRQ6,  0x000093FC
        .equ    COLOR_LUT,  0x00090000      | built by tools/patch_md.py (64 KiB)
        .ifndef ALLOC_MODE
        .equ    ALLOC_MODE, 4               | 0 = v0.01 (bg only) 1 = share/free/nearest 2 = +steal 3 = cheapest merge 4 = 3 + split + priorities
        .endif
        .ifndef PALCOMP
        .equ    PALCOMP, 0                  | PAL compensation (v0.05, experimental): 0 off, 1 handler x6/5, 2 + logic frames
        .endif
        .ifndef HDIAG
        .equ    HDIAG, 0                    | v0.06 H-int investigation builds (see Makefile)
        .endif
        .ifndef OBJ_FAST
        .equ    OBJ_FAST, 1                 | v0.07 sprite piece loop (0 = v0.06)
        .endif
        .ifndef HINT_STALE
        .equ    HINT_STALE, 1               | v0.07: ignore H-ints left pending by a long VBlank (0 = v0.06)
        .endif
        .ifndef EDGE_LATE
        .equ    EDGE_LATE, 1                | v0.07: sprite edges and SepScan after the arcade VBlank work
        .endif
        .ifndef M5_SPLIT
        .equ    M5_SPLIT, 1                 | mode 5: use the H-int plan B of the table
        .endif
        .ifndef ALLOC_FLOOR
        .equ    ALLOC_FLOOR, 32             | mode 3: merge-cost weight = cells + ALLOC_FLOOR
        .endif
        .equ    ALLOC_STEAL, (ALLOC_MODE == 2)
        .equ    ALLOC_SPLIT, (ALLOC_MODE >= 4)  | 4 = 3 + vertical split of one MD line (H-int) + priorities
        .ifndef Z80DLY_NTSC
        .equ    Z80DLY_NTSC, 21
        .equ    Z80FRAC_NTSC, 73
        .equ    Z80DLY_PAL, 20
        .equ    Z80FRAC_PAL, 0
        .endif
        .ifndef Z80STEP_NTSC
        .equ    Z80STEP_NTSC, 130
        .equ    Z80STEP_PAL, 132
        .endif
        .ifndef DUCK_TL
        .equ    DUCK_TL, 0
        .endif
        .ifndef DUCK_RATE
        .equ    DUCK_RATE, 2
        .endif
        .ifndef Y_EVERY
        .equ    Y_EVERY, 1
        .endif
        .ifndef SPLIT_GAP
        .equ    SPLIT_GAP, 8
        .endif
        .ifndef TIGHT_GAP
        .equ    TIGHT_GAP, 4                | v0.06: gap of the per-key "tight" split (record byte 11)
        .endif
        .equ    TIGHT2_OVER, 4              | v0.07 double split: v may start up to 4 lines above the bottom of the upper
                                            | group (transparent rows: friends' pixels end at row 100, the ship's start at 104)
        .ifndef TIGHT_MIN
        .equ    TIGHT_MIN, -8               | v0.07: the tight split is kept while the lower group starts at most 8
        .endif                              | lines above the bottom of the upper one (those rows show the upper palette)
        .ifndef SPLIT_COOL
        .equ    SPLIT_COOL, 0
        .endif
        .ifndef SPLIT_PEN                   | 5 = 4 + split only when the best merge would show (v0.04)
        .equ    SPLIT_PEN, 0
        .endif
        .equ    VDP_HINT_OFF, 0x8004        | reg 0: H-int off, HV counter running (arcade table had 0x06)
        .equ    VDP_HINT_ON,  0x8014
        .equ    ORIG_IRQ4,  0x000005CC

| ZGRAB / ZFREE (v0.04): take / give back the Z80 bus with interrupts masked, so
| a VBlank handler that also takes and releases the bus (SoundPoll, YM writes)
| cannot hand the bus back to the Z80 in the middle of this access.
        .macro  ZGRAB
        move.w  %sr,-(%sp)
        ori.w   #0x0700,%sr
        move.w  #0x0100,Z80_BUSREQ
.Lzg\@: btst    #0,Z80_BUSREQ
        bne.s   .Lzg\@
        .endm
        .macro  ZFREE
        move.w  #0x0000,Z80_BUSREQ
        move.w  (%sp)+,%sr
        .endm

        .text
        .globl  MD_Reset
| ---------------------------------------------------------------------------
|  0x080000 : jump table (fixed addresses used by the patch script)
| ---------------------------------------------------------------------------
        bra.w   MD_Reset            | +0x00
        bra.w   MD_VInt             | +0x04
        bra.w   YM_Write0           | +0x08
        bra.w   YM_Write1           | +0x0C
        bra.w   PalBase_A0          | +0x10
        bra.w   PalBase_A1          | +0x14
        bra.w   DIP_CONST_END       | +0x18 placeholder (keeps DIP_CONST at +0x1C)
DIP_CONST:                          | +0x18 : read by "movep.w 0(a0),d0" at 0x4488
        .byte   0xFF,0xFF,0xFF,0xFF |   port F (coinage) / port G (DSW): all OFF
DIP_CONST_END:
        bra.w   ObjOut              | +0x20 : sprite piece loop (0x38E4, entered by JMP)
        bra.w   UPD_Write           | +0x24 : uPD7759 sample request (0x1273C)
        bra.w   HInt                | +0x28 : IRQ4 vector (H-int)
        bra.w   IdleProf            | +0x2C : PROFILE builds only (0x3E1C)
        bra.w   DMA_Kick            | +0x30 : 68k->VDP DMA start (0x3370, 0x3422)
        bra.w   FrameWait           | +0x34 : game frame wait (0x3E12), v0.05 pause
        .ascii  "CFMD-v1.001COMPAT"
        .even

| ---------------------------------------------------------------------------
MD_Reset:
        move.w  #0x2700,%sr
        | --- TMSS ---------------------------------------------------------
        move.b  IO_VER,%d0
        andi.b  #0x0F,%d0
        beq.s   1f
        move.l  #0x53454741,TMSS_REG        | 'SEGA'
1:
        | --- Z80: load the sample player (v0.03; v0.01/0.02 parked the Z80) --
        move.w  #0x0100,Z80_BUSREQ          | request Z80 bus
        move.w  #0x0100,Z80_RESET           | Z80 out of reset (bus grant needs it)
2:      btst    #0,Z80_BUSREQ               | 0 = bus granted
        bne.s   2b
        lea     Z80_IMAGE,%a1
        lea     Z80_RAM,%a0
        move.w  #0x2000-1,%d0
6:      move.b  (%a1)+,(%a0)+               | Z80 RAM is byte-wide
        dbf     %d0,6b
        move.b  #Z80STEP_NTSC,Z80_STEP      | NTSC 15700 lines/s x STEP/256 (0 = every line)
        move.b  #Z80DLY_NTSC,Z80_DLY        | timed player: 168+13*DLY T (+12 per FRAC carry)
        move.b  #Z80FRAC_NTSC,Z80_FRAC
        btst    #6,IO_VER
        beq.s   8f
        move.b  #Z80STEP_PAL,Z80_STEP       | PAL: 15556 lines/s
        move.b  #Z80DLY_PAL,Z80_DLY         | PAL Z80 clock 3.546895 MHz
        move.b  #Z80FRAC_PAL,Z80_FRAC
8:      move.w  #0x0000,Z80_RESET           | pulse reset: Z80 PC=0, YM2612 cleared
        moveq   #31,%d0
7:      dbf     %d0,7b
        move.w  #0x0100,Z80_RESET
        move.w  #0x0000,Z80_BUSREQ          | let the Z80 run; the 68000 takes the bus per access
        | --- controller ports -------------------------------------------
        move.b  #0x40,IO_CTRL1
        move.b  #0x40,IO_CTRL2
        move.b  #0x40,IO_DATA1
        | --- clear compat RAM ------------------------------------------
        lea     COMPAT_RAM_START,%a0
        move.w  #(COMPAT_RAM_SIZE/2)-1,%d0
3:      clr.w   (%a0)+
        dbf     %d0,3b
        .if DUCK_TL
        move.w  #0x7000,DUCK_SH+22          | algorithm 0 after reset: S4 of ch 0-2 are carriers
        move.w  #0x7000,DUCK_SH+0x20+22
        .endif
        lea     DCACHE,%a0                  | no cached palette distances yet
        moveq   #31,%d0
5:      move.l  #-1,(%a0)+
        dbf     %d0,5b
        | --- 315-5296 shadow defaults (all inputs inactive = 1) ----------
        lea     SH_IO,%a0
        moveq   #0x1F,%d0
4:      move.b  #0xFF,(%a0)+
        dbf     %d0,4b
        move.b  #0xFF,SH_IO+0x05            | port C: b7 /RESET ok, b6 uPD /BUSY=1 (idle)
        moveq   #-1,%d0
        move.w  %d0,SPLIT_S
        move.w  %d0,SPLIT_T
        move.w  %d0,SPLIT_M
        move.l  %d0,SPR_YACC                | top edges = 0xFFFF, bottom edges = 0
        move.l  %d0,SPR_YACC+4
        | --- blank CRAM ------------------------------------------------
        move.l  #0xC0000000,VDP_CTRL
        moveq   #63,%d0
5:      move.w  #0,VDP_DATA
        dbf     %d0,5b
        | --- hand over to the untouched arcade reset code ----------------
        jmp     ORIG_RESET

| ---------------------------------------------------------------------------
|  MD_Vint : IRQ6.  Feeds the input shadows, pushes the palette and chains to
|  the original System C-2 VBlank handler (0x93FC) which ends with RTE.
| ---------------------------------------------------------------------------
MD_VInt:
        PSTART 1
        movem.l %d0-%d7/%a0-%a6,-(%sp)
        move.b  0xC00008,PROF_V0            | profiling: V counter at entry
        cmpi.b  #0xE0,PROF_V0               | entered in the visible area (IRQ6 held back)?
        bcc.s   0f
        addq.l  #1,PROF_LATE
0:
        .if ALLOC_SPLIT
        cmpi.w  #2,HINT_ARM                 | armed last VBlank but the H-int never came
        bne.s   0f
        addq.l  #1,SPLIT_LOST
0:
        .endif
        bsr.w   ReadInputs
        tst.b   PAUSED                      | v0.05 pause: Z80 bus held, no sound work
        bne.s   0f
        bsr.w   SoundPoll
        .if DUCK_TL
        bsr.w   DuckStep
        .endif
        .if YMQ
        bsr.w   YMFlush                     | last frame's music writes (+ ducking) to the Z80
        .endif
0:
        addq.l  #1,MD_FRAMES
        | Touch the VDP address/code registers only when the arcade main loop has
        | finished its frame (0xFF8001 != 0: VBlank work queued, main loop idle in
        | its wait loop) and is not inside a VDP sequence (0xFFE082 = 0).  The
        | arcade VBlank code obeys the same rule; v0.01 did not, which corrupted
        | VRAM transfers that were in progress (transition garbage).
        clr.w   VDP_OK
        tst.b   0xFFFFE082
        .if ALLOC_SPLIT
        beq.s   2f
        tst.w   SPLIT_M
        bmi.w   1f
        addq.l  #1,SPLIT_SKIP
        bra.w   1f
2:
        .else
        bne.w   1f
        .endif
        .if ALLOC_SPLIT
        | Palette split first, so the H-int counter is loaded inside the VBlank
        | even on frames where the main loop is still busy (lag frames) or the
        | re-allocation below runs long.  Needs only free VDP address registers:
        | E082 = 0 and the interrupted PC outside the game's VDP helpers.
        tst.w   SPLIT_M
        bmi.s   8f
        move.l  62(%sp),%d0                 | interrupted PC (15 regs saved + SR)
        bsr.w   PcFree
        beq.s   9f
        PSTART 5
        bsr.w   SplitFrame
        PEND 5
        bra.s   8f
9:      addq.l  #1,SPLIT_SKIP               | VDP busy: this frame keeps the last colours
8:
        .endif
        move.b  0xFFFF8001,%d0
        andi.b  #0x1C,%d0
        beq.w   1f
        st      VDP_OK
        .if ALLOC_SPLIT
        tst.b   PRESSURE                    | v0.04: all palettes fit: no split needed,
        beq.w   5f                          | no separation scan
        tst.b   SEP_FORCE
        sf      SEP_FORCE
        bne.s   7f
        move.b  MD_FRAMES+3,%d0             | SepScan every 4th VBlank (it costs ~1-2 lines)
        andi.b  #3,%d0
        bne.w   5f
7:
        .if (EDGE_LATE && OBJ_FAST) == 0
        bsr.w   SepScan                     | which sprite lines are vertically apart (H-int split)
        .endif
        move.w  SEP_MASK,%d0
        cmp.w   SEP_KEY,%d0
        beq.w   53f
        .if SEP_FILTER
        | v0.04 hysteresis: a new separation pattern must be seen on SEP_HOLD
        | consecutive scans, unless the split pair itself lost its gap
        move.w  SPLIT_M,%d1
        bmi.s   55f
        move.w  SPLIT_S,%d1
        move.w  SPLIT_T,%d2
        cmp.w   %d1,%d2
        bcc.s   56f
        exg     %d1,%d2
56:     add.w   %d1,%d1
        lsr.w   #1,%d2
        add.w   %d2,%d1
        btst    %d1,%d0
        beq.s   54f                         | split pair no longer apart: now
55:     cmp.w   SEP_CAND,%d0
        beq.s   57f
        move.w  %d0,SEP_CAND
        move.b  #1,SEP_CNT
        st      SEP_FORCE                   | confirm on the next VBlank
        bra.s   5f
57:     addq.b  #1,SEP_CNT
        cmpi.b  #SEP_HOLD,SEP_CNT
        bcc.s   54f
        st      SEP_FORCE
        bra.s   5f
54:     sf      SEP_CNT
        .endif
        move.w  %d0,SEP_KEY
        .if SEP_FILTER
        | v0.04: re-allocate only if it can matter: a lossy merge is in effect
        | (a newly separated pair could replace it) or the split pair lost its gap
        tst.b   ALLOC_MERGED
        bne.s   51f
        move.w  SPLIT_M,%d1
        bmi.s   5f
        move.w  SPLIT_S,%d1
        move.w  SPLIT_T,%d2
        cmp.w   %d1,%d2
        bcc.s   52f
        exg     %d1,%d2
52:     add.w   %d1,%d1                     | bit = 4*s + t  (s < t, both *2 here)
        lsr.w   #1,%d2
        add.w   %d2,%d1
        btst    %d1,%d0
        bne.s   5f
51:
        .endif
        st      PAL_DIRTY
        .if PROFILE
        st      DIRTY_SEP
        .endif
        bra.s   5f
53:     sf      SEP_CNT                     | back to the accepted pattern
5:
        .endif
        .if ALLOC_MODE >= 5
        | v0.05.1: BG_AGE counts game frames (0xFF8004 advanced) of the current bg state; when it
        | reaches the plan C threshold of the cached record, re-run the allocation once.
        move.w  0xFFFF8004,%d0
        cmp.w   LAST_GF,%d0
        beq.s   55f
        move.w  %d0,LAST_GF
        move.w  BG_AGE,%d0
        cmpi.w  #0xFFFE,%d0
        bcc.s   55f
        addq.w  #1,%d0
        move.w  %d0,BG_AGE
        cmp.w   M5_TWAIT,%d0
        bne.s   55f
        st      PAL_DIRTY
55:
        .endif
        bsr.w   AllocKey                    | d0 = summary of everything the allocation depends on
        .if KEY_FILTER
        bsr.w   KeyFilter
        .endif
        cmp.w   ALLOC_KEY,%d0
        .if PROFILE
        beq.s   41f
        addq.l  #1,R_KEY
        bra.s   4f
41:     tst.w   PAL_DIRTY
        beq.s   6f
        tst.b   DIRTY_SEP
        beq.s   42f
        addq.l  #1,R_SEP
        bra.s   4f
42:     addq.l  #1,R_PAL
        bra.s   4f
        .endif
        bne.s   4f
        tst.w   PAL_DIRTY
        beq.s   6f                          | nothing changed: CRAM already right
4:
        .if PROFILE
        sf      DIRTY_SEP
        .endif
        move.w  %d0,ALLOC_KEY
        clr.w   PAL_DIRTY
        addq.l  #1,PROF_ALLOC
        .if ALLOC_SPLIT
        bsr.w   SepScan                     | fresh separation data for the allocator
        move.w  SEP_MASK,SEP_KEY
        .endif
        PSTART 2
        bsr.w   AllocPalettes
        .if EXPERIMENT == 9                 | test only (tracing): sprites keep their C-2 palette number in the
        move.l  #0x00002000,SPR_MAP         | SAT, so tools/mame/paltrace.lua HIST=1 can tell them apart
        move.l  #0x40006000,SPR_MAP+4
        .endif
        PEND 2
        .if ALLOC_SPLIT
        bsr.w   SplitFrame                  | arm the H-int while still in the VBlank
        .endif
        PSTART 3
        bsr.w   UploadPalette
        PEND 3
        .if ALLOC_SPLIT
        bsr.w   SplitFrame                  | top palette over the uploaded owner colours
        .endif
6:
1:      moveq   #0,%d0                      | profiling: lines spent here
        move.b  0xC00008,%d0
        sub.b   PROF_V0,%d0
        add.l   %d0,PROF_VLINES
        .if ALLOC_SPLIT
        sf      Y_ON                        | v0.04: sprite Y edges this frame?
        .if EDGE_LATE
        clr.w   ECH_N
        .endif
        tst.b   PRESSURE
        beq.s   2f
        move.b  MD_FRAMES+3,%d0
        andi.b  #(Y_EVERY-1),%d0
        bne.s   2f
        st      Y_ON
2:
        .endif
        movem.l (%sp)+,%d0-%d7/%a0-%a6
        PEND 1
        tst.b   PAUSED                      | v0.05 pause: the arcade VBlank handler does not
        beq.s   0f                          | run, so its main loop keeps waiting (game frozen)
        rte
0:
        .if PALCOMP
        | v0.05 PAL compensation (experimental): on a 50 Hz console every 5th
        | VBlank runs the arcade VBlank handler twice (6 per 5: game timers, scene
        | scripts and the sound driver at the 60 Hz rate); PALCOMP 2 also gives the
        | main loop one extra logic frame (FrameWait returns at once).
        btst    #6,IO_VER
        beq.s   0f
        addq.b  #1,PAL_ACC
        cmpi.b  #5,PAL_ACC
        bcs.s   0f
        clr.b   PAL_ACC
        st      PAL_TWICE
0:
        .endif
        PSTART 10
        | call the arcade handler as a subroutine: fake exception frame -> VInt_Post
        pea     VInt_Post(%pc)
        move.w  %sr,-(%sp)
        jmp     ORIG_IRQ6

VInt_Post:
        PEND 10
        PSTART 11
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        | v1.0.1: SAT full: empty the sprite lists after the one in use (see ObjSatFull)
        move.w  SAT_END,%d0
        beq.s   1f
        clr.w   SAT_END
        movea.w %d0,%a0
        bra.s   2f
3:      clr.w   (%a0)
2:      lea     32(%a0),%a0
        cmpa.w  #0xD5E0,%a0                 | last list
        bls.s   3b
1:
        | sprite line usage seen by SprOut during this frame -> SPR_USE
        tst.w   SPR_CNT+0
        bne.s   5f
        tst.l   SPR_CNT+2
        bne.s   5f
        tst.w   SPR_CNT+6
        beq.s   2f                          | writer did not run this frame
5:      move.l  SPR_CNT,SPR_USE
        move.l  SPR_CNT+4,SPR_USE+4
        clr.l   SPR_CNT
        clr.l   SPR_CNT+4
        .if ALLOC_SPLIT
        tst.b   Y_ON
        beq.s   2f                          | edges not measured: keep the last ones
        .endif
        .if ALLOC_SPLIT && EDGE_LATE && OBJ_FAST
        bsr.w   EdgePass                    | v0.07: edges and pair separation here, after the DMA
        bsr.w   SepScan                     | (the next VBlank only reads SEP_MASK)
        .if (ALLOC_MODE >= 5) && M5_SPLIT
        bsr.w   TightCheck
        .endif
        bra.s   2f
        .endif
        lea     SPR_YACC,%a0
        lea     SPR_YLO,%a1
        move.l  (%a0),(%a1)+                | YLO
        move.l  4(%a0),(%a1)+
        move.l  8(%a0),(%a1)+               | YHI
        move.l  12(%a0),(%a1)+
        moveq   #-1,%d0
        move.l  %d0,(%a0)+
        move.l  %d0,(%a0)+
        clr.l   (%a0)+
        clr.l   (%a0)+
2:
        .if EXPERIMENT == 8                 | test only: real edges of this frame + split line -> 0xFF04C0
        tst.w   ECH_N
        beq.s   21f                         | (measured above, or no sprites)
        movem.l SPR_YLO,%d4-%d7
        movem.l %d4-%d7,-(%sp)
        bsr.w   EdgePass
        movem.l SPR_YLO,%d4-%d7
        movem.l %d4-%d7,0xFF04C0
        movem.l (%sp)+,%d4-%d7
        movem.l %d4-%d7,SPR_YLO
        bra.s   22f
21:     movem.l SPR_YLO,%d4-%d7
        movem.l %d4-%d7,0xFF04C0
22:     move.w  SPLIT_LINE,0xFF04D0
        move.w  SPLIT_S,0xFF04D2
        move.w  SPLIT_T,0xFF04D4
        move.w  HINT_ARM,0xFF04D6
        addq.w  #1,0xFF04D8
        .endif
        tst.w   VDP_OK
        beq.s   3f
        PSTART 12
        bsr.w   ScanBG
        PEND 12
        bsr.w   TitleText
3:      movem.l (%sp)+,%d0-%d7/%a0-%a4
        PEND 11
        .if PALCOMP
        tst.b   PAL_TWICE
        beq.s   9f
        sf      PAL_TWICE
        addq.l  #1,PAL_EXTRA
        .if PALCOMP >= 2
        addq.b  #1,PAL_BONUS                | the main loop runs one more frame at once
        .endif
        pea     VInt_Post(%pc)              | the arcade handler once more
        move.w  %sr,-(%sp)
        jmp     ORIG_IRQ6
9:
        .endif
        rte

| Read 3-button pad 1 and build the active-low C-2 ports.
|  Port A (0x840001): b0 shot=A  b1 transform=B  b5 lever=C  b6 right  b7 left
|  Port E (0x840009): b0 COIN1 = START   (b2 test / b3 service kept inactive)
ReadInputs:
        move.b  #0x40,IO_DATA1              | TH=1 : ? 1 C B R L D U
        nop
        nop
        move.b  IO_DATA1,%d0
        move.b  #0x00,IO_DATA1              | TH=0 : ? 0 S A 0 0 D U
        nop
        nop
        move.b  IO_DATA1,%d1
        move.b  #0x40,IO_DATA1
        moveq   #-1,%d2                     | port A image (active low)
        btst    #4,%d1                      | A
        bne.s   1f
        bclr    #0,%d2
1:      btst    #4,%d0                      | B
        bne.s   2f
        bclr    #1,%d2
2:      btst    #5,%d0                      | C
        bne.s   3f
        bclr    #5,%d2
3:      btst    #3,%d0                      | Right
        bne.s   4f
        bclr    #6,%d2
4:      btst    #2,%d0                      | Left
        bne.s   5f
        bclr    #7,%d2
5:      move.b  %d2,SH_IO+0x01
        move.b  #0xFF,SH_IO+0x03            | port B: P2 unused, limit sw inactive
        move.b  #0xFF,SH_IO+0x05            | port C: /RESET ok, uPD idle
        move.b  #0xFF,SH_IO+0x0B            | port F: coinage DIP (all OFF)
        move.b  #0xFF,SH_IO+0x0D            | port G: DSW (all OFF, Credit Mode off)
        moveq   #-1,%d2                     | port E image
        | v0.05: Start = coin 1 outside a game (0xFFE090 = 0x20 in the attract
        | sequence, 0 from the coin to the end of the game: MAME trace of the
        | arcade, tools/re); during a game Start pauses (press = toggle).
        move.b  PAD_PREV,%d3
        move.b  %d1,PAD_PREV
        tst.b   0xFFFFE090
        bne.s   5f
        btst    #5,%d1
        bne.s   6f                          | Start up
        btst    #5,%d3
        beq.s   6f                          | still held
        tst.b   PAUSED
        bne.s   4f
        bsr.w   PauseOn
        bra.s   6f
4:      bsr.w   PauseOff
        bra.s   6f
5:      tst.b   PAUSED                      | (left the game while paused: cannot happen,
        beq.s   7f                          | the game is frozen; kept for safety)
        bsr.w   PauseOff
7:      btst    #5,%d1                      | Start -> coin 1
        bne.s   6f
        bclr    #0,%d2
6:      move.b  %d2,SH_IO+0x09
        rts

| Pause: hold the Z80 (voice and queued YM writes stop where they are), key
| off the six FM channels and silence the four PSG channels.  On resume the
| music continues with its next notes (held notes are not restored).
| FrameWait replaces "lea 0xFFFF8008,a0 / tst.w (a0) / dblt d1,*" at 0x3E12
| (d1 = -1 on entry, same loop and cycle count).  The original gives up after
| 65536 polls (~10 frames); while paused it keeps waiting, so the game cannot
| advance one frame in ten during a pause.
FrameWait:
        .if PALCOMP >= 2
        tst.b   PAL_BONUS                   | PAL: extra logic frame owed by the
        beq.s   0f                          | doubled VBlank handler
        subq.b  #1,PAL_BONUS
        rts
0:
        .endif
        lea     0xFFFF8008,%a0
1:      tst.w   (%a0)
        dblt    %d1,1b
        tst.w   (%a0)
        blt.s   9f                          | VBlank work posted: as the original
        tst.b   PAUSED
        bne.s   1b                          | paused: no timeout (d1 is -1 again)
9:      rts

| ---------------------------------------------------------------------------
|  v0.05 title credit "Port by Retroplayingbcn" (requested by the porter).
|  The arcade title screen is recognised by game state 0xFFE090 = 0x20
|  (attract) plus two cells of the logo frame in plane A (0xC40A = 0xA500,
|  0xC420 = 0xA505), found only on the title in MAME VRAM traces of the
|  arcade (attract and a full game) and present on the MD title.
|  The 28 cells go to VRAM tiles 1024-1051 (0x8000), zero and unreferenced
|  during the whole title in those traces (free run 501-1279), and are shown
|  in plane A row 23, columns 6-33 (empty on the title; the old entries are
|  saved and put back).  Sprites were tried first: the title's star sprites
|  hit the 20-sprites-per-line limit and parts of the text dropped out.  Colours: the brightest and the darkest
|  colour of one MD palette line (chosen every frame, tiles rewritten only
|  when the choice changes).  When the title ends, every tile that still
|  holds the credit is cleared again.  Runs only when VDP_OK (VDP free).
| ---------------------------------------------------------------------------
        .equ    TXT_TILE, 1024
        .equ    TXT_VRAM, TXT_TILE*32
TitleText:
        moveq   #0,%d7
        cmpi.b  #0x20,0xFFFFE090
        bne.s   1f
        move.l  #((0xC40A & 0x3FFF) << 16) + (0xC40A >> 14),VDP_CTRL
        cmpi.w  #0xA500,VDP_DATA
        bne.s   1f
        move.l  #((0xC420 & 0x3FFF) << 16) + (0xC420 >> 14),VDP_CTRL
        cmpi.w  #0xA505,VDP_DATA
        bne.s   1f
        moveq   #1,%d7
1:      tst.w   %d7
        beq.w   TxtOff
        | brightest colour (and darkest non-black of the same line) over the 4 MD lines
        lea     COLOR_LUT,%a3
        lea     MD_SRC,%a2
        moveq   #-1,%d6                     | best brightness
        moveq   #0,%d4                      | line
2:      lea     PAL_SHADOW,%a0
        adda.w  (%a2)+,%a0
        moveq   #1,%d3                      | index
3:      move.w  %d3,%d0
        add.w   %d0,%d0
        move.w  (%a0,%d0.w),%d0
        bsr.w   TxtScore                    | v0.06: grey one step below white first
        cmp.w   %d6,%d1
        ble.s   4f
        move.w  %d1,%d6
        move.b  %d4,%d5                     | d5 = line, d2 = index
        move.w  %d3,%d2
4:      addq.w  #1,%d3
        cmpi.w  #16,%d3
        blt.s   3b
        addq.w  #1,%d4
        cmpi.w  #4,%d4
        blt.s   2b
        | darkest colour (> 0 brightness allowed 0) in line d5
        lea     MD_SRC,%a2
        moveq   #0,%d0
        move.b  %d5,%d0
        add.w   %d0,%d0
        lea     PAL_SHADOW,%a0
        adda.w  (%a2,%d0.w),%a0
        moveq   #99,%d6
        moveq   #1,%d3
5:      move.w  %d3,%d0
        add.w   %d0,%d0
        move.w  (%a0,%d0.w),%d0
        bsr.w   TxtBright
        cmp.w   %d6,%d1
        bge.s   6f
        move.w  %d1,%d6
        move.w  %d3,%d4                     | d4 = shadow index
6:      addq.w  #1,%d3
        cmpi.w  #16,%d3
        blt.s   5b
        tst.b   TITLE_ON
        beq.s   7f
        cmp.b   TXT_LINE,%d5
        bne.s   7f
        cmp.b   TXT_IDX,%d2
        bne.s   7f
        cmp.b   TXT_SH,%d4
        beq.s   9f
7:      move.b  %d5,TXT_LINE
        move.b  %d2,TXT_IDX
        move.b  %d4,TXT_SH
        move.l  #0x40000000 + ((TXT_VRAM & 0x3FFF) << 16) + (TXT_VRAM >> 14),VDP_CTRL
        lea     TITLE_TXT+2(%pc),%a0
        moveq   #0,%d6
        move.b  TITLE_TXT(%pc),%d6
        subq.w  #1,%d6                      | cells - 1
8:      moveq   #7,%d5
10:     bsr.w   TxtRow                      | d0 = 4bpp row
        move.l  %d0,VDP_DATA
        addq.l  #1,%a0
        dbf     %d5,10b
        addq.l  #8,%a0
        dbf     %d6,8b
        bsr.w   TxtCells
        st      TITLE_ON
9:      rts
| plane A row 23 columns 6-33 -> the credit tiles (line TXT_LINE, high
| priority); the first time (TITLE_ON clear) the old entries go to TXT_SAVE.
TxtCells:
        bsr.w   TxtRowAddr                  | d1 = VRAM address of the first cell
        lea     TXT_SAVE,%a0
        tst.b   TITLE_ON
        bne.s   2f
        bsr.w   TxtCmdRead
        moveq   #27,%d6
1:      move.w  VDP_DATA,(%a0)+
        dbf     %d6,1b
2:      bsr.w   TxtCmdWrite
        moveq   #0,%d0
        move.b  TXT_LINE,%d0
        ror.w   #3,%d0
        ori.w   #0x8000+TXT_TILE,%d0
        moveq   #27,%d6
3:      move.w  %d0,VDP_DATA
        addq.w  #1,%d0
        dbf     %d6,3b
        rts
TxtRowAddr:
        move.w  0xFFFFE086,%d1              | plane A base (game variable, 64-cell rows)
        addi.w  #(23*64+6)*2,%d1
        rts
TxtCmdRead:                                 | VRAM read at d1.w
        move.l  %d0,-(%sp)
        moveq   #0,%d0
        move.w  %d1,%d0
        andi.w  #0x3FFF,%d0
        swap    %d0
        move.w  %d1,%d0
        rol.w   #2,%d0
        andi.w  #3,%d0
        move.l  %d0,VDP_CTRL
        move.l  (%sp)+,%d0
        rts
TxtCmdWrite:                                | VRAM write at d1.w
        move.l  %d0,-(%sp)
        moveq   #0,%d0
        move.w  %d1,%d0
        andi.w  #0x3FFF,%d0
        swap    %d0
        move.w  %d1,%d0
        rol.w   #2,%d0
        andi.w  #3,%d0
        ori.l   #0x40000000,%d0
        move.l  %d0,VDP_CTRL
        move.l  (%sp)+,%d0
        rts
TxtOff: tst.b   TITLE_ON
        beq.w   9b
        sf      TITLE_ON
        bsr.w   TxtRowAddr
        bsr.w   TxtCmdRead
        moveq   #0,%d0
        move.b  TXT_LINE,%d0
        ror.w   #3,%d0
        ori.w   #0x8000+TXT_TILE,%d0
        moveq   #27,%d6
1:      cmp.w   VDP_DATA,%d0
        bne.s   2f                          | the game has redrawn the row: leave it
        addq.w  #1,%d0
        dbf     %d6,1b
        bsr.w   TxtCmdWrite
        lea     TXT_SAVE,%a0
        moveq   #27,%d6
3:      move.w  (%a0)+,VDP_DATA
        dbf     %d6,3b
2:
        moveq   #0,%d6
        move.b  TITLE_TXT(%pc),%d6
        subq.w  #1,%d6
        lea     TITLE_TXT+2(%pc),%a0
        move.w  #TXT_VRAM,%d3
        move.b  TXT_IDX,%d2
        move.b  TXT_SH,%d4
1:      bra.s   TxtChk
TxtChkRet:
        addi.w  #32,%d3
        lea     16(%a0),%a0
        dbf     %d6,1b
        rts
| tile at VRAM d3 (32 bytes): clear it if it still holds cell a0
TxtChk: moveq   #0,%d1
        move.w  %d3,%d1
        andi.w  #0x3FFF,%d1
        swap    %d1
        move.w  %d3,%d1
        rol.w   #2,%d1
        andi.w  #3,%d1
        move.l  %d1,VDP_CTRL                | VRAM read
        moveq   #7,%d5
        movea.l %a0,%a1
2:      exg     %a0,%a1
        bsr.s   TxtRow
        exg     %a0,%a1
        addq.l  #1,%a1
        cmp.l   VDP_DATA,%d0
        bne.s   TxtChkRet                   | changed by the game: leave it
        dbf     %d5,2b
        ori.l   #0x40000000,%d1             | still ours: clear
        move.l  %d1,VDP_CTRL
        moveq   #7,%d5
        moveq   #0,%d0
3:      move.l  %d0,VDP_DATA
        dbf     %d5,3b
        bra.s   TxtChkRet
| d0 = 4bpp row of cell row (a0): text bits (a0), shadow bits 8(a0); d2 = text
| colour index, d4 = shadow index.  Keeps everything else.
TxtRow: movem.l %d1/%d3/%d7,-(%sp)
        moveq   #0,%d0
        move.b  (%a0),%d1
        move.b  8(%a0),%d7
        moveq   #7,%d3
1:      lsl.l   #4,%d0
        add.b   %d1,%d1
        bcc.s   2f
        or.b    %d2,%d0
        add.b   %d7,%d7
        bra.s   3f
2:      add.b   %d7,%d7
        bcc.s   3f
        or.b    %d4,%d0
3:      dbf     %d3,1b
        movem.l (%sp)+,%d1/%d3/%d7
        rts
| d0 = C-2 colour -> d1 = brightness (sum of the MD 3-bit components)
| v0.06 (Retroplayingbcn, CRT: white credit too bright): score = brightness (sum of the 3 MD levels, 0-21),
| +32 for a neutral grey (channels within 1 level) of brightness 12-18 (e.g. 0xCCC, 0xAAA), so the
| credit takes the brightest such grey when the title palettes have one, else the brightest colour.
TxtScore:
        movem.l %d0/%d2-%d3,-(%sp)
        andi.w  #0x7FFF,%d0
        add.w   %d0,%d0
        move.w  (%a3,%d0.w),%d0             | MD colour 0000BBB0GGG0RRR0
        move.w  %d0,%d1
        lsr.w   #1,%d1
        andi.w  #7,%d1                      | R
        move.w  %d0,%d2
        lsr.w   #5,%d2
        andi.w  #7,%d2                      | G
        lsr.w   #8,%d0
        lsr.w   #1,%d0
        andi.w  #7,%d0                      | B
        move.w  %d1,%d3                     | max - min
        cmp.w   %d2,%d3
        bcc.s   1f
        move.w  %d2,%d3
1:      cmp.w   %d0,%d3
        bcc.s   2f
        move.w  %d0,%d3
2:      move.w  %d1,-(%sp)                  | min
        cmp.w   (%sp),%d2
        bcc.s   3f
        move.w  %d2,(%sp)
3:      cmp.w   (%sp),%d0
        bcc.s   4f
        move.w  %d0,(%sp)
4:      sub.w   (%sp)+,%d3
        add.w   %d2,%d1
        add.w   %d0,%d1                     | brightness
        cmpi.w  #1,%d3
        bhi.s   5f
        cmpi.w  #12,%d1
        bcs.s   5f
        cmpi.w  #18,%d1
        bhi.s   5f
        addi.w  #32,%d1
5:      movem.l (%sp)+,%d0/%d2-%d3
        rts
TxtBright:
        andi.w  #0x7FFF,%d0
        add.w   %d0,%d0
        move.w  (%a3,%d0.w),%d0
        moveq   #0,%d1
        move.w  %d0,%d1
        lsr.w   #1,%d1
        andi.w  #7,%d1
        lsr.w   #5,%d0
        move.w  %d0,-(%sp)
        andi.w  #7,%d0
        add.w   %d0,%d1
        move.w  (%sp)+,%d0
        lsr.w   #4,%d0
        andi.w  #7,%d0
        add.w   %d0,%d1
        rts

TITLE_TXT:
        .incbin "title_text.bin"
        .even

PauseOn:
        st      PAUSED
        move.w  #0x0100,Z80_BUSREQ
1:      btst    #0,Z80_BUSREQ
        bne.s   1b
        lea     KOFF(%pc),%a0
        moveq   #5,%d4
2:      btst    #7,YM_A0
        bne.s   2b
        move.b  #0x28,YM_A0
3:      btst    #7,YM_A0
        bne.s   3b
        move.b  (%a0)+,YM_D0
        dbf     %d4,2b
4:      btst    #7,YM_A0
        bne.s   4b
        move.b  #0x2A,YM_A0                 | DAC address back for the Z80
        move.b  #0x9F,PSG_PORT
        move.b  #0xBF,PSG_PORT
        move.b  #0xDF,PSG_PORT
        move.b  #0xFF,PSG_PORT
        rts
PauseOff:
        sf      PAUSED
        move.w  #0x0000,Z80_BUSREQ
        rts
KOFF:   .byte   0x00,0x01,0x02,0x04,0x05,0x06

| Upload the 4 MD palette lines chosen by AllocPalettes.
|  MD_SRC[m] (word) = byte offset in PAL_SHADOW of the C-2 line shown in MD line m.
|  CRAM 0 (backdrop, VDP reg 7 = 0) always gets C-2 bg line 0 colour 0.
UploadPalette:
        lea     VDP_DATA,%a1
        lea     COLOR_LUT,%a3               | 32768-word table C-2 15-bit colour -> nearest MD CRAM word
        move.l  #0xC0000000,%d3             | CRAM write, address 0
        move.w  #0x7FFF,%d2
        btst    #0,SH_CTRL                  | C-2 control latch b0=1: display disabled
        beq.s   8f
        moveq   #0,%d2                      | -> index 0 = black: emulate the blanking
8:      lea     MD_SRC,%a2
        move.w  #0x8F02,4(%a1)              | auto-increment 2: the game's resting value
        move.l  %d3,4(%a1)                  | (it sets 8F01 only inside E082 sequences)
        | v1.0: CRAM 0 gets the backdrop at once.  Before, it held colour 0 of the palette in MD line 0 until
        | the end of the loop (~6 lines): a coloured band in the border / backdrop when a long VBlank ran late.
        moveq   #0,%d0
        move.w  PAL_SHADOW,%d0              | backdrop = C-2 bg line 0 colour 0
        and.w   %d2,%d0
        add.l   %d0,%d0
        move.w  (%a3,%d0.l),(%a1)
        moveq   #3,%d4
        lea     PAL_SHADOW+2,%a0
        adda.w  (%a2)+,%a0
        moveq   #14,%d1
        bra.s   1f
7:      lea     PAL_SHADOW,%a0
        adda.w  (%a2)+,%a0
        moveq   #15,%d1
1:      moveq   #0,%d0
        move.w  (%a0)+,%d0
        and.w   %d2,%d0
        add.l   %d0,%d0
        move.w  (%a3,%d0.l),(%a1)
        dbf     %d1,1b
        dbf     %d4,7b
        .if ALLOC_MODE >= 5
        | v0.07 mixed line: overwrite the colours of FUSE_MASK in the MD line of sprite line x with x's
        move.w  FUSE_MASK,%d4
        beq.s   9f
        move.w  FUSE_X,%d0                  | x*2
        lea     ASG,%a0
        move.w  (%a0,%d0.w),%d3             | MD line*2
        lsl.w   #4,%d3                      | CRAM address of its colour 0
        swap    %d3
        clr.w   %d3
        ori.l   #0xC0000000,%d3
        lsl.w   #4,%d0
        lea     PAL_SHADOW+0x200,%a0
        adda.w  %d0,%a0
        lsr.w   #1,%d4                      | bit 0 (transparent) unused
2:      addq.l  #2,%a0
        addi.l  #2<<16,%d3
        lsr.w   #1,%d4
        bcc.s   3f
        move.l  %d3,4(%a1)
        moveq   #0,%d0
        move.w  (%a0),%d0
        and.w   %d2,%d0
        add.l   %d0,%d0
        move.w  (%a3,%d0.l),(%a1)
3:      tst.w   %d4
        bne.s   2b
9:
        .endif
        rts

| ---------------------------------------------------------------------------
|  Dynamic palette allocation (v0.02)
|  C-2 has 4 bg lines (colour RAM 0x000-0x03F) and 4 sprite lines (0x100-0x13F);
|  the MD has 4 lines shared by both.  Background nametables are NOT touched:
|  bg line n stays in MD line n.  Sprite lines are moved at the moment SprOut
|  writes each sprite attribute, using SPR_MAP.
|   1. MD line m is "owned" by bg line m if BG_USE[m] != 0 (VRAM scan).
|   2. Sprite lines, by decreasing SPR_USE (cells on screen last frame):
|      a) same 15 colours as an owned line  -> share it (exact)
|      b) free MD line (prefer m = s)       -> load the sprite palette there (exact)
|      c) otherwise nearest owned line      (sum |dR|+|dG|+|dB| over colours 1-15)
|   3. Unowned lines keep bg line m.
| ---------------------------------------------------------------------------
| d0.w = bg-line mask (4) | sprite-line usage order (8) | blank bit | used-sprite mask
AllocKey:
        moveq   #0,%d0
        lea     BG_USE,%a0
        lea     BG_ACC,%a1
        moveq   #3,%d1
1:      move.w  (%a0)+,%d2
        or.w    (%a1)+,%d2                  | partial pass counts too (fast scene changes)
        sne     %d2
        add.b   %d2,%d2                     | C = line used
        addx.w  %d0,%d0
        dbf     %d1,1b
        | order of sprite lines by usage, 2 bits each (recomputed cheaply: rank)
        lea     SPR_USE,%a0
        moveq   #3,%d1
2:      move.w  (%a0)+,%d2
        sne     %d3
        add.b   %d3,%d3
        addx.w  %d0,%d0
        dbf     %d1,2b
        btst    #0,SH_CTRL
        sne     %d3
        add.b   %d3,%d3
        addx.w  %d0,%d0
        | coarse usage ranking: top sprite line index (2 bits)
        lea     SPR_USE,%a0
        moveq   #0,%d2
        moveq   #0,%d3
        moveq   #3,%d1
3:      move.w  (%a0)+,%d4
        cmp.w   %d3,%d4
        bls.s   6f
        move.w  %d4,%d3
        moveq   #3,%d2
        sub.w   %d1,%d2
6:      dbf     %d1,3b
        lsl.w   #2,%d0
        or.w    %d2,%d0
        rts

| KeyFilter (v0.04): d0 = new AllocKey.  A line that starts being used, or a
| display blank change, re-allocates at once.  Lines that stop being used or a
| new usage ranking only matter when the current allocation merged different
| palettes: then the change must hold for KEY_HOLD VBlanks; otherwise the key is
| taken without re-allocating.  Returns d0 = key to compare with ALLOC_KEY.
KeyFilter:
        move.w  ALLOC_KEY,%d1
        cmp.w   %d1,%d0
        beq.s   8f
        move.w  %d1,%d2
        not.w   %d2
        and.w   %d0,%d2                     | bits newly set
        andi.w  #0x7F8,%d2                  | a bg or sprite line starts being used
        bne.s   8f
        move.w  %d1,%d2
        eor.w   %d0,%d2
        andi.w  #4,%d2                      | display blank toggled
        bne.s   8f
        tst.b   ALLOC_MERGED
        bne.s   2f
        move.w  %d0,ALLOC_KEY               | nothing merged: no visible effect
        bra.s   8f
2:      cmp.w   KEY_CAND,%d0
        beq.s   3f
        move.w  %d0,KEY_CAND
        move.b  #1,KEY_CNT
        move.w  %d1,%d0                     | not yet
        rts
3:      addq.b  #1,KEY_CNT
        cmpi.b  #KEY_HOLD,KEY_CNT
        bcc.s   8f
        move.w  %d1,%d0
        rts
8:      sf      KEY_CNT
        clr.w   KEY_CAND
        rts

AllocPalettes:
        .if ALLOC_MODE == 0
        lea     MD_SRC,%a2
        move.l  #0x00000020,(%a2)+
        move.l  #0x00400060,(%a2)
        lea     SPR_MAP,%a2
        move.l  #0x00002000,(%a2)+
        move.l  #0x40006000,(%a2)
        rts
        .endif
        | owner[m]: byte offset of source line, or -1
        lea     MD_SRC,%a2
        lea     BG_USE,%a0
        lea     BG_ACC,%a1
        moveq   #0,%d0
1:      move.w  (%a0)+,%d1
        or.w    (%a1)+,%d1
        bne.w   2f
        move.w  #-1,(%a2,%d0.w)
        bra.w   3f
2:      move.w  %d0,%d1
        lsl.w   #4,%d1                      | bg line m at PAL_SHADOW + m*32
        move.w  %d1,(%a2,%d0.w)
3:      addq.w  #2,%d0
        cmpi.w  #8,%d0
        blt.w   1b
        | sort sprite lines by usage: order in SPR_ORDER (4 bytes)
        lea     SPR_ORDER,%a3
        move.l  #0x00010203,(%a3)
        moveq   #2,%d7                      | bubble sort, 3 passes
4:      moveq   #2,%d6
        lea     SPR_ORDER,%a3
5:      moveq   #0,%d0
        moveq   #0,%d1
        move.b  (%a3),%d0
        move.b  1(%a3),%d1
        add.w   %d0,%d0
        add.w   %d1,%d1
        lea     SPR_USE,%a0
        move.w  (%a0,%d0.w),%d2
        cmp.w   (%a0,%d1.w),%d2
        bcc.w   6f
        move.b  (%a3),%d0
        move.b  1(%a3),(%a3)
        move.b  %d0,1(%a3)
6:      addq.l  #1,%a3
        dbf     %d6,5b
        dbf     %d7,4b
        .if ALLOC_MODE >= 5
        bsr.w   M5Apply                     | v0.05: precomputed plan for this key?
        beq.w   AllocTail                   | hit: done (miss: dynamic mode 4 below)
        .endif
        .if ALLOC_MODE >= 3
        bra.w   Alloc3
        .endif
        | allocate each sprite line
        lea     SPR_ORDER,%a3
        moveq   #3,%d7
10:     moveq   #0,%d5
        move.b  (%a3)+,%d5                  | s
        move.w  %d5,%d4
        lsl.w   #5,%d4
        addi.w  #0x200,%d4                  | src offset of sprite line s
        lea     PAL_SHADOW+2,%a0
        adda.w  %d4,%a0                     | a0 = sprite colours 1..15
        | a) identical owned line?
        moveq   #0,%d6
11:     move.w  (%a2,%d6.w),%d0
        bmi.w   13f
        lea     PAL_SHADOW+2,%a1
        adda.w  %d0,%a1
        movea.l %a0,%a3
        moveq   #14,%d1
12:     cmpm.w  (%a1)+,(%a3)+
        bne.w   13f
        dbf     %d1,12b
        bra.w   30f                         | share line d6/2
13:     addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.w   11b
        | b) free line: prefer m = s, else first free
        move.w  %d5,%d6
        add.w   %d6,%d6
        tst.w   (%a2,%d6.w)
        bmi.w   20f
        moveq   #0,%d6
14:     tst.w   (%a2,%d6.w)
        bmi.w   20f
        addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.w   14b
        bra.w   40f
20:     move.w  %d4,(%a2,%d6.w)             | load sprite palette into MD line d6/2
        bra.w   30f
        | c) no free line.  Cost of sharing line m = SPR_USE[s]*2*dist(m,s);
        |    (ALLOC_STEAL) cost of taking a bg-owned line m = BG_USE[m]*dist(m,s)
        |    (the bg cells of that line then show the sprite colours).
40:     move.l  #0x7FFFFFFF,%d3             | best cost
        moveq   #0,%d2                      | best line*2
        clr.w   STEAL_FLAG
        moveq   #0,%d6
41:     lea     PAL_SHADOW+2,%a1
        adda.w  (%a2,%d6.w),%a1
        movem.l %d2-%d6/%a0,-(%sp)
        bsr.w   PalDistance                 | a0 vs a1 -> d0
        movem.l (%sp)+,%d2-%d6/%a0
        move.w  %d0,%d1                     | dist
        lea     SPR_USE,%a1
        move.w  %d5,%d0
        add.w   %d0,%d0
        move.w  (%a1,%d0.w),%d0
        add.w   %d0,%d0
        addq.w  #1,%d0
        mulu.w  %d1,%d0                     | share cost
        cmp.l   %d3,%d0
        bcc.w   42f
        move.l  %d0,%d3
        move.w  %d6,%d2
        clr.w   STEAL_FLAG
42:
        .if ALLOC_STEAL
        cmpi.w  #0x200,(%a2,%d6.w)          | only lines still showing a bg palette
        bcc.w   43f
        lea     BG_USE,%a1
        move.w  (%a1,%d6.w),%d0
        mulu.w  %d1,%d0                     | steal cost
        cmp.l   %d3,%d0
        bcc.w   43f
        move.l  %d0,%d3
        move.w  %d6,%d2
        st      STEAL_FLAG
43:
        .endif
        addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.w   41b
        move.w  %d2,%d6
        tst.w   STEAL_FLAG
        beq.w   30f
        move.w  %d4,(%a2,%d6.w)             | steal: MD line shows the sprite palette
30:     | SPR_MAP[s] = (d6/2) << 13
        move.w  %d6,%d0
        lsl.w   #8,%d0
        lsl.w   #4,%d0                      | (m*2)<<12 = m<<13
        lea     SPR_MAP,%a1
        move.w  %d5,%d1
        add.w   %d1,%d1
        move.w  %d0,(%a1,%d1.w)
        lea     SPR_ORDER+4,%a3
        suba.w  %d7,%a3                     | next order byte (a3 was reused)
        dbf     %d7,10b
AllocTail:
        | 3. unowned lines -> bg line m
        moveq   #0,%d0
50:     tst.w   (%a2,%d0.w)
        bpl.w   51f
        move.w  %d0,%d1
        lsl.w   #4,%d1
        move.w  %d1,(%a2,%d0.w)
51:     addq.w  #2,%d0
        cmpi.w  #8,%d0
        blt.w   50b
        rts


        .if ALLOC_MODE >= 3
| ---------------------------------------------------------------------------
|  Mode 3 (v0.02 default): exact shares first, then merge the CHEAPEST pair
|  (sprite line -> owned line, or -> another open sprite line) until the open
|  sprite lines fit in the free MD lines; then open lines take free lines.
|  cost = cells(s) * sum|dR|+|dG|+|dB|   (unused lines cost 0: merged first)
|  ASG[s]: MD line*2 | 0x100+t*2 (follows sprite line t) | -1 open
| ---------------------------------------------------------------------------
Alloc3:
        sf      ALLOC_MERGED
        sf      PRESSURE
        .if ALLOC_SPLIT
        moveq   #-1,%d0
        move.w  %d0,SPLIT_S
        move.w  %d0,SPLIT_T
        move.w  %d0,SPLIT_M
        .endif
        | a2 = MD_SRC (owners set), SPR_ORDER sorted.  Frame: 4x8 word matrix
        | D[s][c]: c 0-3 = distance to owned MD line c, c 4-7 = to sprite line c-4.
        | Each distance is computed once (<= 16+6 PalDistance calls, only for
        | used sprite lines); the merge loop then works on the cached matrix.
        lea     DMAT,%a4                    | cached matrix (v0.03): rebuilt only when
        lea     ASG,%a3                     | the colours, owners or used lines change
        lea     SPR_USE,%a1
        moveq   #0,%d5                      | step 1: unused sprite lines -> line 0
60:     move.w  #-1,(%a3,%d5.w)
        tst.w   (%a1,%d5.w)
        bne.s   61f
        clr.w   (%a3,%d5.w)
61:     addq.w  #2,%d5
        cmpi.w  #8,%d5
        blt.s   60b
        moveq   #0,%d5                      | step 2: exact matches
20:     tst.w   (%a3,%d5.w)
        bpl.s   24f
        bsr.w   SprColours
        moveq   #0,%d6
21:     move.w  (%a2,%d6.w),%d0
        bmi.s   23f
        lea     PAL_SHADOW+2,%a1
        adda.w  %d0,%a1
        movea.l %a0,%a5
        moveq   #14,%d1
22:     cmpm.w  (%a1)+,(%a5)+
        bne.s   23f
        dbf     %d1,22b
        move.w  %d6,(%a3,%d5.w)
        bra.s   24f
23:     addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.s   21b
24:     addq.w  #2,%d5
        cmpi.w  #8,%d5
        blt.s   20b
        moveq   #0,%d0                      | step 3a: distance matrix (cache key: PAL_GEN,
        lea     SPR_USE,%a1                 | MD_SRC, used sprite lines)
        moveq   #3,%d1
69:     tst.w   (%a1)+
        sne     %d2
        add.b   %d2,%d2
        addx.w  %d0,%d0
        dbf     %d1,69b
        lea     DKEY,%a1
        move.w  PAL_GEN,%d1
        cmp.w   (%a1),%d1
        bne.s   67f
        cmp.w   2(%a1),%d0
        bne.s   67f
        move.l  (%a2),%d1
        cmp.l   4(%a1),%d1
        bne.s   67f
        move.l  4(%a2),%d1
        cmp.l   8(%a1),%d1
        beq.w   30f                         | same inputs: the matrix is still valid
67:     move.w  PAL_GEN,(%a1)+
        move.w  %d0,(%a1)+
        move.l  (%a2),(%a1)+
        move.l  4(%a2),(%a1)+
        addq.l  #1,PROF_DMAT
        PSTART 9
        bsr.w   LineSums                    | drop cached distances of changed lines
        moveq   #0,%d5
62:     tst.w   (%a3,%d5.w)
        bpl.w   68f
        moveq   #0,%d6
63:     move.w  (%a2,%d6.w),%d0             | s vs owned line c
        bmi.s   64f
        move.w  %d5,%d1
        lsl.w   #4,%d1
        addi.w  #0x200,%d1
        bsr.w   CachedDist
        move.w  %d5,%d1
        lsl.w   #3,%d1
        add.w   %d6,%d1
        move.w  %d0,(%a4,%d1.w)
64:     addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.s   63b
        move.w  %d5,%d6                     | s vs later open sprite line t
65:     addq.w  #2,%d6
        cmpi.w  #8,%d6
        bge.s   68f
        tst.w   (%a3,%d6.w)
        bpl.s   65b
        move.w  %d6,%d0
        lsl.w   #4,%d0
        addi.w  #0x200,%d0
        move.w  %d5,%d1
        lsl.w   #4,%d1
        addi.w  #0x200,%d1
        bsr.w   CachedDist
        move.w  %d5,%d1                     | D[s][4+t]
        lsl.w   #3,%d1
        add.w   %d6,%d1
        move.w  %d0,8(%a4,%d1.w)
        move.w  %d6,%d1                     | D[t][4+s]
        lsl.w   #3,%d1
        add.w   %d5,%d1
        move.w  %d0,8(%a4,%d1.w)
        bra.s   65b
68:     addq.w  #2,%d5
        cmpi.w  #8,%d5
        blt.w   62b
        PEND 9
30:     moveq   #0,%d0                      | step 3b: merge while open > free
        moveq   #0,%d1
        moveq   #0,%d2
31:     tst.w   (%a3,%d2.w)
        bpl.s   32f
        addq.w  #1,%d0
32:     tst.w   (%a2,%d2.w)
        bpl.s   33f
        addq.w  #1,%d1
33:     addq.w  #2,%d2
        cmpi.w  #8,%d2
        blt.s   31b
        cmp.w   %d1,%d0
        ble.w   40f
        st      PRESSURE                    | more palettes than MD lines
        move.l  #0x7FFFFFFF,%d4             | best cost
        moveq   #0,%d3                      | best s
        moveq   #0,%d7                      | best target code
        lea     SPR_USE,%a1
        moveq   #0,%d5
34:     tst.w   (%a3,%d5.w)
        bpl.w   39f
        .if ALLOC_SPLIT
        cmp.w   SPLIT_T,%d5                 | the upper/lower partner of a split keeps its line
        beq.s   39f
        .endif
        move.w  (%a1,%d5.w),%d1             | weight = cells + ALLOC_FLOOR: small but
        addi.w  #ALLOC_FLOOR,%d1            | vital sprites (shots, bullets) still count
        .if ALLOC_SPLIT
        lea     ALLOC_PRIO(%pc),%a0
        mulu.w  (%a0,%d5.w),%d1             | importance of the C-2 sprite line
        .endif
        moveq   #0,%d6
35:     move.w  %d5,%d2
        lsl.w   #3,%d2
        add.w   %d6,%d2                     | d2 = index of D[s][c]
        tst.w   (%a2,%d6.w)                 | owned MD line c?
        bmi.s   36f
        move.w  (%a4,%d2.w),%d0
        mulu.w  %d1,%d0
        cmp.l   %d4,%d0
        bcc.s   36f
        move.l  %d0,%d4
        move.w  %d5,%d3
        move.w  %d6,%d7
36:     cmp.w   %d5,%d6                     | another open sprite line?
        beq.s   37f
        tst.w   (%a3,%d6.w)
        bpl.s   37f
        .if ALLOC_SPLIT
        cmp.w   SPLIT_T,%d6                 | nobody else joins a split line
        beq.s   37f
        .if SPLIT_PEN
        move.l  #SPLIT_PEN,%d0              | mode 5: a split costs CPU time; a merge
        .else                               | cheaper than this is taken instead
        moveq   #0,%d0
        .endif
        tst.w   SPLIT_T
        bpl.s   361f                        | one split per frame
        lea     SEPOK,%a0
        tst.b   (%a0,%d2.w)
        bne.s   362f                        | vertically apart: sharing costs nothing
361:
        .endif
        move.w  8(%a4,%d2.w),%d0
        mulu.w  %d1,%d0
362:    cmp.l   %d4,%d0
        bcc.s   37f
        move.l  %d0,%d4
        move.w  %d5,%d3
        move.w  %d6,%d7
        addi.w  #0x100,%d7
37:     addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.w   35b
39:     addq.w  #2,%d5
        cmpi.w  #8,%d5
        blt.w   34b
        cmpi.l  #0x7FFFFFFF,%d4             | no candidate left (split partners only): stop merging
        beq.w   40f
        tst.l   %d4
        beq.s   38f
        st      ALLOC_MERGED                | lossy merge (colours of another line)
38:     move.w  %d7,(%a3,%d3.w)
        .if ALLOC_SPLIT
        cmpi.w  #0x100,%d7
        blt.w   30b
        tst.w   SPLIT_T
        bpl.w   30b
        move.w  %d7,%d2
        subi.w  #0x100,%d2                  | t*2
        move.w  %d3,%d0
        lsl.w   #3,%d0
        add.w   %d2,%d0
        lea     SEPOK,%a0
        tst.b   (%a0,%d0.w)
        beq.w   30b
        move.w  %d3,SPLIT_S                 | s shares t's line, split by the H-int
        move.w  %d2,SPLIT_T
        .endif
        bra.w   30b
40:     lea     SPR_ORDER,%a4               | step 4: open lines -> free lines
        moveq   #3,%d7
41:     moveq   #0,%d5
        move.b  (%a4)+,%d5
        add.w   %d5,%d5
        tst.w   (%a3,%d5.w)
        bpl.s   45f
        move.w  %d5,%d6
        tst.w   (%a2,%d6.w)
        bmi.s   44f
        moveq   #0,%d6
42:     tst.w   (%a2,%d6.w)
        bmi.s   44f
        addq.w  #2,%d6
        cmpi.w  #8,%d6
        blt.s   42b
        moveq   #0,%d6
        bra.s   43f
44:     move.w  %d5,%d0
        lsl.w   #4,%d0
        addi.w  #0x200,%d0
        move.w  %d0,(%a2,%d6.w)
43:     move.w  %d6,(%a3,%d5.w)
45:     dbf     %d7,41b
        moveq   #2,%d7                      | resolve "follows t"
46:     moveq   #0,%d5
47:     move.w  (%a3,%d5.w),%d0
        cmpi.w  #0x100,%d0
        blt.s   48f
        subi.w  #0x100,%d0
        move.w  (%a3,%d0.w),(%a3,%d5.w)
48:     addq.w  #2,%d5
        cmpi.w  #8,%d5
        blt.s   47b
        dbf     %d7,46b
        lea     SPR_MAP,%a1
        moveq   #0,%d5
49:     move.w  (%a3,%d5.w),%d0
        andi.w  #6,%d0
        lsl.w   #8,%d0
        lsl.w   #4,%d0
        move.w  %d0,(%a1,%d5.w)
        addq.w  #2,%d5
        cmpi.w  #8,%d5
        blt.s   49b
        .if ALLOC_SPLIT
        move.w  SPLIT_T,%d0
        bmi.s   50f
        move.w  (%a3,%d0.w),%d0             | resolved MD line of the split pair
        andi.w  #6,%d0
        move.w  %d0,SPLIT_M
50:
        .endif
        bra.w   AllocTail

        .if ALLOC_MODE >= 5
| ---------------------------------------------------------------------------
|  Mode 5 (v0.05): palette plans precomputed on the PC (tools/mode5/mode5_tables.py)
|  from allocation traces of many runs (MAME + GPGX, several seeds).  Key = used
|  bg / sprite lines, display blank and the colours 1-15 of every used line,
|  hashed; the plan is found by binary search.  Plan A = best assignment without
|  H-int; plan B (only for scenes where plan A shows a visible merge) = the same
|  with sprite line s following t's MD line below an H-int split, used only while
|  the two are vertically apart this frame.  PRESSURE (SepScan + sprite Y edges)
|  is only set for keys that have a plan B.  Miss -> dynamic allocation (mode 4).
|  In: a2 = MD_SRC with the bg owners.  Out: Z=1 applied, Z=0 miss.
| ---------------------------------------------------------------------------
M5Apply:
        moveq   #0,%d1                      | mask: bg line m -> bit 5+m, sprite s -> bit 1+s
        lea     BG_USE,%a0
        lea     BG_ACC,%a1
        moveq   #5,%d2
1:      move.w  (%a0)+,%d0
        or.w    (%a1)+,%d0
        beq.s   2f
        bset    %d2,%d1
2:      addq.w  #1,%d2
        cmpi.w  #9,%d2
        bne.s   1b
        lea     SPR_USE,%a0
        moveq   #1,%d2
3:      tst.w   (%a0)+
        beq.s   4f
        bset    %d2,%d1
4:      addq.w  #1,%d2
        cmpi.w  #5,%d2
        bne.s   3b
        btst    #0,SH_CTRL
        beq.s   5f
        bset    #0,%d1
5:      move.w  PAL_GEN,%d0
        cmp.w   M5_GEN,%d0
        bne.s   6f
        cmp.w   M5_MASK,%d1
        bne.s   6f
        tst.b   M5_VALID
        bne.w   20f                         | same inputs as last time: cached result
6:      move.w  %d0,M5_GEN
        move.w  %d1,M5_MASK
        st      M5_VALID
        | v0.05.1: signature of the bg state (bg mask + colours of the used bg lines); a change
        | restarts BG_AGE (plan C thresholds count from the last change)
        move.w  %d1,%d0
        andi.l  #0x1E0,%d0
        moveq   #0,%d4
        lea     PAL_SHADOW+2,%a0
        moveq   #5,%d5
        bsr.w   M5Lines
        cmp.l   BG_SIG,%d0
        beq.s   7f
        move.l  %d0,BG_SIG
        clr.w   BG_AGE
7:
        | hash: a = mask, b = 0x5A5A1234; per colour word w: a = rol(a,5) + w; b += a
        moveq   #0,%d0
        move.w  %d1,%d0
        move.l  #0x5A5A1234,%d3
        moveq   #0,%d4                      | high word stays 0 (move.w below)
        lea     PAL_SHADOW+2,%a0
        moveq   #5,%d5
        bsr.w   M5Lines                     | bg lines 0-3 (bits 5-8)
        lea     PAL_SHADOW+0x200+2,%a0
        moveq   #1,%d5
        bsr.w   M5Lines                     | sprite lines 0-3 (bits 1-4)
        swap    %d3
        eor.l   %d3,%d0                     | hash = a ^ rol(b,16)
        | binary search in M5TAB
        lea     M5TAB(%pc),%a3
        move.w  4(%a3),%d6                  | N
        lea     8(%a3),%a4                  | hashes
        moveq   #0,%d4                      | lo
        move.w  %d6,%d5                     | hi (exclusive)
10:     cmp.w   %d5,%d4
        bcc.s   15f
        move.w  %d4,%d2
        add.w   %d5,%d2
        lsr.w   #1,%d2                      | mid
        move.w  %d2,%d7
        add.w   %d7,%d7
        add.w   %d7,%d7
        cmp.l   (%a4,%d7.w),%d0
        beq.s   12f
        bcs.s   11f
        move.w  %d2,%d4                     | hash > table[mid]: lo = mid + 1
        addq.w  #1,%d4
        bra.s   10b
11:     move.w  %d2,%d5                     | hash < table[mid]: hi = mid
        bra.s   10b
12:     add.w   %d6,%d6
        add.w   %d6,%d6
        adda.w  %d6,%a4                     | records after the N hashes
        mulu.w  #26,%d2                     | v0.07: 26-byte records (M5T3)
        adda.w  %d2,%a4
        move.l  %a4,M5_REC
        bra.s   20f
15:     clr.l   M5_REC
20:     sf      SPLIT_TU                    | v0.06: no tight split unless the record asks
        clr.w   FUSE_MASK                   | v0.07: no mixed line unless the plan has one
        sf      SPLIT2
        move.l  M5_REC,%d0
        bne.s   21f
        addq.l  #1,M5_MISS
        move.w  #0xFFFF,M5_TWAIT
        sf      M5_CNOW
        moveq   #1,%d0                      | Z=0: miss
        rts
21:     addq.l  #1,M5_HIT
        movea.l %d0,%a4
        moveq   #-1,%d0
        move.w  %d0,SPLIT_S
        move.w  %d0,SPLIT_T
        move.w  %d0,SPLIT_M
        movea.l %a4,%a0                     | plan A
        move.b  10(%a4),%d7                 | flags
        moveq   #1,%d4                      | lossy flag of the plan used (b0 A, b2 B, b3 C)
        sf      M5_CNOW
        | v0.05.1 plan C: once the bg state has lasted T game frames
        move.w  16(%a4),%d0
        cmpi.w  #0xFFFF,%d0
        beq.s   23f                         | no plan C: nothing to wait for
        cmp.w   BG_AGE,%d0
        bls.s   24f                         | T <= BG_AGE: plan C now
        move.w  %d0,M5_TWAIT                | the VBlank re-allocates when BG_AGE reaches T
        bra.s   22f
24:     move.w  #0xFFFF,M5_TWAIT
        lea     12(%a4),%a0                 | plan C (no H-int split)
        move.w  22(%a4),FUSE_MASK           | v0.07 mix of plan C
        moveq   #0x30,%d0
        and.b   24(%a4),%d0
        lsr.w   #3,%d0
        move.w  %d0,FUSE_X
        moveq   #8,%d4
        st      M5_CNOW
        addq.l  #1,M5_CHIT
        bra.w   25f
23:     move.w  %d0,M5_TWAIT
22:     move.w  18(%a4),FUSE_MASK           | v0.07 mix of plan A: colours of the mask in the line of
        moveq   #3,%d0                      | sprite line x come from x, not from the line's owner
        and.b   24(%a4),%d0
        add.w   %d0,%d0
        move.w  %d0,FUSE_X
        moveq   #0,%d0
        move.b  8(%a4),%d0                  | split s
        .if M5_SPLIT == 0
        bra.w   25f                         | variant without H-int: plan A always
        .endif
        bmi.w   25f
        moveq   #0,%d1
        move.b  9(%a4),%d1                  | split t
        | v0.06 tight split (record byte 11 = 0x80 | u*2): t and u above, s below with a gap
        | of TIGHT_GAP lines only (Sonic station ending: friends rows 61-103, Sonic from 108).
        tst.b   11(%a4)
        beq.s   35f
        movem.w %d0-%d1,-(%sp)
        bsr.w   TightState
        move.w  %d0,%d2
        movem.w (%sp)+,%d0-%d1
        tst.w   %d2
        beq.w   25f                         | not apart this frame: plan A (EdgePass checks again)
        move.b  11(%a4),SPLIT_TU
        subq.w  #2,%d2
        bne.s   37f
        move.b  25(%a4),SPLIT2              | v0.07: second line split too (0x80 | v*2)
        bra.s   37f
35:     move.w  %d0,%d2                     | SEP_MASK bit = 4*min(s,t) + max(s,t)
        move.w  %d1,%d3
        cmp.w   %d2,%d3
        bcc.s   22f
        exg     %d2,%d3
22:     add.w   %d2,%d2
        add.w   %d2,%d2
        add.w   %d3,%d2
        move.w  SEP_MASK,%d3
        btst    %d2,%d3
        beq.w   25f                         | not apart this frame: plan A
37:     lea     4(%a4),%a0                  | plan B
        move.w  20(%a4),FUSE_MASK           | v0.07 mix of plan B (upper group of a tight split)
        moveq   #12,%d2
        and.b   24(%a4),%d2
        lsr.w   #1,%d2
        move.w  %d2,FUSE_X
        add.w   %d0,%d0
        move.w  %d0,SPLIT_S
        add.w   %d1,%d1
        move.w  %d1,SPLIT_T
25:     lea     ASG,%a3
        lea     SPR_MAP,%a1
        moveq   #0,%d5                      | s*2
        moveq   #0,%d6                      | s
26:     move.b  (%a0,%d6.w),%d0
        btst    #6,%d0
        beq.s   27f
        clr.w   (%a3,%d5.w)                 | unused line -> MD line 0
        clr.w   (%a1,%d5.w)
        bra.s   29f
27:     moveq   #3,%d1
        and.b   %d0,%d1
        add.w   %d1,%d1                     | MD line*2
        move.w  %d1,(%a3,%d5.w)
        move.w  %d1,%d2
        lsl.w   #8,%d2
        lsl.w   #4,%d2                      | (m*2) << 12 = m << 13
        move.w  %d2,(%a1,%d5.w)
        tst.b   %d0
        bpl.s   29f
        move.w  %d6,%d2                     | s loads its palette into MD line m
        lsl.w   #5,%d2
        addi.w  #0x200,%d2
        move.w  %d2,(%a2,%d1.w)
29:     addq.w  #2,%d5
        addq.w  #1,%d6
        cmpi.w  #4,%d6
        bne.s   26b
        move.w  SPLIT_T,%d0
        bmi.s   30f
        move.w  (%a3,%d0.w),SPLIT_M         | MD line*2 of the split pair
        tst.b   SPLIT2
        beq.s   30f
        | v0.07 double split: u goes above v in v's line instead of sharing t's line
        moveq   #6,%d0
        and.b   SPLIT2,%d0                  | v*2 (below)
        moveq   #6,%d1
        and.b   SPLIT_TU,%d1                | u*2 (above)
        move.w  (%a3,%d0.w),(%a3,%d1.w)
        move.w  (%a1,%d0.w),(%a1,%d1.w)
        clr.w   FUSE_MASK                   | nothing shares a line above the split
30:     move.w  %d4,%d0                     | ALLOC_MERGED: plan A lossy (b0) / B (b2) / C (b3)
        tst.w   SPLIT_M
        bmi.s   31f
        moveq   #4,%d0
31:     and.b   %d7,%d0
        sne     ALLOC_MERGED
        .if M5_SPLIT
        tst.b   M5_CNOW                     | plan C: no split
        bne.s   32f
        tst.b   8(%a4)                      | PRESSURE (SepScan, Y edges) only where a
        spl     PRESSURE                    | split can help
        bra.s   33f
32:     sf      PRESSURE
33:
        .else
        sf      PRESSURE
        .endif
        moveq   #0,%d0                      | Z=1: applied
        rts
| TightState (v0.07): a4 = record -> d0 = 0 no tight split possible with the edges measured last,
| 1 split t (+u) / s, 2 the same plus u / v in the line of v (record byte 25 = 0x80 | v*2).  d1-d3/a1 used.
TightState:
        moveq   #0,%d0
        move.b  11(%a4),%d3
        beq.s   9f
        lea     SPR_YLO,%a1
        andi.w  #6,%d3                      | u*2
        move.w  8(%a1,%d3.w),%d2            | bottom of u
        moveq   #0,%d1
        move.b  9(%a4),%d1
        add.w   %d1,%d1
        move.w  8(%a1,%d1.w),%d1            | bottom of t
        cmp.w   %d2,%d1
        bls.s   1f
        move.w  %d1,%d2                     | bottom of the upper group
1:      moveq   #0,%d1
        move.b  8(%a4),%d1
        add.w   %d1,%d1
        move.w  (%a1,%d1.w),%d1             | top of s
        sub.w   %d2,%d1
        cmpi.w  #TIGHT_MIN,%d1
        blt.s   9f
        moveq   #1,%d0
        move.b  25(%a4),%d3
        beq.s   9f
        andi.w  #6,%d3
        move.w  (%a1,%d3.w),%d1             | top of v
        sub.w   %d2,%d1
        cmpi.w  #-TIGHT2_OVER,%d1
        blt.s   9f
        moveq   #2,%d0
9:      rts
| TightCheck (v0.07, after EdgePass): v0.06 looked at the tight condition only when something else caused a
| re-allocation, so a scene that started with the sprites still moving kept plan A to its end.
TightCheck:
        move.l  M5_REC,%d0
        beq.s   9f
        movea.l %d0,%a4
        tst.b   11(%a4)
        beq.s   9f
        tst.b   M5_CNOW
        bne.s   9f
        bsr.s   TightState
        tst.b   SPLIT_TU                    | state in use: 0, 1 or 2
        beq.s   1f
        subq.w  #1,%d0
        tst.b   SPLIT2
        beq.s   1f
        subq.w  #1,%d0
1:      tst.w   %d0
        beq.s   9f
        st      PAL_DIRTY                   | different: re-allocate in the next VBlank
9:      rts
| a0 = colour 1 of line 0 of the group, d5 = mask bit of line 0, d1 = mask
M5Lines:
        moveq   #3,%d6
1:      btst    %d5,%d1
        beq.s   3f
        moveq   #14,%d7
        movea.l %a0,%a1
2:      rol.l   #5,%d0
        move.w  (%a1)+,%d4
        add.l   %d4,%d0
        add.l   %d0,%d3
        dbf     %d7,2b
3:      lea     32(%a0),%a0
        addq.w  #1,%d5
        dbf     %d6,1b
        rts
        .balign 2
M5TAB:  .incbin "mode5_table.bin"
        .balign 2
        .endif

        .if ALLOC_SPLIT
| Merge-cost multiplier per C-2 sprite line.  Contents seen in every capture of
| the full game (docs/test/v0.03, arcade index masks): 0 = player ship with
| Sonic in the cockpit, 1 = characters (Eggman's capsule, Sonic in the ending),
| 2 = enemies / bosses / rescued friends, 3 = shots, bullets, exhaust flames.
ALLOC_PRIO:
        .word   4,4,2,2

| ---------------------------------------------------------------------------
|  SepScan (VBlank): for every pair of used sprite lines, are they vertically
|  apart by >= 12 lines with the middle of the gap on screen lines 24-200?
|  -> SEPOK[s*16+t*2], SEP_MASK (6 bits).  Uses last frame's edges.
| ---------------------------------------------------------------------------
SepScan:
        PSTART 4
        lea     SPR_USE,%a0
        lea     SPR_YLO,%a1
        lea     SEPOK,%a2
        moveq   #0,%d0
        moveq   #3,%d1
0:      move.l  %d0,(%a2)+                  | clear the 4x4 byte matrix (rows of 16 bytes)
        move.l  %d0,(%a2)+
        lea     8(%a2),%a2
        dbf     %d1,0b
        lea     SEPOK,%a2
        moveq   #0,%d6                      | mask
        moveq   #0,%d4                      | s*2
1:      tst.w   (%a0,%d4.w)
        beq.s   9f
        move.w  %d4,%d5                     | t*2 > s*2
2:      addq.w  #2,%d5
        cmpi.w  #8,%d5
        bge.s   9f
        tst.w   (%a0,%d5.w)
        beq.s   2b
        move.w  8(%a1,%d4.w),%d1            | s above t ?
        move.w  (%a1,%d5.w),%d2
        sub.w   %d1,%d2                     | gap = top(t) - bottom(s)
        cmpi.w  #12,%d2
        bge.s   3f
        move.w  8(%a1,%d5.w),%d1            | t above s ?
        move.w  (%a1,%d4.w),%d2
        sub.w   %d1,%d2
        cmpi.w  #12,%d2
        blt.s   2b
3:      lsr.w   #1,%d2
        add.w   %d2,%d1                     | middle of the gap (SAT coords)
        cmpi.w  #128+24,%d1
        blt.s   2b
        cmpi.w  #128+200,%d1
        bgt.s   2b
        move.w  %d4,%d0
        lsl.w   #3,%d0
        add.w   %d5,%d0
        st      (%a2,%d0.w)                 | SEPOK[s*16+t*2]
        move.w  %d5,%d0
        lsl.w   #3,%d0
        add.w   %d4,%d0
        st      (%a2,%d0.w)                 | SEPOK[t*16+s*2]
        move.w  %d4,%d7                     | pair bit = s*4 + t (fixed per pair)
        add.w   %d7,%d7
        move.w  %d5,%d1
        lsr.w   #1,%d1
        add.w   %d1,%d7
        bset    %d7,%d6
        bra.s   2b
9:      addq.w  #2,%d4
        cmpi.w  #6,%d4
        blt.s   1b
        .if SPLIT_COOL
        move.l  MD_FRAMES,%d0               | v0.04: a pair that touched during its split
        cmp.l   COOL_END,%d0                | is not split again for SPLIT_COOL VBlanks
        bcc.s   8f
        move.w  COOL_S,%d4
        move.w  COOL_T,%d5
        move.w  %d4,%d0
        lsl.w   #3,%d0
        add.w   %d5,%d0
        sf      (%a2,%d0.w)
        move.w  %d5,%d0
        lsl.w   #3,%d0
        add.w   %d4,%d0
        sf      (%a2,%d0.w)
        cmp.w   %d4,%d5
        bcc.s   7f
        exg     %d4,%d5
7:      add.w   %d4,%d4
        lsr.w   #1,%d5
        add.w   %d5,%d4
        bclr    %d4,%d6
8:
        .endif
        .if EXPERIMENT == 5
        moveq   #0,%d6                      | test only: never split (Y edges still kept)
        lea     SEPOK,%a2
        moveq   #15,%d0
71:     clr.l   (%a2)+
        dbf     %d0,71b
        .endif
        move.w  %d6,SEP_MASK
        PEND 4
        rts

| ---------------------------------------------------------------------------
|  SplitFrame (VBlank, VDP safe): if two sprite lines share MD line SPLIT_M,
|  load the upper one's colours now and the lower one's into HINT_BUF, and arm
|  one H-int at the middle of the gap between them.  Otherwise H-int off.
| ---------------------------------------------------------------------------
SplitFrame:
        lea     VDP_CTRL,%a5
        move.w  SPLIT_M,%d0
        bmi.w   90f
        btst    #0,SH_CTRL                  | display blanked by the game: nothing to split
        bne.w   90f
        move.w  SPLIT_S,%d1
        move.w  SPLIT_T,%d2
        lea     SPR_YLO,%a0
        move.w  (%a0,%d1.w),%d3
        cmp.w   (%a0,%d2.w),%d3
        bls.s   1f
        exg     %d1,%d2                     | d1 = upper line, d2 = lower line
1:      move.w  8(%a0,%d1.w),%d3            | bottom of the upper one
        move.w  (%a0,%d2.w),%d4             | top of the lower one
        tst.b   SPLIT_TU
        beq.s   2f
        move.l  %d5,-(%sp)                  | v0.06 tight split: u also above, gap TIGHT_GAP
        moveq   #6,%d5
        and.b   SPLIT_TU,%d5
        cmp.w   8(%a0,%d5.w),%d3
        bcc.s   3f
        move.w  8(%a0,%d5.w),%d3
3:      move.l  (%sp)+,%d5
        sub.w   %d3,%d4
        cmpi.w  #TIGHT_MIN,%d4
        blt.w   80f
        cmpi.w  #TIGHT_GAP,%d4
        bge.s   5f
        moveq   #TIGHT_GAP,%d4              | v0.07: overlapping rows: cut right below the upper group
5:      tst.b   SPLIT2
        beq.s   4f
        moveq   #TIGHT_GAP-6,%d4            | double split: 3 lines earlier, 8 lines of writes
        bra.s   4f
2:      sub.w   %d3,%d4
        cmpi.w  #SPLIT_GAP,%d4
        blt.w   80f                         | they touch this frame: SepScan re-allocates next
4:      asr.w   #1,%d4
        add.w   %d3,%d4
        subi.w  #128+2,%d4                  | switch line (screen), 2 lines early
        cmpi.w  #20,%d4
        blt.w   80f
        cmpi.w  #210,%d4
        bgt.w   80f
        move.w  %d4,SPLIT_LINE
        bsr.w   SplitBufs                   | a1 = BUF of S, a2 = BUF of T (CRAM words, cached)
        cmp.w   SPLIT_S,%d1                 | d1 = upper line
        beq.s   1f
        exg     %a1,%a2
1:      move.l  %a2,HINT_PTR                | lower palette -> H-int
        .if HDIAG == 1
        | v0.06 diagnostic C: list only the colours that differ (CRAM command + colour)
        movem.l %d0-%d1/%d5/%a1-%a3,-(%sp)
        lea     HSP_LIST,%a3
        moveq   #0,%d1
        move.l  HINT_CMD,%d0
        moveq   #14,%d5
41:     cmpm.w  (%a1)+,(%a2)+
        beq.s   42f
        move.l  %d0,(%a3)+
        move.w  -2(%a2),(%a3)+
        addq.w  #1,%d1
42:     addi.l  #2<<16,%d0
        dbf     %d5,41b
        move.w  %d1,HSP_N
        movem.l (%sp)+,%d0-%d1/%d5/%a1-%a3
        .endif
        .if HDIAG == 2
        | v0.06 diagnostic D: backdrop colour (C-2 bg line 0 colour 0 via the LUT) for the marker restore
        moveq   #0,%d5
        move.w  PAL_SHADOW,%d5
        andi.w  #0x7FFF,%d5
        add.l   %d5,%d5
        lea     COLOR_LUT,%a3
        move.w  (%a3,%d5.l),BACKDROP
        .endif
        lea     -4(%a5),%a0                 | VDP_DATA
        tst.b   SPLIT2
        beq.s   6f
        move.l  S2_CMD,(%a5)                | v0.07 double split: upper palette of the second line
        lea     S2_UP,%a2
        moveq   #14,%d5
7:      move.w  (%a2)+,(%a0)
        dbf     %d5,7b
6:      move.l  HINT_CMD,(%a5)              | upper palette -> CRAM now
        .rept   15                          | v0.04: unrolled
        move.w  (%a1)+,(%a0)
        .endr
        btst    #3,1(%a5)                   | still in the VBlank?
        beq.s   20f
        | arm: H-int at the end of line d4-1 (counter = d4-1, reloaded every frame)
        subq.w  #1,%d4
        andi.w  #0xFF,%d4
        ori.w   #0x8A00,%d4
        move.w  %d4,(%a5)
        .if (EXPERIMENT == 3) || (EXPERIMENT == 4)
        rts                                 | test only: never enable the H-int
        .endif
        move.w  #VDP_HINT_ON,(%a5)
        move.w  #2,HINT_ARM
        addq.l  #1,SPLIT_ARMS
        rts
20:     | late (a long re-allocation ran past the VBlank): the H-int counter is
        | already running with the reg 10 value of the VBlank (8, the arcade value,
        | when no split was active: an H-int every 9 lines).  Poll mode: the
        | H-int closest before the switch line waits for it.
        move.w  #VDP_HINT_ON,(%a5)
        move.w  #3,HINT_ARM
        addq.l  #1,SPLIT_LATE
        rts
80:     | no usable gap this frame: H-int off, MD line m shows its owner T (no re-allocation)
        move.w  #VDP_HINT_OFF,(%a5)
        move.w  #0x8AFF,(%a5)
        clr.w   HINT_ARM
        addq.l  #1,SPLIT_FALLS
        st      SEP_FORCE                   | re-check the separation next VBlank
        .if SPLIT_COOL
        move.w  SPLIT_S,COOL_S
        move.w  SPLIT_T,COOL_T
        move.l  MD_FRAMES,%d0
        addi.l  #SPLIT_COOL,%d0
        move.l  %d0,COOL_END
        .endif
        bsr.w   SplitBufs
        lea     SPR_USE,%a0                 | the line with more cells keeps its colours
        move.w  SPLIT_S,%d0
        move.w  SPLIT_T,%d1
        move.w  (%a0,%d0.w),%d0
        cmp.w   (%a0,%d1.w),%d0
        bls.s   2f
        movea.l %a1,%a2
2:      move.l  HINT_CMD,(%a5)
        lea     -4(%a5),%a0
        moveq   #14,%d7
3:      move.w  (%a2)+,(%a0)
        dbf     %d7,3b
        rts
90:     tst.w   HINT_ARM
        beq.s   99f
        move.w  #VDP_HINT_OFF,(%a5)
        move.w  #0x8A08,(%a5)               | IE1 off; reg 10 back to the arcade value 8
                                            | (counter cycles every 9 lines: late arm)
        clr.w   HINT_ARM                    | split over (only reached right after a
99:     rts                                 | re-allocation, whose upload follows)

| SplitBufs: CRAM words of sprite lines SPLIT_S (-> a1) and SPLIT_T (-> a2),
| converted through the LUT only when the allocation or the split pair changed.
| Also sets HINT_CMD (CRAM write of colour 1 of MD line SPLIT_M).  Keeps d1-d4.
SplitBufs:
        move.w  PROF_ALLOC+2,%d5            | bumped on every allocation/upload
        swap    %d5
        move.b  SPLIT_S+1,%d5
        lsl.w   #8,%d5
        move.b  SPLIT_T+1,%d5
        lea     SPLIT_BUFS,%a1
        lea     SPLIT_BUFT,%a2
        cmp.l   SPLIT_CKEY,%d5
        beq.w   9f
        move.l  %d5,SPLIT_CKEY
        move.w  SPLIT_M,%d5                 | CRAM address of colour 1 of MD line m: m*16+2
        lsl.w   #4,%d5
        addq.w  #2,%d5
        swap    %d5
        clr.w   %d5
        ori.l   #0xC0000000,%d5
        move.l  %d5,HINT_CMD
        lea     COLOR_LUT,%a3
        move.w  SPLIT_S,%d6
        bsr.w   5f
        move.w  SPLIT_T,%d6
        movea.l %a2,%a1
        bsr.w   5f
        .if ALLOC_MODE >= 5
        tst.b   SPLIT2
        beq.s   4f
        | v0.07 double split: colours of v (lower) and u (upper), CRAM command of v's line
        lea     S2_LOW,%a1
        moveq   #6,%d6
        and.b   SPLIT2,%d6
        lea     ASG,%a0
        move.w  (%a0,%d6.w),%d5
        lsl.w   #4,%d5
        addq.w  #2,%d5
        swap    %d5
        clr.w   %d5
        ori.l   #0xC0000000,%d5
        move.l  %d5,S2_CMD
        bsr.w   5f
        lea     S2_UP,%a1
        moveq   #6,%d6
        and.b   SPLIT_TU,%d6
        bsr.w   5f
4:
        .endif
        lea     SPLIT_BUFS,%a1
        lea     SPLIT_BUFT,%a2
        .if ALLOC_MODE >= 5
        | v0.07: mix of the upper group (tight split): x's colours over T's
        move.w  FUSE_MASK,%d5
        beq.s   9f
        move.w  FUSE_X,%d6
        cmp.w   SPLIT_S,%d6
        beq.s   9f
        lea     ASG,%a0
        move.w  (%a0,%d6.w),%d7
        cmp.w   SPLIT_M,%d7
        bne.s   9f                          | the mix is in another line: UploadPalette did it
        lea     PAL_SHADOW+0x200,%a0
        lsl.w   #4,%d6
        adda.w  %d6,%a0
        lsr.w   #1,%d5
7:      addq.l  #2,%a0
        lsr.w   #1,%d5
        bcc.s   8f
        moveq   #0,%d6
        move.w  (%a0),%d6
        andi.w  #0x7FFF,%d6
        add.l   %d6,%d6
        move.w  (%a3,%d6.l),(%a2)
8:      addq.l  #2,%a2
        tst.w   %d5
        bne.s   7b
        lea     SPLIT_BUFT,%a2
        .endif
9:      rts
5:      lea     PAL_SHADOW+0x202,%a0        | 15 colours of sprite line d6/2 -> (a1)
        lsl.w   #4,%d6
        adda.w  %d6,%a0
        moveq   #14,%d7
6:      moveq   #0,%d6
        move.w  (%a0)+,%d6
        andi.w  #0x7FFF,%d6
        add.l   %d6,%d6
        move.w  (%a3,%d6.l),(%a1)+
        dbf     %d7,6b
        rts

| ---------------------------------------------------------------------------
|  HInt (IRQ4): writes the lower palette of the split line in the horizontal
|  blanks of 4 consecutive lines (4+4+4+3 colours), so no CRAM write lands in
|  the visible part of a line.  Only when the arcade main loop is idle and not
|  inside a VDP sequence (same rule as the VBlank code); otherwise counted as a
|  miss and the lower band keeps the upper palette for that frame.
| ---------------------------------------------------------------------------
HInt:
        cmpi.w  #2,HINT_ARM
        beq.s   1f
        cmpi.w  #3,HINT_ARM
        beq.s   10f
        tst.w   HINT_ARM
        bne.s   0f
        tst.b   PAUSED                      | v0.05 pause: the arcade IRQ4 (timer 0xE030) stops too
        bne.s   0f
        jmp     ORIG_IRQ4                   | not ours (arcade path 0x31A8 enables IE1)
0:      rte
10:     move.l  %d0,-(%sp)                  | poll mode (late arm)
        moveq   #0,%d0
        move.b  0xC00008,%d0
        .if HINT_STALE
        cmpi.w  #0xE0,%d0                   | v0.07: left pending by the previous frame, see below
        bcc.s   12f
        .endif
        addi.w  #11,%d0                     | the next H-int (9 lines on) still in time?
        cmp.w   SPLIT_LINE,%d0
        bcs.s   12f
11:     moveq   #0,%d0                      | this is the last one before the line: wait
        move.b  0xC00008,%d0
        addq.w  #2,%d0
        cmp.w   SPLIT_LINE,%d0
        bcs.s   11b
        move.l  (%sp)+,%d0
        bra.s   1f
12:     move.l  (%sp)+,%d0
        rte
1:      PSTART 6
        movem.l %d0-%d2/%a0-%a2,-(%sp)
        .if HINT_STALE
        | v0.07: when a VBlank handler lasts longer than a frame (lag frame), the H-int of that frame
        | stays pending and is taken right after the handler, with the split of the new frame already
        | armed: at any line, even inside the VBlank.  Writing then showed the lower palette in the whole
        | screen.  Too early for the switch line (reg 10 fires at SPLIT_LINE-1): ignore it, stay armed.
        moveq   #0,%d0
        move.b  0xC00008,%d0
        move.b  %d0,PROF_H0
        cmpi.w  #0xE0,%d0
        bcc.s   7f
        addq.w  #3,%d0
        cmp.w   SPLIT_LINE,%d0
        bcc.s   6f
7:      addq.l  #1,SPLIT_STALE
        movem.l (%sp)+,%d0-%d2/%a0-%a2
        PEND 6
        rte
6:
        .else
        move.b  0xC00008,PROF_H0
        .endif
        move.w  #1,HINT_ARM
        tst.b   0xFFFFE082                  | game marks its VDP sequences with E082
        bne.w   8f
        move.l  26(%sp),%d0                 | interrupted PC (6 regs saved + SR)
        bsr.w   PcFree
        beq.w   8f
        .if HDIAG == 3
        bra.w   8f                          | v0.06 test only: H-int armed but writes nothing
        .endif
        lea     VDP_CTRL,%a1
        lea     VDP_DATA,%a2
        .if ALLOC_MODE >= 5
        tst.b   SPLIT2
        beq.w   5f
        lea     S2_LOW+24,%a0               | v0.07 double split: v's palette first (colours 13-15 are the
        move.l  S2_CMD,%d0                  | ones of its top rows), same 4 colours per blank
        addi.l  #24<<16,%d0
        HGRP 3,0
        lea     S2_LOW,%a0
        move.l  S2_CMD,%d0
        HGRP 4,0
        HGRP 4,0
        HGRP 4,0
5:
        .endif
        movea.l HINT_PTR,%a0
        move.l  HINT_CMD,%d0
        .if HDIAG == 2
        move.l  #0xC0000000,(%a1)           | v0.06 diagnostic D: backdrop magenta and display
        move.w  #0x0E0E,(%a2)               | off while we write: a magenta band across the
        move.w  #0x8124,(%a1)               | screen on the lines of the H-int writes
        .endif
        .if HDIAG == 1
        | v0.06 diagnostic C: only the changed colours, 2 per horizontal blank (each needs
        | its own CRAM address: 2 x (move.l + move.w) = 64 cycles, like a group of 4)
        lea     HSP_LIST,%a0
        move.w  HSP_N,%d1
        beq.s   47f
        subq.w  #1,%d1
43:     move.w  #400,%d2
44:     btst    #2,1(%a1)
        dbne    %d2,44b
        moveq   #1,%d0
45:     move.l  (%a0)+,(%a1)
        move.w  (%a0)+,(%a2)
        subq.w  #1,%d1
        bmi.s   47f
        dbf     %d0,45b
        move.w  #400,%d2
46:     btst    #2,1(%a1)
        dbeq    %d2,46b
        bra.s   43b
47:
        .else
        | v0.04: HGROUP colours per horizontal blank (v0.03: 4+4+4+3 = 4 lines)
        .if HGROUP == 4
        HGRP 4,0
        HGRP 4,0
        HGRP 4,0
        HGRP 3,1
        .elseif HGROUP == 5
        HGRP 5,0
        HGRP 5,0
        HGRP 5,1
        .elseif HGROUP == 6
        HGRP 6,0
        HGRP 6,0
        HGRP 3,1
        .elseif HGROUP == 8
        HGRP 8,0
        HGRP 7,1
        .else
        HGRP 8,0
        HGRP 7,1
        .endif
        .endif
        .if HDIAG == 2
        move.w  #0x8164,(%a1)               | diagnostic D: display on (game value outside DMA)
        move.l  #0xC0000000,(%a1)           | backdrop back
        move.w  BACKDROP,(%a2)
        .endif
        move.w  #0x8AFF,(%a1)               | no more H-ints this frame
        addq.l  #1,SPLIT_OK
        bra.s   9f
8:      addq.l  #1,SPLIT_MISS
9:      moveq   #0,%d0
        move.b  0xC00008,%d0
        sub.b   PROF_H0,%d0
        add.l   %d0,PROF_HLINES
        movem.l (%sp)+,%d0-%d2/%a0-%a2
        PEND 6
        .if HDIAG == 5
        jmp     ORIG_IRQ4                   | v0.06 test only: the arcade IRQ4 tick as well
        .endif
        rte
        .endif

| PcFree: d0 = PC interrupted in the arcade code (with E082 = 0).  Z = 0 when the
| VDP address/code registers are free.  Found by tapping every VDP port access
| made outside interrupts over a full game (docs/test/v0.03/vdp_mainloop.txt):
| with E082 = 0 only the address helpers 30A2-3101 (their callers then write
| data) and the VSRAM clear 3624-3655 leave an address set up.
PcFree:
        cmpi.l  #0x30A2,%d0
        bcs.s   1f
        cmpi.l  #0x3102,%d0
        bcs.s   2f
        cmpi.l  #0x3624,%d0
        bcs.s   1f
        cmpi.l  #0x3656,%d0
        bcs.s   2f
1:      moveq   #1,%d0
        rts
2:      moveq   #0,%d0
        rts

SprColours:                                 | a0 = colours 1..15 of sprite line d5/2
        move.w  %d5,%d0
        lsl.w   #4,%d0
        addi.w  #0x202,%d0
        lea     PAL_SHADOW,%a0
        adda.w  %d0,%a0
        rts
        .endif

        .if ALLOC_SPLIT == 0
HInt:   jmp     0x5CC                       | no palette split: arcade IRQ4 handler
        .endif

| IdleProf (PROFILE builds only, patched over "neg.w d1; bsr.w 0x402A" at 0x3E1C):
| d1 = -(1 + idle iterations of the frame wait loop 0x3E16, 18 cycles each).
IdleProf:
        neg.w   %d1
        move.w  %d1,IDLE_LAST
        move.l  %d0,-(%sp)
        moveq   #0,%d0
        move.w  %d1,%d0
        add.l   %d0,IDLE_SUM
        addq.l  #1,IDLE_N
        move.l  (%sp)+,%d0
        jmp     0x402A                      | returns to 0x3E22


| d0 = sum over 15 colours of |dR|+|dG|+|dB| (4-bit channels). a0,a1 = colour 1 ptrs
PalDistance:                                | a0, a1 = 15 colours -> d0 = sum |dR|+|dG|+|dB|
        movem.l %d1-%d6/%a2-%a3,-(%sp)      | (v0.04: table lookups, 2-3x faster)
        lea     DIST_RG+0x8000,%a2          | [lo(c1)<<8 | lo(c2)] = |dR|+|dG|
        lea     DIST_B+0x8000,%a3           | [hi(c1)<<8 | hi(c2)] = |dB|
        moveq   #0,%d0
        moveq   #0,%d6
        moveq   #14,%d1
1:      move.w  (%a0)+,%d2
        move.w  (%a1)+,%d3
        cmp.w   %d2,%d3
        beq.s   2f
        move.b  %d2,-(%sp)                  | byte push: lands in the high byte
        move.w  (%sp)+,%d5
        move.b  %d3,%d5
        move.b  (%a2,%d5.w),%d6
        add.w   %d6,%d0
        move.w  %d2,%d5
        move.w  %d3,-(%sp)
        move.b  (%sp)+,%d5                  | high byte of c2
        move.b  (%a3,%d5.w),%d6
        add.w   %d6,%d0
2:      dbf     %d1,1b
        movem.l (%sp)+,%d1-%d6/%a2-%a3
        rts

| CachedDist: d0, d1 = PAL_SHADOW offsets of two source lines (bg m*32, sprite
| 0x200+s*32) -> d0 = PalDistance, from DCACHE when both lines are unchanged.
| Keeps every other register.
CachedDist:
        movem.l %d1-%d2/%a0-%a1,-(%sp)
        bsr.s   1f                          | d2 = source index of d0
        exg     %d0,%d1
        exg     %d2,%d1                     | d1 = index A, d0 = offset B
        move.w  %d0,-(%sp)
        bsr.s   1f                          | d2 = index B
        move.w  %d1,%d0
        lsl.w   #3,%d0
        add.w   %d2,%d0
        add.w   %d0,%d0                     | (A*8+B)*2
        lea     DCACHE,%a0
        move.w  (%a0,%d0.w),%d0
        bmi.s   2f
        addq.l  #2,%sp
        movem.l (%sp)+,%d1-%d2/%a0-%a1
        rts
2:      move.w  (%sp)+,%d0                  | offset B
        lea     PAL_SHADOW+2,%a1
        adda.w  %d0,%a1
        lsl.w   #3,%d1                      | keep index A*8 in d1, B in d2
        movem.w %d1-%d2,-(%sp)
        move.w  %d1,%d0
        lsr.w   #3,%d0                      | A -> offset A
        bsr.s   3f
        lea     PAL_SHADOW+2,%a0
        adda.w  %d0,%a0
        bsr.w   PalDistance
        movem.w (%sp)+,%d1-%d2
        lea     DCACHE,%a0
        add.w   %d2,%d1
        add.w   %d1,%d1
        move.w  %d0,(%a0,%d1.w)             | D[A][B]
        lsr.w   #1,%d1
        move.w  %d1,%d2
        andi.w  #7,%d1                      | B
        lsr.w   #3,%d2                      | A
        lsl.w   #3,%d1
        add.w   %d2,%d1
        add.w   %d1,%d1
        move.w  %d0,(%a0,%d1.w)             | D[B][A]
        movem.l (%sp)+,%d1-%d2/%a0-%a1
        rts
1:      move.w  %d0,%d2                     | offset -> index (0-3 bg, 4-7 sprite)
        lsr.w   #5,%d2
        andi.w  #3,%d2
        btst    #9,%d0
        beq.s   4f
        addq.w  #4,%d2
4:      rts
3:      move.w  %d0,%d2                     | index -> offset
        andi.w  #3,%d0
        lsl.w   #5,%d0
        btst    #2,%d2
        beq.s   5f
        addi.w  #0x200,%d0
5:      rts

| LineSums: compare the 15 colours of the 8 source lines with the copy kept
| when their distances were cached (LCOPY); a changed line gets the new copy
| and loses its cached distances (row and column of DCACHE set to -1).
LineSums:
        movem.l %d0-%d4/%a0-%a2,-(%sp)
        lea     LCOPY,%a1
        lea     DCACHE,%a2
        moveq   #0,%d4                      | index
1:      move.w  %d4,%d0
        andi.w  #3,%d0
        lsl.w   #5,%d0
        btst    #2,%d4
        beq.s   2f
        addi.w  #0x200,%d0
2:      lea     PAL_SHADOW+2,%a0
        adda.w  %d0,%a0
        movem.l %a0-%a1,-(%sp)
        moveq   #6,%d1
3:      cmpm.l  (%a0)+,(%a1)+
        dbne    %d1,3b
        bne.s   4f
        cmpm.w  (%a0)+,(%a1)+
4:      movem.l (%sp)+,%a0-%a1
        beq.s   6f
        movem.l (%a0),%d0-%d3               | changed: new copy (30 bytes)
        movem.l %d0-%d3,(%a1)
        movem.l 16(%a0),%d0-%d2
        movem.l %d0-%d2,16(%a1)
        move.w  28(%a0),28(%a1)
        moveq   #-1,%d0
        move.w  %d4,%d1                     | row d4
        lsl.w   #4,%d1
        lea     (%a2,%d1.w),%a0
        move.l  %d0,(%a0)+
        move.l  %d0,(%a0)+
        move.l  %d0,(%a0)+
        move.l  %d0,(%a0)+
        move.w  %d4,%d1                     | column d4
        add.w   %d1,%d1
        moveq   #7,%d3
5:      move.w  %d0,(%a2,%d1.w)
        addi.w  #16,%d1
        dbf     %d3,5b
6:      lea     32(%a1),%a1
        addq.w  #1,%d4
        cmpi.w  #8,%d4
        blt.s   1b
        movem.l (%sp)+,%d0-%d4/%a0-%a2
        rts

| ---------------------------------------------------------------------------
|  ObjOut (v0.03): replaces the piece loop 0x38E4-0x38F9 of the arcade sprite
|  list writer (VBlank, 0x38A2), entered by JMP with the arcade registers:
|  a3 = pieces of the object, d4 = pieces-1, d0 = SAT link, d5 = SAT slots
|  left, a5 = VDP data port.  Per piece it writes Y, size|link, attribute with
|  the palette field remapped through SPR_MAP, X, and counts the cells of the
|  C-2 sprite line (SPR_CNT); with the palette split it also keeps the top and
|  bottom screen edge per line (SPR_YACC).  Exits like the original loop:
|  JMP 0x3906 when the 80 SAT slots are used up, else JMP 0x38FA.
|  v0.03 first used a JSR per piece with on-screen tests: on Genesis Plus GX
|  (accurate 68000 timing) that cost ~60 lag frames over a game; this loop
|  keeps the per-piece work close to v0.02.  d1-d3/a0 are free (the arcade
|  loop does not use them); a1/a6 are saved.
| ---------------------------------------------------------------------------
| ---------------------------------------------------------------------------
|  v1.0.1: a VBlank can come while the main loop is still building the sprite lists of the next frame
|  (after a lag frame it does not wait, 0x3E12, and 0xFF8001 is still set).  The arcade writer has no
|  protection: with 0 pieces counted yet, d5 wraps to 65535 and it writes over the whole VRAM for
|  seconds.  The arcade never gets there; the port, with more lag, did at the end of the last boss.
|   - 0 pieces counted: put the list back and leave the SAT as it was; the next VBlank draws it;
|   - object with 0 pieces (already removed): skipped instead of 65536 pieces;
|   - SAT full: empty the remaining lists.  They were never emptied again (the count of each frame only
|     covers its own pieces), stayed at 15 entries and pushed new objects into the lists above.
|  In the normal path only the test of the counter runs before the arcade DMA; the lists are emptied in
|  VInt_Post, still inside the interrupt.
| ---------------------------------------------------------------------------
        .macro  OBJGUARD
        tst.w   %d5
        bne.s   1f
        addq.w  #1,%d6
        move.w  %d6,(%a1)                   | count cleared at 0x38D4
        jmp     0x390E                      | rts of 0x38A2, nothing written
1:
        .endm

ObjSatFull:                                 | a1 = list in use
        move.w  %a1,SAT_END
        jmp     0x3906

        .if OBJ_FAST
| ---------------------------------------------------------------------------
|  ObjOut, v0.07 version (OBJ_FAST=1).  Same VDP writes, SPR_CNT and SPR_YACC as the v0.03 loop below
|  (OBJ_FAST=0), checked with tools/objout_fuzz.py; the time matters because the arcade VBlank handler
|  starts its DMA queue after the sprite list: every line spent here is a line of DMA pushed out of the
|  VBlank, where it runs ~10 times slower (lag frames, lost H-int splits).
|   - the whole object chain (d6 = objects-1, a2 = pointers) runs here, not one JMP per object;
|   - SAT slots left and pieces of the object are merged into one loop counter;
|   - count and edges of the current palette stay in registers (flushed when the palette changes);
|   - size -> cells / height by one lookup in OBJ_SZ, no shifts.
|  Registers: d0 link (high word: objects left), d1 Y:size|link, d3 attribute, d4 pieces-1 (high word:
|  SAT slots left), d6 palette bits, d7 cells, a0 OBJ_SZ, a1 attribute delta, a4/a6 top/bottom edge.
| ---------------------------------------------------------------------------
        .macro  OBJPAL edges                | d6 = old palette bits, d5 = new ones -> state of the new one
        rol.w   #4,%d6                      | pal*2
        lea     SPR_CNT,%a1
        move.w  %d7,(%a1,%d6.w)
        .if \edges
        lea     SPR_YACC,%a1
        move.w  %a4,(%a1,%d6.w)
        move.w  %a6,8(%a1,%d6.w)
        .endif
        move.w  %d5,%d6
        rol.w   #4,%d6
        .if \edges
        movea.w (%a1,%d6.w),%a4
        movea.w 8(%a1,%d6.w),%a6
        lea     SPR_CNT,%a1
        .endif
        move.w  (%a1,%d6.w),%d7
        move.w  0x20(%a1,%d6.w),%d2         | SPR_MAP: MD line << 13
        sub.w   %d5,%d2
        movea.w %d2,%a1                     | attribute + a1 = attribute with the MD line
        move.w  %d5,%d6
        .endm
        .macro  OBJLOOP edges
        lea     SPR_CNT,%a1                 | start with palette 0
        moveq   #0,%d6
        move.w  (%a1),%d7
        .if \edges
        movea.w SPR_YACC,%a4
        movea.w SPR_YACC+8,%a6
        .endif
        movea.w 0x20(%a1),%a1
10\@:   subq.w  #1,%d5                      | pieces = min(d4+1, SAT slots left)
        cmp.w   %d4,%d5
        bcc.s   11\@f
        tst.w   %d4
        bmi.w   13\@f                       | object without pieces (d4 = -1)
        move.w  %d5,%d4
11\@:   sub.w   %d4,%d5                     | slots left after this object
        swap    %d4
        move.w  %d5,%d4
        swap    %d4
1\@:    move.l  (%a3)+,%d1                  | Y : size
        or.w    %d0,%d1
        move.l  %d1,(%a5)                   | Y, size | link
        move.w  (%a3)+,%d3                  | attribute: pri pal(2) vf hf tile(11)
        move.w  %d3,%d5
        andi.w  #0x6000,%d5
        cmp.w   %d6,%d5
        bne.w   5\@f
2\@:    add.w   %a1,%d3
        move.w  %d3,(%a5)
        move.w  (%a3)+,(%a5)                | X
        moveq   #0,%d5
        move.b  (%a0,%d1.w),%d5             | cells
        .if \edges
        moveq   #0,%d2
        move.b  96(%a0,%d1.w),%d2           | height
        swap    %d1                         | Y
        cmpi.w  #128+224,%d1                | below the screen / parked: not counted
        bcc.s   4\@f
        add.w   %d1,%d2                     | bottom edge
        cmpi.w  #128,%d2
        bls.s   4\@f                        | above the screen
        add.w   %d5,%d7
        cmp.w   %a4,%d1
        bcc.s   3\@f
        movea.w %d1,%a4
3\@:    cmp.w   %a6,%d2
        bls.s   4\@f
        movea.w %d2,%a6
        .else
        swap    %d1
        subi.w  #128,%d1
        cmpi.w  #224,%d1
        bcc.s   6\@f                        | top edge off the screen: full test
        add.w   %d5,%d7
        .endif
4\@:    addq.w  #1,%d0
        dbf     %d4,1\@b
        swap    %d4
        move.w  %d4,%d5                     | SAT slots left
        beq.s   8\@f                        | SAT full
12\@:   swap    %d0
        subq.w  #1,%d0
        bcs.s   7\@f                        | end of the chain
        swap    %d0
        movea.w (%a2)+,%a3                  | next object
        move.w  40(%a3),%d4
        subq.w  #1,%d4
        movea.w 38(%a3),%a3
        bra.w   10\@b
5\@:    OBJPAL  \edges
        bra.w   2\@b
        .if \edges == 0
6\@:    addi.w  #128,%d1
        cmpi.w  #128,%d1
        bcc.s   4\@b                        | below
        swap    %d1
        moveq   #0,%d2
        move.b  96(%a0,%d1.w),%d2
        swap    %d1
        add.w   %d1,%d2
        cmpi.w  #128,%d2
        bls.s   4\@b                        | above
        add.w   %d5,%d7
        bra.s   4\@b
        .endif
13\@:   addq.w  #1,%d5
        move.w  %d5,%d4                     | the exit takes the slots left from d4
        bra.s   12\@b
7\@:    lea     0x38FE,%a0                  | chain done: next priority list
        bra.s   9\@f
8\@:    swap    %d0
        lea     ObjSatFull(%pc),%a0         | SAT full
9\@:    moveq   #0,%d5                      | flush the current palette
        OBJPAL  \edges
        clr.w   %d0                         | link back to the low word, high word 0 as before
        swap    %d0
        move.w  %d4,%d5                     | SAT slots left, for the next list
        .endm

ObjOut:
        OBJGUARD
        PSTART 8
        movem.l %d7/%a1/%a4/%a6,-(%sp)
        swap    %d0                         | objects left -> high word
        move.w  %d6,%d0
        swap    %d0
        lea     OBJ_SZ,%a0
        .if ALLOC_SPLIT
        .if EXPERIMENT != 8                 | 8 (test only): note the chains in every frame
        tst.b   Y_ON                        | v0.04: edges only when the palettes do not
        beq.w   ObjFastNoY                  | fit in 4 lines, every Y_EVERY VBlanks
        .endif
        .if EDGE_LATE
        move.w  ECH_N,%d1                   | only note the chain: EdgePass measures it after the DMA
        bne.s   1f
        move.w  %d5,ECH_SLOTS
1:      lea     ECH_BUF,%a1
        adda.w  %d1,%a1
        move.w  %a2,(%a1)+                  | next object pointer (this object is the one before)
        move.w  %d6,(%a1)                   | objects - 1
        addq.w  #4,ECH_N
        .else
        OBJLOOP 1
        bra.w   ObjFastEnd
        .endif
        .endif
ObjFastNoY:
        OBJLOOP 0
ObjFastEnd:
        movem.l (%sp)+,%d7/%a1/%a4/%a6
        PEND 8
        jmp     (%a0)
        .if ALLOC_SPLIT && EDGE_LATE
| ---------------------------------------------------------------------------
|  EdgePass (v0.07): top and bottom edge per C-2 sprite line of the chains noted by ObjOut in this
|  VBlank -> SPR_YLO/SPR_YHI.  Same values as the OBJLOOP 1 version (tools/objout_fuzz.py).
|  Called from VInt_Post, when the arcade DMA is over.  Uses d0-d7/a0-a4/a6 (saves a6).
| ---------------------------------------------------------------------------
EdgePass:
        move.l  %a6,-(%sp)
        moveq   #-1,%d0
        lea     SPR_YLO,%a1
        move.l  %d0,(%a1)+
        move.l  %d0,(%a1)+
        clr.l   (%a1)+
        clr.l   (%a1)
        lea     OBJ_SZ+96,%a0
        lea     ECH_BUF,%a2
        move.w  ECH_SLOTS,%d5
        moveq   #0,%d6                      | palette bits
        movea.w %d0,%a4                     | top
        suba.l  %a6,%a6                     | bottom
        move.w  #0x6000,%d7
1:      subq.w  #4,ECH_N
        bcs.w   8f
        movea.w (%a2)+,%a1
        subq.l  #2,%a1
        move.w  (%a2)+,%d0                  | objects - 1
2:      movea.w (%a1)+,%a3
        move.w  40(%a3),%d4
        subq.w  #1,%d4
        movea.w 38(%a3),%a3
        subq.w  #1,%d5
        cmp.w   %d4,%d5
        bcc.s   3f
        tst.w   %d4
        bmi.s   62f                         | object without pieces: skipped, as ObjOut does
        move.w  %d5,%d4
3:      sub.w   %d4,%d5
4:      move.l  (%a3)+,%d1                  | Y.size
        move.w  (%a3),%d2                   | attribute
        addq.l  #4,%a3
        and.w   %d7,%d2
        cmp.w   %d6,%d2
        bne.s   7f
5:      moveq   #0,%d3
        move.b  (%a0,%d1.w),%d3             | height
        swap    %d1
        add.w   %d1,%d3                     | bottom
        cmp.w   %a4,%d1
        bcs.s   51f                         | most pieces are inside the edges found so far; a parked or
        cmp.w   %a6,%d3                     | off-screen piece never is, so only these two paths check it
        bhi.s   52f
6:      dbf     %d4,4b
        tst.w   %d5
        beq.s   8f                          | SAT full
61:     dbf     %d0,2b
        bra.s   1b
62:     addq.w  #1,%d5
        bra.s   61b
51:     cmpi.w  #128,%d3
        bls.s   6b
        cmpi.w  #128+224,%d1
        bcc.s   6b
        movea.w %d1,%a4
        cmp.w   %a6,%d3
        bls.s   6b
        movea.w %d3,%a6
        bra.s   6b
52:     cmpi.w  #128+224,%d1
        bcc.s   6b
        cmpi.w  #128,%d3
        bls.s   6b
        movea.w %d3,%a6
        bra.s   6b
7:      move.l  %a1,-(%sp)                  | other palette: swap the edges in registers
        lea     SPR_YLO,%a1
        rol.w   #4,%d6
        move.w  %a4,(%a1,%d6.w)
        move.w  %a6,8(%a1,%d6.w)
        move.w  %d2,%d6
        rol.w   #4,%d2
        movea.w (%a1,%d2.w),%a4
        movea.w 8(%a1,%d2.w),%a6
        movea.l (%sp)+,%a1
        bra.s   5b
8:      lea     SPR_YLO,%a1
        rol.w   #4,%d6
        move.w  %a4,(%a1,%d6.w)
        move.w  %a6,8(%a1,%d6.w)
        clr.w   ECH_N
        movea.l (%sp)+,%a6
        rts
        .endif
        .else
ObjOut:
        OBJGUARD
        PSTART 8
        movem.l %a1/%a6,-(%sp)
        lea     SPR_CNT,%a6                 | +0 SPR_CNT, +0x20 SPR_MAP
        .if ALLOC_SPLIT
        .if (EXPERIMENT == 2) || (EXPERIMENT == 4)
        bra.w   ObjOutNoY                   | test only: no Y edges
        .endif
        tst.b   Y_ON                        | v0.04: edges only when the palettes do not
        beq.w   ObjOutNoY                   | fit in 4 lines, every Y_EVERY VBlanks
        lea     SPR_YACC,%a0                | +0 top, +8 bottom
        .endif
1:      move.w  (%a3)+,%d2                  | Y
        move.w  %d2,(%a5)
        move.w  (%a3)+,%d1                  | size
        or.w    %d0,%d1
        move.w  %d1,(%a5)                   | size | link
        lsr.w   #7,%d1
        andi.w  #0x1E,%d1                   | size nibble * 2
        move.w  (%a3)+,%d3                  | attribute: pri pal(2) vf hf tile(11)
        movea.w %d3,%a1
        rol.w   #4,%d3
        andi.w  #6,%d3                      | pal*2
        exg     %d3,%a1                     | a1 = pal*2, d3 = attribute
        andi.w  #0x9FFF,%d3
        or.w    0x20(%a6,%a1.w),%d3         | SPR_MAP
        move.w  %d3,(%a5)
        move.w  (%a3)+,(%a5)                | X
        cmpi.w  #128+224,%d2                | below the screen / parked: not counted
        bcc.s   8f
        move.w  SZ_H(%pc,%d1.w),%d3
        add.w   %d2,%d3                     | bottom edge
        cmpi.w  #128,%d3
        bls.s   8f                          | above the screen
        move.w  SZ_C(%pc,%d1.w),%d1
        add.w   %d1,(%a6,%a1.w)             | SPR_CNT
        .if ALLOC_SPLIT
        cmp.w   (%a0,%a1.w),%d2
        bcc.s   2f
        move.w  %d2,(%a0,%a1.w)
2:      cmp.w   8(%a0,%a1.w),%d3
        bls.s   8f
        move.w  %d3,8(%a0,%a1.w)
        .endif
8:      addq.w  #1,%d0
        subq.w  #1,%d5
        beq.s   9f
        dbf     %d4,1b
        movem.l (%sp)+,%a1/%a6
        PEND 8
        jmp     0x38FA                      | next object
9:      movem.l (%sp)+,%a1/%a6
        PEND 8
        bra.w   ObjSatFull                  | SAT full
SZ_H:                                       | by size nibble (wwhh): height px, cells
        .word   8,16,24,32, 8,16,24,32, 8,16,24,32, 8,16,24,32
SZ_C:
        .word   1,2,3,4, 2,4,6,8, 3,6,9,12, 4,8,12,16
        .if ALLOC_SPLIT
ObjOutNoY:                                  | same loop without the Y edges
        lea     SZ_H(%pc),%a0
1:      move.w  (%a3)+,%d2
        move.w  %d2,(%a5)
        move.w  (%a3)+,%d1
        or.w    %d0,%d1
        move.w  %d1,(%a5)
        lsr.w   #7,%d1
        andi.w  #0x1E,%d1
        move.w  (%a3)+,%d3
        movea.w %d3,%a1
        rol.w   #4,%d3
        andi.w  #6,%d3
        exg     %d3,%a1
        andi.w  #0x9FFF,%d3
        or.w    0x20(%a6,%a1.w),%d3
        move.w  %d3,(%a5)
        move.w  (%a3)+,(%a5)
        cmpi.w  #128+224,%d2
        bcc.s   8f
        move.w  (%a0,%d1.w),%d3
        add.w   %d2,%d3
        cmpi.w  #128,%d3
        bls.s   8f
        move.w  SZ_C-SZ_H(%a0,%d1.w),%d1
        add.w   %d1,(%a6,%a1.w)
8:      addq.w  #1,%d0
        subq.w  #1,%d5
        beq.s   9f
        dbf     %d4,1b
        movem.l (%sp)+,%a1/%a6
        PEND 8
        jmp     0x38FA
9:      movem.l (%sp)+,%a1/%a6
        PEND 8
        bra.w   ObjSatFull
        .endif
        .endif                              | OBJ_FAST


| ---------------------------------------------------------------------------
|  ScanBG: incremental scan of planes A (base from 0xFFE086) and B (0xFFE088),
|  64x32 cells each, 128 cells per frame (full pass = 32 frames).  Counts the
|  palette line of every non-empty cell (tile index != 0) -> BG_USE.
| ---------------------------------------------------------------------------
ScanBG:
        move.w  SCAN_POS,%d0                | 0..4095
        move.w  0xFFFFE086,%d1              | plane A base
        cmpi.w  #2048,%d0
        blt.s   1f
        move.w  0xFFFFE088,%d1              | plane B base
1:      move.w  %d0,%d2
        andi.w  #2047,%d2
        add.w   %d2,%d2
        add.w   %d2,%d1                     | VRAM address
        moveq   #0,%d2
        move.w  %d1,%d2
        andi.w  #0x3FFF,%d2
        swap    %d2
        move.w  %d1,%d3
        rol.w   #2,%d3
        andi.w  #3,%d3
        move.w  %d3,%d2                     | VRAM read command
        move.l  %d2,VDP_CTRL
        lea     VDP_DATA,%a0
        lea     BG_ACC,%a1
        .if OBJ_FAST
        | v0.07: the count of the current palette stays in d5 and is added to BG_ACC only when the
        | palette changes; loop unrolled x4 (78 -> 48 cycles per cell, same totals)
        move.w  #0x07FF,%d4
        move.w  #0x6000,%d7
        moveq   #0,%d6                      | current palette bits
        moveq   #0,%d5                      | its cells
        moveq   #31,%d2
2:      .rept   4
        move.w  (%a0),%d1
        move.w  %d1,%d3
        and.w   %d4,%d3
        beq.s   3f                          | tile 0 = empty
        and.w   %d7,%d1
        cmp.w   %d6,%d1
        beq.s   1f
        rol.w   #4,%d6
        add.w   %d5,(%a1,%d6.w)
        moveq   #0,%d5
        move.w  %d1,%d6
1:      addq.w  #1,%d5
3:
        .endr
        dbf     %d2,2b
        rol.w   #4,%d6
        add.w   %d5,(%a1,%d6.w)
        .else
        moveq   #127,%d4
2:      move.w  (%a0),%d1
        move.w  %d1,%d3
        andi.w  #0x07FF,%d3
        beq.s   3f
        rol.w   #4,%d1
        andi.w  #6,%d1
        addq.w  #1,(%a1,%d1.w)
3:      dbf     %d4,2b
        .endif
        addi.w  #128,%d0
        andi.w  #4095,%d0
        move.w  %d0,SCAN_POS
        bne.s   4f
        move.l  BG_ACC,BG_USE               | full pass done
        move.l  BG_ACC+4,BG_USE+4
        clr.l   BG_ACC
        clr.l   BG_ACC+4
4:      rts

| ---------------------------------------------------------------------------
|  YM3438 -> YM2612 (68000 owns the Z80 bus permanently)
|  in: d0.b = register, d1.b = data.   Replaces 0x012C1A / 0x012C3A.
| ---------------------------------------------------------------------------
YM_Write0:                                  | d0 = register, d1 = data (part I)
        .if EXPERIMENT == 6
        rts                                 | test only: no FM music (voice measurements)
        .endif
        .if PROFILE
        addq.l  #1,YM_CNT
        .endif
        cmpi.b  #0x2B,%d0                   | DAC enable belongs to the Z80 sample player
        beq.w   9f
        .if DUCK_TL
        cmpi.b  #0x40,%d0                   | fast path (v0.04): only TL 0x40-0x4F and
        bcs.w   YMRaw0                      | algorithm 0xB0-0xB2 go through the filter
        cmpi.b  #0x50,%d0
        bcs.s   1f
        cmpi.b  #0xB0,%d0
        bcs.w   YMRaw0
        cmpi.b  #0xB3,%d0
        bcc.w   YMRaw0
1:      movem.l %d1/%a0,-(%sp)
        lea     DUCK_SH,%a0                 | part I shadow
        bsr.w   DuckFilter                  | d1 = attenuated TL for carriers
        bsr.w   YMRaw0
        movem.l (%sp)+,%d1/%a0
        tst.b   %d1
        rts
        .else
        bra.s   YMRaw0                      | v0.04.1: DUCK_TL=0 build wrote nothing to part I
        .endif
9:      rts
YM_Write1:                                  | part II
        .if EXPERIMENT == 6
        rts
        .endif
        .if PROFILE
        addq.l  #1,YM_CNT
        .endif
        .if DUCK_TL
        cmpi.b  #0x40,%d0
        bcs.w   YMRaw1
        cmpi.b  #0x50,%d0
        bcs.s   1f
        cmpi.b  #0xB0,%d0
        bcs.w   YMRaw1
        cmpi.b  #0xB3,%d0
        bcc.w   YMRaw1
1:      movem.l %d1/%a0,-(%sp)
        lea     DUCK_SH+0x20,%a0            | part II shadow
        bsr.w   DuckFilter
        bsr.w   YMRaw1
        movem.l (%sp)+,%d1/%a0
        tst.b   %d1
        rts
        .else
        bra.w   YMRaw1
        .endif

        .if YMQ
| ---------------------------------------------------------------------------
|  v0.05 YM queue.  YMRaw0/1 store the write in YMQ_BUF (68000 RAM, no bus
|  access); YMFlush (every VBlank, or when the buffer is full) copies the
|  writes into the Z80 ring (QBUF, 128 entries) with one bus grab, and the Z80
|  performs them between samples (z80_driver.s qwrite), each with a busy wait.
|  Real hardware (diag v0.04, Retroplayingbcn): every 68000 bus request costs the Z80
|  ~65 us, and ~9 per frame while a voice plays slowed the voices down.
| ---------------------------------------------------------------------------
YMRaw0: movem.l %d2/%a0,-(%sp)
        moveq   #0,%d2
        bra.s   YMQPut
YMRaw1: movem.l %d2/%a0,-(%sp)
        moveq   #2,%d2
YMQPut: move.w  %sr,-(%sp)
        .if PROFILE
        move.w  (%sp),-(%sp)
        andi.w  #0x0600,(%sp)
        cmpi.w  #0x0600,(%sp)+
        beq.s   0f
        addq.l  #1,0xFF0C34                 | profiling: YM writes with IRQ6 open (main loop)
0:
        .endif
        ori.w   #0x0700,%sr                 | the VBlank (DuckStep, YMFlush) also uses the buffer
1:      cmpi.w  #YMQ_MAX*4,YMQ_N
        bcs.s   2f
        bsr.w   YMFlush                     | full: hand what fits to the Z80 now
        bra.s   1b
2:      lea     YMQ_BUF,%a0
        adda.w  YMQ_N,%a0
        move.b  %d2,(%a0)+
        .if (EXPERIMENT == 8) || (EXPERIMENT == 9)
        move.b  #0x20,(%a0)+                | test only: queue load of the music, but to unused reg 0x20 (voice pitch with music)
        .else
        move.b  %d0,(%a0)+
        .endif
        move.b  %d1,(%a0)
        addq.w  #4,YMQ_N
        move.w  (%sp)+,%sr
        movem.l (%sp)+,%d2/%a0
        tst.b   %d1                         | flags as the original (move.b d1,...)
        rts

YMFlush:                                    | all registers kept
        movem.l %d0-%d3/%a0-%a1,-(%sp)
        move.w  YMQ_N,%d3
        beq.w   9f
        cmp.w   YMQ_PEAK,%d3
        bls.s   0f
        move.w  %d3,YMQ_PEAK                | test counter: largest batch (bytes)
0:      lsr.w   #2,%d3                      | writes waiting
        ZGRAB
        moveq   #0,%d0
        move.b  Z80_QW,%d0
        move.b  Z80_QR,%d2
        sub.b   %d0,%d2
        subq.b  #1,%d2
        andi.w  #127,%d2                    | free ring entries
        cmp.w   %d3,%d2
        bcs.s   1f
        move.w  %d3,%d2
1:      move.w  %d2,%d1                     | d1 = entries copied
        beq.s   5f
        lea     YMQ_BUF,%a0
        subq.w  #1,%d2
2:      move.w  %d0,%d3
        add.w   %d3,%d3
        add.w   %d3,%d3
        lea     Z80_QBUF,%a1
        adda.w  %d3,%a1
        move.b  (%a0)+,(%a1)+
        move.b  (%a0)+,(%a1)+
        move.b  (%a0)+,(%a1)
        addq.l  #1,%a0
        addq.b  #1,%d0
        andi.b  #127,%d0
        dbf     %d2,2b
        move.b  %d0,Z80_QW
5:      ZFREE
        move.w  YMQ_N,%d3
        add.w   %d1,%d1
        add.w   %d1,%d1                     | bytes copied
        sub.w   %d1,%d3
        move.w  %d3,YMQ_N
        beq.s   9f
        addq.l  #1,YMQ_LOST                 | ring full: move the rest down, try again later
        lea     YMQ_BUF,%a0
        lea     (%a0,%d1.w),%a1
        lsr.w   #1,%d3
        subq.w  #1,%d3
6:      move.w  (%a1)+,(%a0)+
        dbf     %d3,6b
9:      movem.l (%sp)+,%d0-%d3/%a0-%a1
        rts
        .else
YMRaw0:
        | v0.04.1: always take the Z80 bus.  v0.03/v0.04 skipped the request while
        | the Z80 was idle: fine in emulators, but on a real Mega Drive the
        | 68000 cannot reach the YM2612 without the bus (Retroplayingbcn, 2026-12-06: no
        | music on hardware in v0.03/v0.04, music fine in v0.02 which kept the bus).
        ZGRAB
2:      btst    #7,YM_A0
        bne.s   2b
        .if EXPERIMENT == 8
        move.b  #0x20,YM_A0
        .else
        move.b  %d0,YM_A0
        .endif
3:      btst    #7,YM_A0
        bne.s   3b
        move.b  %d1,YM_D0
4:      btst    #7,YM_A0                    | v0.04.1: let the write finish before the
        bne.s   4b                          | latch address write and before the Z80's next DAC write
        move.b  Z80_LATCH,YM_A0             | give the Z80 its DAC address back
        ZFREE
        tst.b   %d1                         | flags as the original (move.b d1,...)
9:      rts
5:      btst    #7,YM_A0
        bne.s   5b
        .if EXPERIMENT == 8
        move.b  #0x20,YM_A0
        .else
        move.b  %d0,YM_A0
        .endif
6:      btst    #7,YM_A0
        bne.s   6b
        move.b  %d1,YM_D0
        rts
YMRaw1:
        ZGRAB
2:      btst    #7,YM_A0
        bne.s   2b
        .if EXPERIMENT == 8
        move.b  #0x20,YM_A1
        .else
        move.b  %d0,YM_A1
        .endif
3:      btst    #7,YM_A0
        bne.s   3b
        move.b  %d1,YM_D1
4:      btst    #7,YM_A0                    | v0.04.1: let the write finish before the
        bne.s   4b                          | latch address write and before the Z80's next DAC write
        move.b  Z80_LATCH,YM_A0
        ZFREE
        tst.b   %d1
        rts
5:      btst    #7,YM_A0
        bne.s   5b
        .if EXPERIMENT == 8
        move.b  #0x20,YM_A1
        .else
        move.b  %d0,YM_A1
        .endif
6:      btst    #7,YM_A0
        bne.s   6b
        move.b  %d1,YM_D1
        rts
        .endif

        .if DUCK_TL
| ---------------------------------------------------------------------------
|  Voice ducking (v0.04).  While a voice plays, the music's FM carriers (the
|  operators that reach the output for the channel's algorithm) get DUCK_CUR
|  more total-level attenuation (0.75 dB per step); modulators keep their
|  levels, so the timbre is unchanged.  DUCK_CUR ramps one step per VBlank
|  towards DUCK_TL (voice playing) or 0, and every carrier is rewritten then.
|  Shadow per part (a0): +0..+15 TL of regs 0x40-0x4F, +16..+18 algorithm of
|  channels 0-2, +20 bit mask of TL registers seen.
| ---------------------------------------------------------------------------
DuckFilter:                                 | d0 = reg, d1 = data, a0 = part shadow
        cmpi.b  #0x40,%d0
        bcs.s   8f
        cmpi.b  #0x50,%d0
        bcs.s   1f
        cmpi.b  #0xB0,%d0
        bcs.s   8f
        cmpi.b  #0xB3,%d0
        bcc.s   8f
        movem.l %d0-%d2,-(%sp)              | algorithm register: new carrier mask
        andi.w  #3,%d0                      | channel
        andi.w  #7,%d1
        move.b  %d1,16(%a0,%d0.w)
        add.w   %d1,%d1
        move.w  CMTAB(%pc,%d1.w),%d1        | carrier bits of channel 0 (bit 4k = slot k)
        lsl.w   %d0,%d1
        move.w  #0x1111,%d2
        lsl.w   %d0,%d2
        not.w   %d2
        and.w   22(%a0),%d2                 | drop this channel's old carriers
        or.w    %d1,%d2
        move.w  %d2,22(%a0)
        movem.l (%sp)+,%d0-%d2
8:      rts
1:      movem.l %d0/%d2,-(%sp)              | TL register
        andi.w  #0x0F,%d0
        move.b  %d1,(%a0,%d0.w)             | the game's value
        move.w  20(%a0),%d2
        bset    %d0,%d2
        move.w  %d2,20(%a0)
        move.b  DUCK_CUR,%d2
        beq.s   7f
        move.w  22(%a0),%d2
        btst    %d0,%d2                     | carrier?
        beq.s   7f
        move.b  DUCK_CUR,%d2
        andi.w  #0x7F,%d1
        add.b   %d2,%d1
        cmpi.b  #0x7F,%d1
        bls.s   7f
        moveq   #0x7F,%d1
7:      movem.l (%sp)+,%d0/%d2
        rts
| per algorithm: carrier slots of channel 0 as register-index bits (index = 4 x slot +
| channel; slot k: 0 = S1, 1 = S3, 2 = S2, 3 = S4)
CMTAB:  .word   0x1000,0x1000,0x1000,0x1000,0x1100,0x1110,0x1110,0x1111

| DuckStep (VBlank, before the arcade sound driver runs): move DUCK_CUR DUCK_RATE
| steps towards its target and rewrite the carrier TLs seen so far (carrier mask
| +22, seen mask +20 of each part shadow).
DuckStep:
        moveq   #0,%d2
        tst.b   Z80_ACTIVE
        beq.s   1f
        moveq   #DUCK_TL,%d2
1:      move.b  DUCK_CUR,%d3
        cmp.b   %d2,%d3
        beq.s   9f
        bcs.s   2f
        subq.b  #DUCK_RATE,%d3              | release
        bcs.s   10f
        cmp.b   %d2,%d3
        bcc.s   3f
10:     move.b  %d2,%d3
        bra.s   3f
2:      addq.b  #DUCK_RATE,%d3              | attack
        cmp.b   %d2,%d3
        bls.s   3f
        move.b  %d2,%d3
3:      move.b  %d3,DUCK_CUR
        lea     DUCK_SH,%a0
        moveq   #0,%d4                      | part
4:      move.w  20(%a0),%d5
        and.w   22(%a0),%d5                 | carriers whose TL the game has written
        moveq   #0,%d0                      | TL register index
5:      lsr.w   #1,%d5
        bcc.s   7f
        moveq   #0,%d1
        move.b  (%a0,%d0.w),%d1
        andi.b  #0x7F,%d1
        add.b   %d3,%d1
        cmpi.b  #0x7F,%d1
        bls.s   6f
        moveq   #0x7F,%d1
6:      movem.l %d0/%a0,-(%sp)
        addi.b  #0x40,%d0
        tst.w   %d4
        bne.s   61f
        bsr.w   YMRaw0                      | raw write (no filter)
        bra.s   62f
61:     bsr.w   YMRaw1
62:     movem.l (%sp)+,%d0/%a0
7:      addq.w  #1,%d0
        tst.w   %d5
        bne.s   5b
        lea     0x20(%a0),%a0
        addq.w  #1,%d4
        cmpi.w  #2,%d4
        blt.s   4b
9:      rts
        .endif

| ---------------------------------------------------------------------------
|  DMA_Kick (v0.04, real hardware): replaces the two command words that start a
|  68000->VDP DMA in the game's routines (0x3370, 0x3422).  While the Z80 plays
|  a voice it reads the 68000 ROM through its bank window; a Z80 access to the
|  68000 bus during a DMA is reported to corrupt or hang some consoles (forum
|  reports, not verified here), so the Z80 is held off the bus while the DMA
|  runs: the 68000 is frozen until a 68000-memory DMA ends, so the release
|  comes after it.  The timed Z80 loop just resumes (the voice is delayed by
|  the DMA time, no data is skipped).  a1 = VDP control port (as in the game).
| ---------------------------------------------------------------------------
DMA_Kick:
        tst.b   Z80_ACTIVE
        beq.s   1f
        ZGRAB
        move.w  0xFFFFE096,(%a1)
        move.w  0xFFFFE098,(%a1)            | DMA runs here
        ZFREE
        rts
1:      move.w  0xFFFFE096,(%a1)
        move.w  0xFFFFE098,(%a1)
        rts

| ---------------------------------------------------------------------------
|  UPD_Write: replaces "move.b d0,0x880001" at 0x1273C (6 bytes -> jsr).
|  d0 = uPD7759 sample number; the ROM bank is port H bit 2 (segac2.cpp:
|  io_porth_w, 2 banks of 128 KiB).  Sends the request to the Z80 player.
|  Samples above the bank's last one are ignored, as on the uPD7759.
|  All registers and the CCR value that matters (none: next insn is subq) kept.
| ---------------------------------------------------------------------------
UPD_Write:
        .if EXPERIMENT == 1
        rts                                 | test build: no voices
        .endif
        movem.l %d0-%d1,-(%sp)
        andi.w  #0xFF,%d0
        btst    #2,SH_IO+0x0F
        bne.s   1f
        cmpi.w  #16,%d0                     | bank 0: samples 0-16 -> ids 0-16
        bhi.s   9f
        bra.s   2f
1:      cmpi.w  #14,%d0                     | bank 1: samples 0-14 -> ids 17-31
        bhi.s   9f
        addi.w  #17,%d0
2:      addq.w  #1,%d0
        ZGRAB
        move.b  %d0,Z80_CMD
        move.b  #1,Z80_STATUS               | busy from now on (the Z80 confirms it)
        st      Z80_ACTIVE                  | YM writes take the bus from now on
        ZFREE
        addq.b  #1,UPD_REQS                 | test counter: requests sent to the Z80
9:      movem.l (%sp)+,%d0-%d1
        rts

| ---------------------------------------------------------------------------
|  SoundPoll (VBlank): uPD /BUSY into port C bit 6 and the uPD reset line.
|  CNT bit 1 (0x84001D) low = uPD7759 reset (segac2.cpp: out_cnt1 -> reset_w):
|  the game drops it to cut a sample before the next request.
| ---------------------------------------------------------------------------
SoundPoll:
        ZGRAB
        move.b  Z80_STATUS,%d0
        or.b    Z80_CMD,%d0                 | request not taken yet = busy too
        btst    #1,SH_IO+0x1D
        bne.s   2f
        tst.b   %d0                         | reset low while playing: stop
        beq.s   2f
        move.b  #0x80,Z80_CMD               | (Z80 stays active until it has stopped)
        moveq   #0,%d0
2:      move.b  Z80_STATUS,%d1
        or.b    Z80_CMD,%d1
        sne     Z80_ACTIVE                  | Z80 still playing or has a command pending
        ZFREE
        tst.b   %d0
        beq.s   3f
        bclr    #6,SH_IO+0x05               | /BUSY = 0: playing
3:      rts

| ---------------------------------------------------------------------------
|  Replacements for "lea 0x8C0000,An": An = palette shadow of the current bank.
|  Flags and every other register are preserved.
| ---------------------------------------------------------------------------
PalBase_A0:
        st      PAL_DIRTY                   | the game is about to write colour RAM
        addq.w  #1,PAL_GEN
        lea     PAL_SHADOW,%a0           | bank 0 only (see UploadPalette); LEA leaves CCR intact
        rts
PalBase_A1:
        st      PAL_DIRTY                   | the game is about to write colour RAM
        addq.w  #1,PAL_GEN
        lea     PAL_SHADOW,%a1           | bank 0 only (see UploadPalette); LEA leaves CCR intact
        rts

        .if OBJ_FAST
        .balign 2
| OBJ_SZ[size<<8 | link]: cells of the piece; +96: its height in pixels (link = 1-80)
OBJ_SZ: .irp    w, 1,2,3,4
        .irp    h, 1,2,3,4
        .fill   96,1,(\w)*(\h)
        .fill   160,1,(\h)*8
        .endr
        .endr
        .endif
