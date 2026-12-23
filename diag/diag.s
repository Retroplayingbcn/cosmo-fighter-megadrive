| ---------------------------------------------------------------------------
|  CosmoFighter MD - ROM de diagnostico para consola real (v0.05)
|  v0.05: tono a 8000/11025/12000/16000 Hz (IZQ/DER en el menu), pruebas de
|  musica YM con la carga del juego (10 escrituras por fotograma) por cola Z80
|  (v0.05) y por BUSREQ (v0.04), grupos HBlank de 1 a 8 colores, prueba de FIFO,
|  contadores persistentes (arranques en frio, resets, errores acumulados).
|  Independiente del juego: no contiene datos de la ROM arcade.  Usa el mismo
|  reproductor Z80 (src/z80_driver.s, modo temporizado) y el mismo metodo de
|  escritura de CRAM en HBlank que el port.  Pruebas:
|    1 VOZ              tono de 10 s (80000 muestras a 8000 Hz) -> frecuencia medida
|    2 VOZ+DMA SIN PROT DMA 68k->VRAM de 4 KiB por fotograma mientras el Z80 lee la
|                       ROM, sin parar el Z80; verifica la VRAM (errores) y la frecuencia
|    3 VOZ+DMA PROTEG.  igual, con el Z80 parado durante la DMA y 64 escrituras YM
|                       por fotograma con BUSREQ (como la musica del port)
|    4 HBLANK CRAM      cambio de paleta a mitad de pantalla en grupos de 4/5/6/8
|                       colores; cuenta los grupos que terminan fuera del HBlank
|    5 VDP              VRAM, CRAM, VSRAM, relleno y copia DMA, contadores H/V
|  Mandos: 3 y 6 botones en ambos puertos (se muestran siempre).
| ---------------------------------------------------------------------------
        .equ    VDP_DATA,   0xC00000
        .equ    VDP_CTRL,   0xC00004
        .equ    VDP_HV,     0xC00008
        .equ    Z80_RAM,    0xA00000
        .equ    Z80_CMD,    0xA01F00
        .equ    Z80_STATUS, 0xA01F01
        .equ    Z80_DLY,    0xA01F0C
        .equ    Z80_FRAC,   0xA01F0D
        .equ    YM_A0,      0xA04000
        .equ    YM_D0,      0xA04001
        .equ    IO_VER,     0xA10001
        .equ    IO_DATA1,   0xA10003
        .equ    IO_DATA2,   0xA10005
        .equ    IO_CTRL1,   0xA10009
        .equ    IO_CTRL2,   0xA1000B
        .equ    Z80_BUSREQ, 0xA11100
        .equ    Z80_RESET,  0xA11200
        .equ    TMSS_REG,   0xA14000

        .equ    TONE,       0x020000        | 4 tones (8000/11025/12000/16000 Hz, 5 s each), see TONES
        .equ    PATTERN,    0x018000        | 4096 bytes for the DMA test
        .equ    Z80_QW,     0xA01F0E        | v0.05 YM queue (src/z80_driver.s, YMQ=1)
        .equ    Z80_QR,     0xA01F0F
        .equ    Z80_QBUF,   0xA01000
        .equ    PERSIST,    0xFFFF00        | survives RESET (not cleared at start)
        .equ    P_MAGIC,    PERSIST+0       | .l 'CFMD'
        .equ    P_COLD,     PERSIST+4       | .l cold starts (magic absent)
        .equ    P_RESETS,   PERSIST+8       | .l starts with the magic present (RESET button)
        .equ    P_VRAMERR,  PERSIST+12      | .l VRAM errors, all DMA tests since power-on
        .equ    P_HBOVR,    PERSIST+16      | .l HBlank groups out of the blank, since power-on
        .equ    P_TESTS,    PERSIST+20      | .l tests started since power-on
        .equ    DMA_WORDS,  2048
        .equ    DMA_DEST,   0x8000          | VRAM, not displayed

| RAM
        .equ    FRAMES,     0xFF0000        | .l VBlank count
        .equ    VBFLAG,     0xFF0004        | .w
        .equ    PAD1,       0xFF0006        | .w  bits: 0U 1D 2L 3R 4B 5C 6A 7S 8Z 9Y 10X 11M
        .equ    PAD2,       0xFF0008
        .equ    PAD1T,      0xFF000A        | .b 3 / 6 / 0 (none)
        .equ    PAD2T,      0xFF000B
        .equ    PADOLD,     0xFF000C        | .w
        .equ    PADNEW,     0xFF000E        | .w newly pressed (pad 1)
        .equ    SEL,        0xFF0010        | .w menu line 0..4
        .equ    MODE,       0xFF0012        | .w 0 menu, 1..5 test
        .equ    TSTART,     0xFF0014        | .l
        .equ    TFRAMES,    0xFF0018        | .l frames of the last voice test
        .equ    DMAERR,     0xFF001C        | .l VRAM words wrong after DMA
        .equ    DMACNT,     0xFF0020        | .l DMA transfers done
        .equ    HGROUP,     0xFF0024        | .w 4/5/6/8
        .equ    SPLIT,      0xFF0026        | .w split line
        .equ    HBOVR,      0xFF0028        | .l groups that ended outside HBlank
        .equ    HGRPS,      0xFF002C        | .l groups written
        .equ    DMAMODE,    0xFF0030        | .w 0 none, 1 unprotected, 2 protected (+YM load)
        .equ    PLAYING,    0xFF0032        | .w Z80 status seen in VBlank
        .equ    HDONE,      0xFF0034        | .w split done this frame
        .equ    PAL,        0xFF0036        | .w 1 = PAL console
        .equ    VRES,       0xFF0040        | 8 bytes: VDP test results (0 ok, else errors)
        .equ    HMIN,       0xFF0050        | .w lowest/highest V seen at H-int entry
        .equ    HMAX,       0xFF0052
        .equ    LASTRATE,   0xFF0054        | .l rate x100 of the last voice test
        .equ    VERIFYING,  0xFF0058        | .w
        .equ    RATEI,      0xFF005A        | .w tone rate index 0..3
        .equ    YMMODE,     0xFF005C        | .w 0 none, 1 queue (v0.05), 2 busreq (v0.04)
        .equ    CURN,       0xFF0060        | .l samples of the tone being played
        .equ    FIFOSEEN,   0xFF0064        | .w FIFO-full flag seen in the FIFO test
        .equ    LATE,       0xFF0068        | .l VBlanks that skipped the load (entered after VBlank)

        .text
| --------------------------------------------------------------- vectors
        .long   0x00FFFE00, Start
        .long   Exc2, Exc3, Exc4, Exc5, Exc6, Exc7, Exc8, Exc9, Exc10, Exc11
        .rept   12
        .long   ExcX
        .endr
        .long   ExcX                        | spurious
        .long   Rte, Rte, Rte               | IRQ 1-3
        .long   HInt                        | IRQ 4
        .long   Rte                         | IRQ 5
        .long   VInt                        | IRQ 6
        .long   Rte                         | IRQ 7
        .rept   32
        .long   ExcX
        .endr
| --------------------------------------------------------------- header
        .org    0x100
        .ascii  "SEGA MEGA DRIVE "
        .ascii  "(C)CFMD 2026.DEC"
        .ascii  "COSMO FIGHTER MD DIAGNOSTIC ROM v0.05           "
        .ascii  "COSMO FIGHTER MD DIAGNOSTIC ROM v0.05           "
        .ascii  "GM CFMDDIAG-05"
        .word   0                           | checksum (build script)
        .ascii  "J6              "
        .long   0, 0x07FFFF                 | ROM start / end (512 KiB)
        .long   0xFF0000, 0xFFFFFF
        .ascii  "            "              | no SRAM
        .ascii  "            "
        .ascii  "                                        "
        .ascii  "JUE             "

| --------------------------------------------------------------- reset
        .org    0x200
Start:  move.w  #0x2700,%sr
        move.b  IO_VER,%d0
        andi.b  #0x0F,%d0
        beq.s   1f
        move.l  #0x53454741,TMSS_REG
1:      move.w  VDP_CTRL,%d0                | clear a pending command
        lea     0xFF0000,%a0                | clear RAM except PERSIST (0xFFFF00-)
        move.w  #(0xFF00/4)-1,%d0
2:      clr.l   (%a0)+
        dbf     %d0,2b
        cmpi.l  #0x43464D44,P_MAGIC         | 'CFMD': RAM kept -> RESET button
        bne.s   5f
        addq.l  #1,P_RESETS
        bra.s   6f
5:      lea     PERSIST,%a0                 | power-on: RAM content random
        moveq   #63,%d0
7:      clr.l   (%a0)+
        dbf     %d0,7b
        move.l  #0x43464D44,P_MAGIC
        move.l  #1,P_COLD
6:
        lea     0xFFFE00,%sp
        lea     VDPREGS(%pc),%a0
        moveq   #18,%d0
3:      move.w  (%a0)+,VDP_CTRL
        dbf     %d0,3b
        bsr.w   ClearVRAM
        bsr.w   LoadFont
        bsr.w   InitCRAM
        move.w  #0,PAL
        btst    #6,IO_VER
        beq.s   4f
        move.w  #1,PAL
4:      bsr.w   LoadZ80
        move.b  #0x40,IO_CTRL1
        move.b  #0x40,IO_CTRL2
        move.b  #0x40,IO_DATA1
        move.b  #0x40,IO_DATA2
        move.w  #4,HGROUP
        move.w  #112,SPLIT
        move.w  #0x8174,VDP_CTRL            | display, VInt, DMA, mode 5
        move.w  #0x2000,%sr
        bra.w   Main

VDPREGS:
        .word   0x8004, 0x8134, 0x8230, 0x832C, 0x8407, 0x8578, 0x8600, 0x8700
        .word   0x8800, 0x8900, 0x8AFF, 0x8B00, 0x8C81, 0x8D3F, 0x8E00, 0x8F02
        .word   0x9001, 0x9100, 0x9200

| --------------------------------------------------------------- Z80
| LoadZ80: image for the rate RATEI (queue image at 8000-12000 Hz, no-queue
| image at 16000 Hz, as the port builds), DLY/FRAC from TONES for the region.
LoadZ80:
        move.w  #0x0100,Z80_BUSREQ
        move.w  #0x0100,Z80_RESET
1:      btst    #0,Z80_BUSREQ
        bne.s   1b
        move.w  RATEI,%d1
        mulu    #12,%d1
        lea     TONES(%pc),%a2
        adda.w  %d1,%a2                     | +0 N.l, +4 image (0 queue, 1 none), +5 -, +6 dN fN dP fP, +10 rate.w
        lea     Z80Q(%pc),%a1
        tst.b   4(%a2)
        beq.s   5f
        lea     Z80N(%pc),%a1
5:      lea     Z80_RAM,%a0
        move.w  #0x2000-1,%d0
2:      move.b  (%a1)+,(%a0)+
        dbf     %d0,2b
        move.l  (%a2),CURN
        move.b  6(%a2),Z80_DLY
        move.b  7(%a2),Z80_FRAC
        tst.w   PAL
        beq.s   3f
        move.b  8(%a2),Z80_DLY
        move.b  9(%a2),Z80_FRAC
3:      move.w  #0,Z80_RESET
        moveq   #31,%d0
4:      dbf     %d0,4b
        move.w  #0x0100,Z80_RESET
        move.w  #0,Z80_BUSREQ
        rts

| ZGRAB/ZFREE with interrupts masked (same as the port)
        .macro  ZGRAB
        move.w  %sr,-(%sp)
        ori.w   #0x0700,%sr
        move.w  #0x0100,Z80_BUSREQ
.Lz\@:  btst    #0,Z80_BUSREQ
        bne.s   .Lz\@
        .endm
        .macro  ZFREE
        move.w  #0,Z80_BUSREQ
        move.w  (%sp)+,%sr
        .endm

PlayTone:                                   | start the tone of RATEI (sample RATEI+1)
        move.w  %sr,-(%sp)
        ori.w   #0x0700,%sr
        bsr.w   LoadZ80
        move.w  (%sp)+,%sr
        addq.l  #1,P_TESTS
        ZGRAB
        move.w  RATEI,%d0
        addq.b  #1,%d0
        move.b  %d0,Z80_CMD
        move.b  #1,Z80_STATUS
        ZFREE
        move.w  #1,PLAYING
        move.l  FRAMES,TSTART
        rts
StopTone:
        ZGRAB
        move.b  #0x80,Z80_CMD
        ZFREE
        rts

| --------------------------------------------------------------- VBlank
VInt:   movem.l %d0-%d7/%a0-%a6,-(%sp)
        addq.l  #1,FRAMES
        move.w  #1,VBFLAG
        clr.w   HDONE
        cmpi.w  #6,MODE
        bne.s   1f
        bsr.w   HSetup
1:      move.w  DMAMODE,%d0
        beq.s   3f
        btst    #3,VDP_CTRL+1               | still in VBlank? A late VInt (after a
        bne.s   11f                         | masked stretch) would run the DMA in
        addq.l  #1,LATE                     | active display, longer than a frame
        bra.s   3f
11:
        cmpi.w  #2,%d0
        beq.s   2f
        bsr.w   DoDMA                       | unprotected: Z80 keeps reading the ROM
        bra.s   3f
2:      ZGRAB
        bsr.w   DoDMA
        ZFREE
        move.w  YMMODE,%d0
        bne.s   4f
        bsr.w   YMLoad
        bra.s   3f
4:      cmpi.w  #1,%d0
        bne.s   5f
        bsr.w   YMQueue
        bra.s   3f
5:      bsr.w   YMBus10
3:      tst.w   PLAYING
        beq.s   9f
        ZGRAB                               | voice finished?
        move.b  Z80_STATUS,%d0
        or.b    Z80_CMD,%d0
        ZFREE
        tst.b   %d0
        bne.s   9f
        clr.w   PLAYING
        move.l  FRAMES,%d0
        sub.l   TSTART,%d0
        move.l  %d0,TFRAMES
        clr.w   DMAMODE
        clr.w   YMMODE
9:      movem.l (%sp)+,%d0-%d7/%a0-%a6
Rte:    rte

DoDMA:  lea     VDP_CTRL,%a1
        move.w  #0x9300+(DMA_WORDS&0xFF),(%a1)
        move.w  #0x9400+(DMA_WORDS>>8),(%a1)
        move.w  #0x9500+((PATTERN>>1)&0xFF),(%a1)
        move.w  #0x9600+((PATTERN>>9)&0xFF),(%a1)
        move.w  #0x9700+((PATTERN>>17)&0x7F),(%a1)
        move.w  #0x4000+(DMA_DEST&0x3FFF),(%a1)
        move.w  #0x0080+(DMA_DEST>>14),(%a1)   | DMA starts; the 68000 waits for it
        addq.l  #1,DMACNT
        rts

YMLoad: moveq   #63,%d1                     | 64 YM writes, each with BUSREQ (port style)
1:      ZGRAB
2:      btst    #7,YM_A0
        bne.s   2b
        move.b  #0x30,YM_A0                 | ch1 op1 DT/MUL (no key-on: silent)
3:      btst    #7,YM_A0
        bne.s   3b
        move.b  %d1,YM_D0
        move.b  #0x2A,YM_A0                 | DAC address back for the Z80
        ZFREE
        dbf     %d1,1b
        rts

| game-like music load (v0.05): 10 YM writes per frame (a frame of the port
| measured ~9.3 while a voice plays)
YMBus10:                                    | v0.04 style: one BUSREQ per write
        moveq   #9,%d1
1:      ZGRAB
2:      btst    #7,YM_A0
        bne.s   2b
        move.b  #0x30,YM_A0
3:      btst    #7,YM_A0
        bne.s   3b
        move.b  %d1,YM_D0
4:      btst    #7,YM_A0
        bne.s   4b
        move.b  #0x2A,YM_A0
        ZFREE
        dbf     %d1,1b
        rts
YMQueue:                                    | v0.05 style: one BUSREQ, 10 entries in the Z80 ring
        ZGRAB
        moveq   #0,%d0
        move.b  Z80_QW,%d0
        moveq   #9,%d1
1:      move.w  %d0,%d2
        add.w   %d2,%d2
        add.w   %d2,%d2
        lea     Z80_QBUF,%a0
        adda.w  %d2,%a0
        move.b  #0,(%a0)+                   | part I
        move.b  #0x30,(%a0)+                | ch1 op1 DT/MUL (no key-on: silent)
        move.b  %d1,(%a0)
        addq.b  #1,%d0
        andi.b  #127,%d0
        dbf     %d1,1b
        move.b  %d0,Z80_QW
        ZFREE
        rts

| --------------------------------------------------------------- H-int test
HSetup: lea     VDP_CTRL,%a1                | upper half: palette 1 = grey ramp
        move.l  #0xC0220000,(%a1)
        lea     PALA(%pc),%a0
        moveq   #14,%d0
1:      move.w  (%a0)+,VDP_DATA
        dbf     %d0,1b
        move.w  SPLIT,%d0
        subq.w  #1,%d0
        ori.w   #0x8A00,%d0
        move.w  %d0,(%a1)
        move.w  #0x8014,(%a1)               | H-int on
        rts

HInt:   tst.w   HDONE
        bne.w   9f
        movem.l %d0-%d4/%a0-%a3,-(%sp)
        moveq   #0,%d0
        move.b  VDP_HV,%d0
        move.w  SPLIT,%d1                   | only the H-int of the split line
        subq.w  #4,%d1
        cmp.w   %d1,%d0
        bcs.w   8f
        addq.w  #8,%d1
        cmp.w   %d1,%d0
        bhi.w   8f
        cmp.w   HMIN,%d0
        bcc.s   1f
        move.w  %d0,HMIN
1:      cmp.w   HMAX,%d0
        bls.s   2f
        move.w  %d0,HMAX
2:      move.w  #1,HDONE
        lea     VDP_CTRL,%a1
        lea     VDP_DATA,%a2
        lea     PALB(%pc),%a0
        move.l  #0xC0220000,%d0
        moveq   #15,%d3                     | colours left
        move.w  HGROUP,%d4
3:      move.w  %d4,%d1                     | k = min(group, left)
        cmp.w   %d3,%d1
        bls.s   4f
        move.w  %d3,%d1
4:      move.w  #400,%d2
5:      btst    #2,1(%a1)                   | wait for HBlank
        dbne    %d2,5b
        move.l  %d0,(%a1)
        lea     W8END(%pc),%a3              | jump into the unrolled writes
        suba.w  %d1,%a3
        suba.w  %d1,%a3
        jmp     (%a3)
W8:     .rept   8
        move.w  (%a0)+,(%a2)
        .endr
W8END:  addq.l  #1,HGRPS
        btst    #2,1(%a1)                   | still in HBlank after the writes?
        bne.s   6f
        addq.l  #1,HBOVR
        addq.l  #1,P_HBOVR
6:      sub.w   %d1,%d3
        beq.s   8f
        moveq   #0,%d2
        move.w  %d1,%d2
        swap    %d2
        add.l   %d2,%d0                     | CRAM address += 2k (bits 16+)
        add.l   %d2,%d0
        move.w  #400,%d2
7:      btst    #2,1(%a1)                   | wait for the end of this blank
        dbeq    %d2,7b
        bra.s   3b
8:      movem.l (%sp)+,%d0-%d4/%a0-%a3
9:      rte

PALA:   .word   0x0222,0x0444,0x0666,0x0888,0x0AAA,0x0CCC,0x0EEE,0x0222
        .word   0x0444,0x0666,0x0888,0x0AAA,0x0CCC,0x0EEE,0x0EEE
PALB:   .word   0x000E,0x002E,0x004E,0x006E,0x008E,0x00AE,0x00E0,0x02E0
        .word   0x0AE0,0x0E80,0x0E40,0x0E00,0x0E0A,0x0A0E,0x0EEE

| --------------------------------------------------------------- main loop
Main:   bsr.w   DrawStatic
MLoop:  clr.w   VBFLAG
1:      tst.w   VBFLAG
        beq.s   1b
        bsr.w   ReadPads
        move.w  MODE,%d0
        add.w   %d0,%d0
        move.w  MJT(%pc,%d0.w),%d0
        jsr     MJT(%pc,%d0.w)
        bsr.w   DrawPads
        bra.s   MLoop
MJT:    .word   MMenu-MJT, MVoice-MJT, MVoice-MJT, MVoice-MJT, MVoice-MJT, MVoice-MJT, MHint-MJT, MVdp-MJT

MMenu:  move.w  PADNEW,%d0
        btst    #0,%d0
        beq.s   1f
        tst.w   SEL
        beq.s   1f
        subq.w  #1,SEL
1:      btst    #1,%d0
        beq.s   2f
        cmpi.w  #6,SEL
        beq.s   2f
        addq.w  #1,SEL
2:      btst    #2,%d0                      | LEFT/RIGHT: tone rate
        beq.s   21f
        tst.w   RATEI
        beq.s   21f
        subq.w  #1,RATEI
21:     btst    #3,%d0
        beq.s   22f
        cmpi.w  #3,RATEI
        beq.s   22f
        addq.w  #1,RATEI
22:     bsr.w   DrawMenu
        move.w  PADNEW,%d0
        andi.w  #0x00C0,%d0                 | A or START
        beq.w   9f
        move.w  SEL,%d0
        addq.w  #1,%d0
        move.w  %d0,MODE
        bsr.w   ClearBody
        move.w  MODE,%d0
        cmpi.w  #5,%d0
        bhi.s   5f
        clr.l   DMAERR
        clr.l   DMACNT
        clr.l   TFRAMES
        clr.l   LATE
        subq.w  #1,%d0
        move.b  VDMA(%pc,%d0.w),DMAMODE+1
        move.b  VYM(%pc,%d0.w),YMMODE+1
        bsr.w   PlayTone
        rts
VDMA:   .byte   0,1,2,2,2,0
VYM:    .byte   0,0,0,1,2,0
5:      cmpi.w  #6,%d0
        bne.s   6f
        addq.l  #1,P_TESTS
        clr.l   HBOVR
        clr.l   HGRPS
        move.w  #0xFFFF,HMIN
        clr.w   HMAX
        bsr.w   DrawBars
        rts
6:      bsr.w   VdpTests
9:      rts

| voice tests: wait for the end, verify the DMA'd VRAM every frame, show the rate
MVoice: tst.w   DMAMODE
        beq.s   1f
        bsr.w   VerifyDMA
1:      lea     S_PLAY(%pc),%a0
        tst.w   PLAYING
        bne.s   2f
        lea     S_DONE(%pc),%a0
2:      moveq   #2,%d0
        moveq   #6,%d1
        bsr.w   Print
        moveq   #2,%d0                      | frames
        moveq   #8,%d1
        lea     S_FRAMES(%pc),%a0
        bsr.w   Print
        move.l  FRAMES,%d2
        sub.l   TSTART,%d2
        tst.w   PLAYING
        bne.s   3f
        move.l  TFRAMES,%d2
3:      moveq   #20,%d0
        moveq   #8,%d1
        bsr.w   PrintDec
        tst.w   PLAYING
        bne.s   4f
        moveq   #2,%d0                      | rate = 80000 * fps / frames
        moveq   #10,%d1
        lea     S_RATE(%pc),%a0
        bsr.w   Print
        move.w  #5992*2,%d1                 | rate = 2 N fps / (2 frames - 1): the end is
        tst.w   PAL                         | seen 1/2 frame late on average; NTSC 59.92 Hz
        beq.s   5f
        move.w  #4970*2,%d1                 | PAL 49.70 Hz
5:      move.l  CURN,%d2
        bsr.w   Mul32x16
        move.l  TFRAMES,%d3
        beq.s   4f
        add.l   %d3,%d3
        subq.l  #1,%d3
        bsr.w   Div32
        move.l  %d2,LASTRATE
        moveq   #20,%d0
        moveq   #10,%d1
        bsr.w   PrintCents
4:      moveq   #2,%d0
        moveq   #12,%d1
        lea     S_DMA(%pc),%a0
        bsr.w   Print
        move.l  DMACNT,%d2
        moveq   #20,%d0
        moveq   #12,%d1
        bsr.w   PrintDec
        moveq   #2,%d0
        moveq   #13,%d1
        lea     S_DMAERR(%pc),%a0
        bsr.w   Print
        move.l  DMAERR,%d2
        moveq   #20,%d0
        moveq   #13,%d1
        bsr.w   PrintDec
        move.w  PADNEW,%d0
        btst    #4,%d0                      | B: back
        beq.s   9f
        bsr.w   StopTone
        clr.w   DMAMODE
        clr.w   PLAYING
        bsr.w   Back
9:      rts

VerifyDMA:                                  | read back VRAM DMA_DEST, compare with PATTERN
        move.w  #0x2700,%sr                 | no DMA (VBlank) in the middle of the read
        move.l  #((DMA_DEST&0x3FFF)<<16)+(DMA_DEST>>14),VDP_CTRL
        lea     PATTERN,%a0
        move.w  #DMA_WORDS-1,%d1
        moveq   #0,%d2
1:      move.w  VDP_DATA,%d0
        cmp.w   (%a0)+,%d0
        beq.s   2f
        addq.l  #1,%d2
2:      dbf     %d1,1b
        move.w  #0x2000,%sr
        add.l   %d2,DMAERR
        add.l   %d2,P_VRAMERR
        rts

MHint:  move.w  PADNEW,%d0
        btst    #2,%d0                      | LEFT/RIGHT: group size
        beq.s   1f
        bsr.w   PrevGroup
1:      btst    #3,%d0
        beq.s   2f
        bsr.w   NextGroup
2:      btst    #0,%d0
        beq.s   3f
        cmpi.w  #40,SPLIT
        bls.s   3f
        subq.w  #8,SPLIT
3:      btst    #1,%d0
        beq.s   4f
        cmpi.w  #200,SPLIT
        bcc.s   4f
        addq.w  #8,SPLIT
4:      move.w  PADNEW,%d0
        andi.w  #0x0F,%d0
        beq.s   5f
        clr.l   HBOVR
        clr.l   HGRPS
5:      moveq   #2,%d0
        moveq   #1,%d1
        lea     S_HGRP(%pc),%a0
        bsr.w   Print
        moveq   #0,%d2
        move.w  HGROUP,%d2
        moveq   #20,%d0
        moveq   #1,%d1
        bsr.w   PrintDec
        moveq   #2,%d0
        moveq   #2,%d1
        lea     S_SPLIT(%pc),%a0
        bsr.w   Print
        moveq   #0,%d2
        move.w  SPLIT,%d2
        moveq   #20,%d0
        moveq   #2,%d1
        bsr.w   PrintDec
        moveq   #2,%d0
        moveq   #27,%d1
        lea     S_HOVR(%pc),%a0
        bsr.w   Print
        move.l  HBOVR,%d2
        moveq   #24,%d0
        moveq   #27,%d1
        bsr.w   PrintDec
        move.l  HGRPS,%d2
        moveq   #32,%d0
        moveq   #27,%d1
        bsr.w   PrintDec
        move.w  PADNEW,%d0
        btst    #4,%d0
        beq.s   9f
        clr.w   MODE                        | before H-int off: VInt re-arms while MODE = 4
        move.w  #0x8004,VDP_CTRL            | H-int off
        move.w  #0x8AFF,VDP_CTRL
        bsr.w   InitCRAM
        bsr.w   Back
9:      rts
PrevGroup:                                  | v0.05: groups 1..8
        move.w  HGROUP,%d1
        subq.w  #1,%d1
        bne.s   2f
        moveq   #8,%d1
2:      move.w  %d1,HGROUP
        rts
NextGroup:
        move.w  HGROUP,%d1
        addq.w  #1,%d1
        cmpi.w  #8,%d1
        bls.s   2f
        moveq   #1,%d1
2:      move.w  %d1,HGROUP
        rts

MVdp:   move.w  PADNEW,%d0
        btst    #4,%d0
        beq.s   9f
        bsr.w   InitCRAM
        bsr.w   Back
9:      rts

Back:   clr.w   MODE
        bsr.w   ClearBody
        rts

| --------------------------------------------------------------- VDP tests
| results: VRES+0 VRAM, +1 CRAM, +2 VSRAM, +3 DMA fill, +4 DMA copy, +5 V counter
VdpTests:
        move.w  #0x2700,%sr
        lea     VDP_CTRL,%a1
        lea     VDP_DATA,%a2
        lea     VRES,%a3
        clr.l   (%a3)
        clr.l   4(%a3)
        | VRAM 0x8000-0x8FFF: word = address ^ 0x5A3C
        move.l  #0x40000002,(%a1)
        move.w  #0x8000,%d1
1:      move.w  %d1,%d0
        eori.w  #0x5A3C,%d0
        move.w  %d0,(%a2)
        addq.w  #2,%d1
        cmpi.w  #0x9000,%d1
        bne.s   1b
        move.l  #0x00000002,(%a1)
        move.w  #0x8000,%d1
2:      move.w  (%a2),%d0
        eori.w  #0x5A3C,%d0
        cmp.w   %d1,%d0
        beq.s   3f
        addq.b  #1,0(%a3)
        bne.s   3f
        subq.b  #1,0(%a3)                   | saturate at 255
3:      addq.w  #2,%d1
        cmpi.w  #0x9000,%d1
        bne.s   2b
        | CRAM: 64 colours, read back masked 0x0EEE
        move.l  #0xC0000000,(%a1)
        moveq   #63,%d1
4:      move.w  %d1,%d0
        mulu    #0x0123,%d0
        andi.w  #0x0EEE,%d0
        move.w  %d0,(%a2)
        dbf     %d1,4b
        move.l  #0x00000020,(%a1)
        moveq   #63,%d1
5:      move.w  (%a2),%d0
        andi.w  #0x0EEE,%d0
        move.w  %d1,%d2
        mulu    #0x0123,%d2
        andi.w  #0x0EEE,%d2
        cmp.w   %d2,%d0
        beq.s   6f
        addq.b  #1,1(%a3)
6:      dbf     %d1,5b
        | VSRAM: 40 words, masked 0x07FF
        move.l  #0x40000010,(%a1)
        moveq   #39,%d1
7:      move.w  %d1,%d0
        mulu    #37,%d0
        move.w  %d0,(%a2)
        dbf     %d1,7b
        move.l  #0x00000010,(%a1)
        moveq   #39,%d1
8:      move.w  (%a2),%d0
        andi.w  #0x07FF,%d0
        move.w  %d1,%d2
        mulu    #37,%d2
        andi.w  #0x07FF,%d2
        cmp.w   %d2,%d0
        beq.s   9f
        addq.b  #1,2(%a3)
9:      dbf     %d1,8b
        move.l  #0x40000010,(%a1)           | VSRAM back to 0
        moveq   #39,%d1
10:     move.w  #0,(%a2)
        dbf     %d1,10b
        | DMA fill VRAM 0x9000, 1024 bytes of 0xAA
        move.w  #0x8F01,(%a1)
        move.w  #0x9300+(1024&0xFF),(%a1)
        move.w  #0x9400+(1024>>8),(%a1)
        move.w  #0x9780,(%a1)
        move.l  #0x50000082,(%a1)           | VRAM 0x9000, DMA
        move.w  #0xAAAA,(%a2)
11:     move.w  (%a1),%d0
        btst    #1,%d0
        bne.s   11b
        move.w  #0x8F02,(%a1)
        move.l  #0x10000002,(%a1)
        move.w  #511,%d1
12:     move.w  (%a2),%d0
        cmpi.w  #0xAAAA,%d0
        beq.s   13f
        addq.b  #1,3(%a3)
        bne.s   13f
        subq.b  #1,3(%a3)
13:     dbf     %d1,12b
        | DMA copy VRAM 0x8000 -> 0xA000, 1024 bytes (byte units, increment 1)
        move.w  #0x8F01,(%a1)
        move.w  #0x9300+(1024&0xFF),(%a1)
        move.w  #0x9400+(1024>>8),(%a1)
        move.w  #0x9500,(%a1)               | source 0x8000
        move.w  #0x9680,(%a1)
        move.w  #0x97C0,(%a1)               | VRAM copy
        move.l  #0x200000C2,(%a1)           | dest 0xA000, CD5-0 = 110000 (VRAM copy)
14:     move.w  (%a1),%d0
        btst    #1,%d0
        bne.s   14b
        move.w  #0x8F02,(%a1)
        move.l  #0x20000002,(%a1)
        move.w  #0x8000,%d1
15:     move.w  (%a2),%d0
        eori.w  #0x5A3C,%d0
        cmp.w   %d1,%d0
        beq.s   16f
        addq.b  #1,4(%a3)
        bne.s   16f
        subq.b  #1,4(%a3)
16:     addq.w  #2,%d1
        cmpi.w  #0x8400,%d1
        bne.s   15b
        | V counter: must change within 2000 polls
        move.b  VDP_HV,%d2
        move.w  #2000,%d1
17:     cmp.b   VDP_HV,%d2
        dbne    %d1,17b
        bne.s   18f
        move.b  #1,5(%a3)
18:     | FIFO (v0.05): 8 VRAM writes in a row during the active display; the
        | status FIFO-full bit (8) should be seen, then FIFO-empty (9) within a
        | timeout; the 8 words are read back.  VRES+6 = errors, FIFOSEEN = full seen.
        clr.w   FIFOSEEN
21:     move.b  VDP_HV,%d0
        cmpi.b  #100,%d0
        bne.s   21b
        move.l  #0x58000002,(%a1)           | VRAM 0x9800
        moveq   #7,%d1
22:     move.w  %d1,%d0
        mulu    #0x1357,%d0
        move.w  %d0,(%a2)
        move.w  (%a1),%d0
        btst    #8,%d0
        beq.s   23f
        move.w  #1,FIFOSEEN
23:     dbf     %d1,22b
        move.w  #5000,%d1
24:     move.w  (%a1),%d0
        btst    #9,%d0
        dbne    %d1,24b
        bne.s   25f
        addq.b  #1,6(%a3)                   | FIFO never empty
25:     move.l  #0x18000002,(%a1)
        moveq   #7,%d1
26:     move.w  %d1,%d2
        mulu    #0x1357,%d2
        move.w  (%a2),%d0
        cmp.w   %d2,%d0
        beq.s   27f
        addq.b  #1,6(%a3)
27:     dbf     %d1,26b
        bsr.w   InitCRAM
        move.w  #0x2000,%sr
        | print
        lea     VNAMES(%pc),%a4
        moveq   #0,%d5
19:     moveq   #2,%d0
        moveq   #6,%d1
        add.w   %d5,%d1
        movea.l %a4,%a0
        bsr.w   Print
        lea     12(%a4),%a4
        moveq   #20,%d0
        moveq   #6,%d1
        add.w   %d5,%d1
        lea     S_OK(%pc),%a0
        tst.b   (%a3,%d5.w)
        beq.s   20f
        lea     S_FAIL(%pc),%a0
20:     bsr.w   Print
        addq.w  #1,%d5
        cmpi.w  #7,%d5
        bne.s   19b
        moveq   #2,%d0                      | FIFO full seen (information)
        moveq   #14,%d1
        lea     S_FIFO(%pc),%a0
        bsr.w   Print
        moveq   #20,%d0
        lea     S_NO(%pc),%a0
        tst.w   FIFOSEEN
        beq.s   28f
        lea     S_YES(%pc),%a0
28:     bsr.w   Print
        moveq   #2,%d0                      | status register (PAL bit 0)
        moveq   #13,%d1
        lea     S_STAT(%pc),%a0
        bsr.w   Print
        moveq   #0,%d2
        move.w  VDP_CTRL,%d2
        moveq   #20,%d0
        moveq   #13,%d1
        bsr.w   PrintHex4
        rts
VNAMES: .ascii  "VRAM       \0CRAM       \0VSRAM      \0DMA FILL   \0DMA COPY   \0CONTADOR V \0FIFO       \0"

| --------------------------------------------------------------- pads
| 6-button protocol: TH pulses; the 3rd low phase reads 0 in bits 0-3 on a 6-button pad
ReadPads:
        lea     IO_DATA1,%a0
        bsr.s   Pad1
        move.w  %d0,PAD1
        move.b  %d1,PAD1T
        lea     IO_DATA2,%a0
        bsr.s   Pad1
        move.w  %d0,PAD2
        move.b  %d1,PAD2T
        move.w  PAD1,%d0
        move.w  PADOLD,%d1
        not.w   %d1
        and.w   %d0,%d1
        move.w  %d1,PADNEW
        move.w  %d0,PADOLD
        rts
Pad1:   moveq   #0,%d0
        move.b  #0x40,(%a0)                 | TH high: C B R L D U
        nop
        nop
        move.b  (%a0),%d2
        move.b  #0x00,(%a0)                 | TH low: S A 0 0 D U
        nop
        nop
        move.b  (%a0),%d3
        move.b  #0x40,(%a0)
        nop
        nop
        move.b  #0x00,(%a0)
        nop
        nop
        move.b  #0x40,(%a0)
        nop
        nop
        move.b  #0x00,(%a0)                 | 3rd low: 0000 on a 6-button pad
        nop
        nop
        move.b  (%a0),%d4
        move.b  #0x40,(%a0)                 | 4th high: x x x x M X Y Z
        nop
        nop
        move.b  (%a0),%d5
        move.b  #0x00,(%a0)
        nop
        nop
        move.b  #0x40,(%a0)
        moveq   #3,%d1
        move.b  %d3,%d6                     | pad present? low phase bits 2,3 read 0
        andi.b  #0x0C,%d6
        beq.s   1f
        moveq   #0,%d1                      | nothing connected (or not a Sega pad)
1:      not.b   %d2
        not.b   %d3
        move.b  %d2,%d0
        andi.w  #0x3F,%d0                   | U D L R B C
        andi.b  #0x30,%d3                   | A S
        lsl.b   #2,%d3
        or.b    %d3,%d0
        move.b  %d4,%d6
        andi.b  #0x0F,%d6
        bne.s   2f
        tst.b   %d1
        beq.s   2f
        moveq   #6,%d1
        not.b   %d5
        andi.w  #0x0F,%d5                   | Z Y X M
        lsl.w   #8,%d5
        or.w    %d5,%d0
2:      rts

DrawPads:
        moveq   #1,%d7
        lea     PAD1,%a5
        moveq   #22,%d6
1:      moveq   #2,%d0
        move.w  %d6,%d1
        lea     S_PAD1(%pc),%a0
        cmpi.w  #2,%d7
        bne.s   2f
        lea     S_PAD2(%pc),%a0
2:      bsr.w   Print
        moveq   #8,%d0
        move.w  %d6,%d1
        lea     PAD1T,%a6
        move.b  -1(%a6,%d7.w),%d2
        lea     S_NONE(%pc),%a0
        beq.s   3f
        lea     S_3B(%pc),%a0
        cmpi.b  #3,%d2
        beq.s   3f
        lea     S_6B(%pc),%a0
3:      bsr.w   Print
        lea     BTN(%pc),%a4                | button letters, '.' when released
        lea     LINEBUF,%a0
        move.w  (%a5),%d3
        moveq   #11,%d4
4:      move.b  (%a4)+,%d2
        btst    #0,%d3
        bne.s   5f
        moveq   #'.',%d2
5:      move.b  %d2,(%a0)+
        move.b  #' ',(%a0)+
        lsr.w   #1,%d3
        dbf     %d4,4b
        clr.b   (%a0)
        moveq   #14,%d0
        move.w  %d6,%d1
        lea     LINEBUF,%a0
        bsr.w   Print
        addq.w  #1,%d6
        addq.w  #2,%a5
        addq.w  #1,%d7
        cmpi.w  #3,%d7
        bne.w   1b
        rts
        .equ    LINEBUF,    0xFF0100
BTN:    .ascii  "UDLRBCASZYXM"

| --------------------------------------------------------------- screens
DrawStatic:
        moveq   #2,%d0
        moveq   #0,%d1
        lea     S_TITLE(%pc),%a0
        bsr.w   Print
        moveq   #2,%d0
        moveq   #25,%d1
        lea     S_NTSC(%pc),%a0
        tst.w   PAL
        beq.s   1f
        lea     S_PALS(%pc),%a0
1:      bsr.w   Print
        moveq   #2,%d0
        moveq   #26,%d1
        lea     S_VER(%pc),%a0
        bsr.w   Print
        moveq   #0,%d2
        move.b  IO_VER,%d2
        moveq   #20,%d0
        moveq   #26,%d1
        bsr.w   PrintHex4
        rts

DrawMenu:
        moveq   #0,%d5
        lea     MENU(%pc),%a4
1:      moveq   #2,%d0
        moveq   #4,%d1
        add.w   %d5,%d1
        add.w   %d5,%d1
        lea     S_SP(%pc),%a0
        cmp.w   SEL,%d5
        bne.s   2f
        lea     S_ARROW(%pc),%a0
2:      bsr.w   Print
        moveq   #4,%d0
        moveq   #4,%d1
        add.w   %d5,%d1
        add.w   %d5,%d1
        movea.l %a4,%a0
        bsr.w   Print
        lea     32(%a4),%a4
        addq.w  #1,%d5
        cmpi.w  #7,%d5
        bne.s   1b
        moveq   #2,%d0
        moveq   #18,%d1
        lea     S_HELP(%pc),%a0
        bsr.w   Print
        moveq   #2,%d0
        moveq   #19,%d1
        lea     S_TONE(%pc),%a0
        bsr.w   Print
        move.w  RATEI,%d2
        mulu    #12,%d2
        lea     TONES(%pc),%a0
        moveq   #0,%d0
        move.w  10(%a0,%d2.w),%d0
        move.l  %d0,%d2
        moveq   #22,%d0
        moveq   #19,%d1
        bsr.w   PrintDec
        bsr.w   DrawPersist
        tst.l   LASTRATE
        beq.s   9f
        moveq   #2,%d0
        moveq   #20,%d1
        lea     S_LAST(%pc),%a0
        bsr.w   Print
        move.l  LASTRATE,%d2
        moveq   #20,%d0
        moveq   #20,%d1
        bsr.w   PrintCents
9:      rts
DrawPersist:                                | row 24: counters kept through RESET
        moveq   #2,%d0
        moveq   #24,%d1
        lea     LINEBUF+64,%a1
        lea     S_COLD(%pc),%a0
        bsr.w   StrCat
        move.l  P_COLD,%d2
        bsr.w   DecCat
        lea     S_RST(%pc),%a0
        bsr.w   StrCat
        move.l  P_RESETS,%d2
        bsr.w   DecCat
        lea     S_NTST(%pc),%a0
        bsr.w   StrCat
        move.l  P_TESTS,%d2
        bsr.w   DecCat
        lea     S_ERRS(%pc),%a0
        bsr.w   StrCat
        move.l  P_VRAMERR,%d2
        bsr.w   DecCat
        lea     S_PHB(%pc),%a0
        bsr.w   StrCat
        move.l  P_HBOVR,%d2
        bsr.w   DecCat
        move.b  #' ',(%a1)+                 | erase what a longer line left
        move.b  #' ',(%a1)+
        clr.b   (%a1)
        lea     LINEBUF+64,%a0
        bra.w   Print
| a0 = string, appended at a1
StrCat: move.b  (%a0)+,(%a1)+
        bne.s   StrCat
        subq.l  #1,%a1
        rts
| d2.l appended at a1 in decimal, no padding
DecCat: movem.l %d2-%d4/%a0,-(%sp)
        lea     LINEBUF+16,%a0
        clr.b   (%a0)
1:      moveq   #10,%d3
        bsr.w   Div32R
        addi.b  #'0',%d3
        move.b  %d3,-(%a0)
        tst.l   %d2
        bne.s   1b
        bsr.s   StrCat
        movem.l (%sp)+,%d2-%d4/%a0
        rts

DrawBars:                                   | rows 4-21: 15 bars of palette 1 colours 1-15
        moveq   #4,%d1
1:      move.w  %d1,%d0
        mulu    #128,%d0
        addi.w  #0xC000+10,%d0              | x = 5
        bsr.w   SetVRAMW
        moveq   #1,%d2
2:      move.w  %d2,%d0
        addi.w  #0x2000+96-1,%d0            | palette 1, solid tile (colour d2)
        move.w  %d0,VDP_DATA
        move.w  %d0,VDP_DATA
        addq.w  #1,%d2
        cmpi.w  #16,%d2
        bne.s   2b
        addq.w  #1,%d1
        cmpi.w  #22,%d1
        bne.s   1b
        rts

ClearBody:                                  | rows 1-21
        moveq   #1,%d1
1:      move.w  %d1,%d0
        mulu    #128,%d0
        addi.w  #0xC000,%d0
        bsr.w   SetVRAMW
        moveq   #39,%d2
2:      move.w  #0,VDP_DATA
        dbf     %d2,2b
        addq.w  #1,%d1
        cmpi.w  #22,%d1
        bne.s   1b
        move.w  #27*128+0xC000,%d0
        bsr.w   SetVRAMW
        moveq   #39,%d2
3:      move.w  #0,VDP_DATA
        dbf     %d2,3b
        rts

| --------------------------------------------------------------- text
| d0 = x, d1 = y, a0 = string (0-terminated); lower case shown as upper case
Print:  movem.l %d0-%d2,-(%sp)
        mulu    #128,%d1
        add.w   %d0,%d0
        add.w   %d1,%d0
        addi.w  #0xC000,%d0
        bsr.s   SetVRAMW
1:      moveq   #0,%d0
        move.b  (%a0)+,%d0
        beq.s   9f
        cmpi.b  #'a',%d0
        bcs.s   2f
        cmpi.b  #'z',%d0
        bhi.s   2f
        subi.b  #32,%d0
2:      subi.w  #32,%d0
        move.w  %d0,VDP_DATA
        bra.s   1b
9:      movem.l (%sp)+,%d0-%d2
        rts
SetVRAMW:                                   | d0.w = VRAM address (< 0x10000)
        movem.l %d0-%d1,-(%sp)
        moveq   #0,%d1
        move.w  %d0,%d1
        andi.w  #0x3FFF,%d0
        ori.w   #0x4000,%d0
        swap    %d0
        rol.w   #2,%d1
        andi.w  #3,%d1
        move.w  %d1,%d0
        move.l  %d0,VDP_CTRL
        movem.l (%sp)+,%d0-%d1
        rts
| d2.l printed in decimal, 8 digits, right aligned, at d0,d1
PrintDec:
        movem.l %d0-%d4/%a0,-(%sp)
        lea     LINEBUF+16,%a0
        clr.b   (%a0)
        moveq   #7,%d4
1:      moveq   #10,%d3                     | d2 = d2 / 10, d3 = digit
        bsr.w   Div32R                      | d2 = quotient, d3 = remainder
        addi.b  #'0',%d3
        move.b  %d3,-(%a0)
        tst.l   %d2
        dbeq    %d4,1b
        bra.s   3f
2:      move.b  #' ',-(%a0)
3:      dbf     %d4,2b
        movem.l (%sp)+,%d0-%d4
        movem.l %d0-%d1,-(%sp)
        bsr.w   Print
        movem.l (%sp)+,%d0-%d1
        movea.l (%sp)+,%a0
        rts
| d2.l = value x100 -> "nnnn.nn"
PrintCents:
        movem.l %d0-%d4/%a0,-(%sp)
        lea     LINEBUF+32,%a0
        clr.b   (%a0)
        moveq   #10,%d3
        bsr.w   Div32R
        addi.b  #'0',%d3
        move.b  %d3,-(%a0)
        moveq   #10,%d3
        bsr.w   Div32R
        addi.b  #'0',%d3
        move.b  %d3,-(%a0)
        move.b  #'.',-(%a0)
1:      moveq   #10,%d3
        bsr.w   Div32R
        addi.b  #'0',%d3
        move.b  %d3,-(%a0)
        tst.l   %d2
        bne.s   1b
        move.l  (%sp),%d0
        move.l  4(%sp),%d1
        bsr.w   Print
        lea     S_HZ(%pc),%a0
        bsr.w   PrintAfter
        movem.l (%sp)+,%d0-%d4/%a0
        rts
PrintAfter:                                 | continue at the VDP address already set
1:      moveq   #0,%d0
        move.b  (%a0)+,%d0
        beq.s   9f
        subi.w  #32,%d0
        move.w  %d0,VDP_DATA
        bra.s   1b
9:      rts
PrintHex4:
        movem.l %d0-%d4/%a0,-(%sp)
        lea     LINEBUF+48,%a0
        clr.b   (%a0)
        moveq   #3,%d4
1:      move.b  %d2,%d3
        andi.b  #0x0F,%d3
        addi.b  #'0',%d3
        cmpi.b  #'9',%d3
        bls.s   2f
        addq.b  #7,%d3
2:      move.b  %d3,-(%a0)
        lsr.l   #4,%d2
        dbf     %d4,1b
        movem.l (%sp)+,%d0-%d4
        movem.l %d0-%d1,-(%sp)
        bsr.w   Print
        movem.l (%sp)+,%d0-%d1
        movea.l (%sp)+,%a0
        rts
| Div32: d2 = d2 / d3 (unsigned 32-bit). Div32R: also d3 = remainder.
Mul32x16:                                   | d2.l = d2.l * d1.w (result < 2^32)
        movem.l %d0/%d3,-(%sp)
        move.l  %d2,%d3
        swap    %d3
        mulu    %d1,%d3                     | high word x k
        swap    %d3
        clr.w   %d3
        mulu    %d1,%d2                     | low word x k
        add.l   %d3,%d2
        movem.l (%sp)+,%d0/%d3
        rts
Div32:  move.l  %d3,-(%sp)
        bsr.s   Div32R
        move.l  (%sp)+,%d3
        rts
Div32R: movem.l %d0-%d1,-(%sp)
        moveq   #0,%d0                      | remainder
        moveq   #31,%d1
1:      add.l   %d2,%d2
        addx.l  %d0,%d0
        cmp.l   %d3,%d0
        bcs.s   2f
        sub.l   %d3,%d0
        addq.l  #1,%d2
2:      dbf     %d1,1b
        move.l  %d0,%d3
        movem.l (%sp)+,%d0-%d1
        rts

| --------------------------------------------------------------- VDP setup
ClearVRAM:
        move.l  #0x40000000,VDP_CTRL
        move.w  #0x7FFF,%d0
1:      move.w  #0,VDP_DATA
        dbf     %d0,1b
        move.l  #0x40000010,VDP_CTRL        | VSRAM
        moveq   #39,%d0
2:      move.w  #0,VDP_DATA
        dbf     %d0,2b
        rts
LoadFont:
        move.l  #0x40000000,VDP_CTRL        | tiles 0-95 = ASCII 32-127
        lea     FONT(%pc),%a0
        move.w  #(96*32/2)-1,%d0
1:      move.w  (%a0)+,VDP_DATA
        dbf     %d0,1b
        moveq   #1,%d1                      | tiles 96-110: solid colour 1-15
2:      move.w  %d1,%d2
        mulu    #0x1111,%d2
        moveq   #15,%d0
3:      move.w  %d2,VDP_DATA
        dbf     %d0,3b
        addq.w  #1,%d1
        cmpi.w  #16,%d1
        bne.s   2b
        rts
InitCRAM:
        move.l  #0xC0000000,VDP_CTRL
        lea     PAL0(%pc),%a0
        moveq   #31,%d0
1:      move.w  (%a0)+,VDP_DATA
        dbf     %d0,1b
        rts
PAL0:   .word   0x0000,0x0EEE,0x00EE,0x0E00,0,0,0,0,0,0,0,0,0,0,0,0
        .word   0x0000,0x0222,0x0444,0x0666,0x0888,0x0AAA,0x0CCC,0x0EEE
        .word   0x0222,0x0444,0x0666,0x0888,0x0AAA,0x0CCC,0x0EEE,0x0EEE

| --------------------------------------------------------------- exceptions
Exc2:   moveq   #2,%d7
        bra.s   Exc
Exc3:   moveq   #3,%d7
        bra.s   Exc
Exc4:   moveq   #4,%d7
        bra.s   Exc
Exc5:   moveq   #5,%d7
        bra.s   Exc
Exc6:   moveq   #6,%d7
        bra.s   Exc
Exc7:   moveq   #7,%d7
        bra.s   Exc
Exc8:   moveq   #8,%d7
        bra.s   Exc
Exc9:   moveq   #9,%d7
        bra.s   Exc
Exc10:  moveq   #10,%d7
        bra.s   Exc
Exc11:  moveq   #11,%d7
        bra.s   Exc
ExcX:   moveq   #0,%d7
Exc:    move.w  #0x2700,%sr
        move.w  #0x8004,VDP_CTRL
        moveq   #2,%d0
        moveq   #20,%d1
        lea     S_EXC(%pc),%a0
        bsr.w   Print
        moveq   #0,%d2
        move.w  %d7,%d2
        moveq   #20,%d0
        moveq   #20,%d1
        bsr.w   PrintHex4
1:      bra.s   1b

| --------------------------------------------------------------- strings
S_TITLE: .asciz "COSMO FIGHTER MD - DIAGNOSTICO V0.05"
S_NTSC: .asciz  "CONSOLA: NTSC 60 HZ"
S_PALS: .asciz  "CONSOLA: PAL 50 HZ "
S_VER:  .asciz  "REG. VERSION:"
S_SP:   .asciz  " "
S_ARROW: .asciz ">"
S_HELP: .asciz  "ARRIBA/ABAJO + A: PRUEBA   B: VOLVER"
S_LAST: .asciz  "ULTIMA VOZ:"
S_PLAY: .asciz  "REPRODUCIENDO TONO 10 S..."
S_DONE: .asciz  "TERMINADO (B: VOLVER)     "
S_FRAMES: .asciz "FOTOGRAMAS:"
S_RATE: .asciz  "FRECUENCIA:"
S_HZ:   .asciz  " HZ (8000)"
S_DMA:  .asciz  "DMA HECHAS:"
S_DMAERR: .asciz "ERRORES VRAM:"
S_HGRP: .asciz  "GRUPO (IZQ/DER):"
S_SPLIT: .asciz "LINEA (ARR/ABA):"
S_HOVR: .asciz  "GRUPOS FUERA DE HBLANK:"
S_OK:   .asciz  "OK  "
S_FAIL: .asciz  "FALLO"
S_STAT: .asciz  "ESTADO VDP:"
S_TONE: .asciz  "TONO (IZQ/DER), HZ:"
S_COLD: .asciz  "FRIO:"
S_RST:  .asciz  " RESET:"
S_NTST: .asciz  " TEST:"
S_ERRS: .asciz  " VRAM:"
S_PHB:  .asciz  " HB:"
S_FIFO: .asciz  "FIFO LLENA VISTA:"
S_YES:  .asciz  "SI"
S_NO:   .asciz  "NO"
S_PAD1: .asciz  "PAD1"
S_PAD2: .asciz  "PAD2"
S_NONE: .asciz  "--"
S_3B:   .asciz  "3B"
S_6B:   .asciz  "6B"
S_EXC:  .asciz  "EXCEPCION, VECTOR:"
        .even
MENU:   .ascii  "1 VOZ (TONO)                   \0"
        .ascii  "2 VOZ + DMA SIN PROTECCION     \0"
        .ascii  "3 VOZ + DMA PROTEGIDA + 64 YM  \0"
        .ascii  "4 VOZ + DMA + MUSICA COLA Z80  \0"
        .ascii  "5 VOZ + DMA + MUSICA BUSREQ    \0"
        .ascii  "6 HBLANK CRAM (GRUPOS 1-8)     \0"
        .ascii  "7 VDP (VRAM CRAM VSRAM DMA FIFO\0"
        .even
FONT:   .incbin "font.bin"
        .even
| per rate: N.l, image (0 queue YMQ=1, 1 no queue), 0, DLY/FRAC NTSC, DLY/FRAC PAL, rate.w
TONES:  .include "tones.inc"
        .even
Z80Q:   .incbin "z80q.bin"
Z80N:   .incbin "z80n.bin"

        .org    PATTERN
        .incbin "pattern.bin"
        .org    TONE
        .incbin "tone.bin"
        .org    0x7FFFE
        .word   0
