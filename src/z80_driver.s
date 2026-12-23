; ---------------------------------------------------------------------------
;  CosmoFighter MD - Z80 sample player (replaces the arcade uPD7759)
;  Assembled with GNU binutils (z80-unknown-coff-as), loaded by MD_Reset into
;  Z80 RAM 0x0000-0x1FFF (the 68000 copies the whole 8 KiB image).
;
;  Data: original uPD7759 samples decoded offline (tools/upd7759_extract.py,
;  bit-exact port of MAME's decoder) to 8-bit unsigned PCM at 8000 Hz (the
;  ADPCM rate of every sample in epr-17176), stored in the 68000 ROM and read
;  through the Z80 bank window 0x8000-0xFFFF.
;
;  Timing: paced by the VDP V counter (0x7F08), so 68000 bus requests do not
;  slow the voice down: each new scanline adds STEP/256 of a sample period;
;  the 68000 writes STEP at boot for the data rate (v0.04: 7850 Hz data =
;  exactly 2 NTSC lines per sample, STEP 128; 15700 Hz data = 1 line, STEP 0).
;  Up to 8 lines missed during a bus request are caught up.
;
;  YM2612 sharing: the 68000 still writes the FM/PSG music itself (busreq per
;  write) and, before releasing the bus, writes LATCH back to 0xA04000, so a
;  DAC data write the Z80 had pending never lands in a music register.  The
;  Z80 enables the DAC (reg 0x2B) only while a sample plays; FM channel 6 is
;  silent during that time (hardware limit, documented).
;
;  Mailbox (written by the 68000 with the bus held):
;    CMD    0       idle
;           1..32   play sample (index+1) from TABLE
;           0x80    stop
;    STATUS 0/1     playing (the 68000 turns it into uPD /BUSY)
; ---------------------------------------------------------------------------
        .equ    YM_A0,  0x4000
        .equ    YM_D0,  0x4001
        .equ    BANKREG, 0x6000
        .equ    VCOUNT, 0x7f08

        .ifndef YMQ
        .equ    YMQ, 0
        .endif
        .ifndef EXPERIMENT
        .equ    EXPERIMENT, 0
        .endif
        .equ    CMD,    0x1f00
        .equ    STATUS, 0x1f01
        .equ    LATCH,  0x1f02
        .equ    ACC,    0x1f03
        .equ    OLDV,   0x1f04
        .equ    STEP,   0x1f05
        .equ    PTR,    0x1f06
        .equ    LEN,    0x1f08
        .equ    LENH,   0x1f0a
        .equ    BANK,   0x1f0b
        .equ    DLY,    0x1f0c              ; timed player (v0.04)
        .equ    FRAC,   0x1f0d
        .equ    QW,     0x1f0e              ; v0.05 YM queue: write index (68000)
        .equ    QR,     0x1f0f              ;                 read index (Z80)
        .equ    QBUF,   0x1000              ; 128 x (port 0/2, reg, data, -)
        .equ    TABLE,  0x1f10              ; 32 x (addr lo, mid, hi, len lo, mid, hi)

        .org    0
start:
        di
        im      1
        ld      sp, 0x1ff0
        xor     a
        ld      (STATUS), a
        ld      (ACC), a
        ld      (QR), a                     ; (QW is cleared by the 68000 before the reset)
        ld      a, 0x2a
        ld      (LATCH), a
        ld      (YM_A0), a
main:
        ld      a, (CMD)
        or      a
        jp      nz, command
        .if YMQ
        call    qone                        ; idle: one queued YM write (if any)
        .endif
        ld      a, (STATUS)                 ; idle: stay off the 68000 bus (no V counter reads)
        or      a
        jr      z, main
        .if PACE_TIMED
        ld      hl, (PTR)
        ld      de, (LEN)
        ld      c, 0
        jp      tloop
        .endif
        ld      a, (OLDV)
        ld      c, a                        ; C = last V counter seen
; v0.04: tight wait for the next scan line (29 T-states per poll, ~8 us), then
; output at once: the DAC write follows the line change by a fixed delay, so
; with STEP = 128 (2 lines per sample) or 0 (every line) there is no jitter.
play:
        ld      a, (VCOUNT)
        cp      c
        jr      z, play
        ld      b, a
        sub     c
        ld      c, b
        cp      9
        jr      c, 1f
        ld      a, 1                        ; frame wrap / long stall: count one line
1:      ld      b, a
2:      ld      a, (STEP)
        or      a
        jr      z, 3f                       ; STEP 0: one sample per line
        ld      hl, ACC
        add     a, (hl)
        ld      (hl), a
        jr      nc, 4f
3:      call    out_sample
4:      djnz    2b
        ld      a, c
        ld      (OLDV), a
        ld      a, (CMD)
        or      a
        jp      nz, command
        ld      a, (STATUS)
        or      a
        jr      nz, play
        jp      main

.if PACE_TIMED
; ---------------------------------------------------------------------------
; v0.04 timed player: one sample every 168 + 13*DLY (+12 when the FRAC
; accumulator carries) T-states, counted instruction by instruction below
; (+ the wait states of the 68000-bus read, ~3 T).  No V counter polling, so
; no extra 68000 bus accesses and no line-quantised jitter.  The 68000 writes
; DLY/FRAC at boot for the region (NTSC 3.579545 MHz, PAL 3.546895 MHz).
; HL = data pointer in the bank window, DE = remaining count (low 16 bits),
; C = fraction accumulator.
; ---------------------------------------------------------------------------
tloop:
        ld      a, (hl)                     ; 7 (+ 68000 bus wait)
        .if EXPERIMENT == 7
        ld      a, 0x80                     ; test only: silent DAC (music-only audio, ducking measurement)
        .endif
        ld      (YM_D0), a                  ; 13
        inc     hl                          ; 6
        ld      a, h                        ; 4
        or      l                           ; 4
        jp      z, tbank                    ; 10
tb_ret:
        ld      a, d                        ; 4
        or      e                           ; 4
        jp      z, tborrow                  ; 10
tw_ret:
        dec     de                          ; 6
        ld      a, d                        ; 4
        or      e                           ; 4
        jp      z, tzero                    ; 10
tz_ret:
        ld      a, (CMD)                    ; 13
        or      a                           ; 4
        jp      nz, tcmd                    ; 10
        .if YMQ
        ld      a, (QR)                     ; 13  v0.05: queued YM write?
        ld      b, a                        ; 4
        ld      a, (QW)                     ; 13
        cp      b                           ; 4
        jp      nz, tq                      ; 10
        nop                                 ; 4
        nop                                 ; 4   (52 T = 4 x 13: DLY is 4 lower, see Makefile)
        .endif
        ld      a, (FRAC)                   ; 13
        add     a, c                        ; 4
        ld      c, a                        ; 4
        ld      a, (DLY)                    ; 13
        jr      nc, 1f                      ; 12 / 7
        inc     a                           ; 4  (carry path: +12 T in all)
1:      ld      b, a                        ; 4
2:      djnz    2b                          ; 13 * (DLY - 1) + 8
        jp      tloop                       ; 10
        .if YMQ
; one queued YM write inside the sample period, then a delay shortened by
; QCOST loops of 13 T (the write itself takes their place)
tq:     exx
        call    qwrite
        exx
        ld      a, (FRAC)
        add     a, c
        ld      c, a
        ld      a, (DLY)
        jr      nc, 1f
        inc     a
1:      sub     QCOST
        jr      z, 2f
        jr      nc, 3f
2:      ld      a, 1
3:      ld      b, a
4:      djnz    4b
        jp      tloop
        .endif
tbank:  ld      hl, 0x8000                  ; next 32 KiB bank
        ld      a, (BANK)
        inc     a
        ld      (BANK), a
        push    bc
        push    de
        call    setbank
        pop     de
        pop     bc
        ld      hl, 0x8000
        jp      tb_ret
tborrow:
        ld      a, (LENH)
        dec     a
        ld      (LENH), a
        jp      tw_ret
tzero:  ld      a, (LENH)
        or      a
        jp      nz, tz_ret
        call    stop                        ; end of sample
        jp      main
tcmd:   ld      (PTR), hl                   ; keep the position if the command is ignored
        ld      (LEN), de
        jp      command
.endif

; one PCM byte to the DAC; keeps B
out_sample:
        ld      a, (STATUS)
        or      a
        ret     z
        ld      hl, (PTR)
        ld      a, (hl)
        ld      (YM_D0), a
        inc     hl
        ld      a, h
        or      l
        jr      nz, 3f
        ld      hl, 0x8000                  ; next 32 KiB bank
        ld      a, (BANK)
        inc     a
        ld      (BANK), a
        push    bc
        push    hl
        call    setbank
        pop     hl
        pop     bc                          ; (keeps B = lines left, C = V counter)
3:      ld      (PTR), hl
        ld      hl, (LEN)                   ; 24-bit remaining count - 1
        ld      a, h
        or      l
        jr      nz, 4f
        ld      a, (LENH)
        dec     a
        ld      (LENH), a
4:      dec     hl
        ld      (LEN), hl
        ld      a, h
        or      l
        ret     nz
        ld      a, (LENH)
        or      a
        ret     nz
stop:
        xor     a
        ld      (STATUS), a
        ld      a, 0x2b                     ; DAC off: FM channel 6 audible again
        ld      (LATCH), a
        ld      (YM_A0), a
        xor     a
        ld      (YM_D0), a
        call    ymwait                      ; v0.04.1: no address write while the YM2612 is busy
        ld      a, 0x2a
        ld      (LATCH), a
        ld      (YM_A0), a
        ret

        .if YMQ
        .equ    QCOST, 21                   ; qwrite path = 274 T more than the empty path
; qone: one queued write if the queue is not empty.  qwrite: queue known not
; empty.  Entry QR at QBUF + 4*QR: port (0 = part I, 2 = part II), register,
; data.  Every YM access waits for busy; the address goes back to 0x2A (DAC)
; so the player's next data write lands in the DAC.  Uses AF, BC, DE, HL.
qone:   ld      a, (QR)
        ld      b, a
        ld      a, (QW)
        cp      b
        ret     z
qwrite: ld      a, (QR)
        ld      b, a
        add     a, a
        add     a, a
        ld      l, a
        ld      a, b
        rlca
        rlca
        and     3
        add     a, QBUF >> 8
        ld      h, a
        ld      e, (hl)                     ; port offset
        ld      d, YM_A0 >> 8
        inc     hl
        ld      c, (hl)                     ; register
        inc     hl
        ld      l, (hl)                     ; data
        .if EXPERIMENT == 9
        jr      3f                          ; test only: consume the queue, no YM access
        .endif
1:      ld      a, (YM_A0)
        rlca
        jr      c, 1b
        ld      a, c
        ld      (de), a
        inc     e
        ld      a, l
        ld      (de), a
2:      ld      a, (YM_A0)
        rlca
        jr      c, 2b
        ld      a, 0x2a
        ld      (YM_A0), a
3:      ld      a, b
        inc     a
        and     127
        ld      (QR), a
        ret
        .endif

ymwait:                                     ; wait for YM2612 busy (status bit 7) to clear
        push    af
1:      ld      a, (YM_A0)
        rlca
        jr      c, 1b
        pop     af
        ret

command:
        cp      0x80
        jr      nc, cmd_stop
        cp      33
        jr      nc, cmd_done                ; out of range: ignore (uPD: idle)
        dec     a
        ld      l, a
        ld      h, 0
        add     hl, hl
        ld      d, h
        ld      e, l
        add     hl, hl
        add     hl, de                      ; x6
        ld      de, TABLE
        add     hl, de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      c, (hl)                     ; 68000 address = C:D:E
        inc     hl
        ld      a, d
        rlca
        and     1
        ld      b, a
        ld      a, c
        add     a, a
        or      b
        ld      (BANK), a                   ; address >> 15
        ld      a, d
        or      0x80
        ld      d, a
        ld      (PTR), de
        ld      e, (hl)
        inc     hl
        ld      d, (hl)
        inc     hl
        ld      a, (hl)
        ld      (LEN), de
        ld      (LENH), a
        or      d
        or      e
        jr      z, cmd_done                 ; empty sample
        ld      a, (BANK)
        call    setbank
        ld      a, 0x2b                     ; DAC on
        ld      (LATCH), a
        ld      (YM_A0), a
        ld      a, 0x80
        ld      (YM_D0), a
        call    ymwait
        ld      a, 0x2a
        ld      (LATCH), a
        ld      (YM_A0), a
        ld      a, (VCOUNT)
        ld      (OLDV), a
        ld      a, 1
        ld      (STATUS), a
        jr      cmd_done
cmd_stop:
        call    stop
cmd_done:
        xor     a
        ld      (CMD), a
        jp      main

; A = 68000 address bits 15-22 (bit 23 = 0)
setbank:
        ld      hl, BANKREG
        ld      b, 8
5:      ld      (hl), a
        rrca
        djnz    5b
        ld      (hl), 0
        ret

        .org    TABLE
        .include "z80_table.inc"
