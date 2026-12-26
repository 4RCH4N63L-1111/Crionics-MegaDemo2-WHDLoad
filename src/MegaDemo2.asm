;*---------------------------------------------------------------------------
;  :Program.	MegaDemo2.asm
;  :Contents.	Slave for "MegaDemo 2" by Crionics (Silents/Red Sector copy
;		party, 29.6.1990; 2nd at Amiga Conference 1990)
;  :Author.	4RCH4N63L-1111
;  :Version.	1.0
;  :History.	1.0 initial release
;  :Requires.	WHDLoad 10+, disk image "disk.1" (901120 bytes)
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	vasmm68k_mot -Fhunkexe -nosym -o MegaDemo2.slave MegaDemo2.asm
;---------------------------------------------------------------------------*
;
; How the original disk works (all addresses absolute, chip RAM only):
;
;  bootblock	trackdisk: disk $59600-$5d800 -> $70000 (the "MEGA DEMO
;		LOADING" picture, 5 planes of $d20 bytes + 32 colours, shown
;		with a copper list in the bootblock), then disk $1600-$32600
;		-> $20000, jmp $50000
;  $50000	copies $20000-$50000 to $500, jmp $500 (the menu, "loader
;		intro" by Murphy: vector cube, text writer, music by Blazer)
;  menu		three rows chosen with the mouse, left button starts one.
;		Own MFM trackloader at $5506: a0 = dest, d0 = first track
;		(cyl*2+side), d1 = number of tracks; ByteKiller at $4e1e.
;		  row 1 Noia Demo	  tracks $8a+$14 -> $1b000, decrunch to
;					  $1c000-$57d00, jsr $47930
;		  row 2 Pigs in Space	  tracks $2f+$11 -> $40000, decrunch to
;					  $50000-$7f000, jsr $50000
;		  row 3 Madonna end demo  tracks $44+$3d -> $7ff4, decrunch to
;					  $8000-$7ff00, jsr $3e218; on return
;					  the menu reloads tracks $24+$a (its
;					  own code it overwrote) at $4b22
;		Every part returns to the menu with the left mouse button.
;
; Patches:
;  - trackloader replaced by resload_DiskLoad
;  - the menu's line clipper ($2f8a) writes the operand of the jmp right
;    after it; 68020+ prefetch ran the stale jmp $0: now push + rts
;  - every INTENA write that would switch off PORTS keeps it on, and a level 2
;    handler in the slave acknowledges the keyboard and checks the quit key
;  - main loop raster waits compare only the low 8 bits of the line, so fast
;    CPUs ran some loops twice per frame: 9-bit waits (see _rwait)
;  - Noia $50000: CPU blits are kept out of the copper's blitter window on
;    68020+ (_bltguard, _edgecall)
;  - music players: byte writes to AUDxVOL and dbra DMA delays (_setvol,
;    _dw7/_dw11/_dmaon)
;  - Pigs: the line drawer's first pixel address had garbage in its top
;    byte (access fault on 040/060, see _pigeor)
;  - Noia $50000: a second, fixed copper WAIT in front of the WAIT that
;    follows the copper's blits, which went through early with some
;    blitter timings (doubled bar, mirrored picture; see _copnops)
;  - stars that took their positions from the beam get a 68000-like beam
;    value on 68020+ (_rndstar), else they start in diagonal lines
;  - interrupts are masked around resload_DiskLoad (_loader)
;  - Noia bobs: copper DDFSTRT $32 -> $30. OCS/ECS fetch the same 22 words
;    either way (pixel-identical), AGA fetched the first plane wrongly
;    (blue garbage lines on every A1200/A4000)
;  - each load waits a few frames, as the menu expects a slow floppy
;---------------------------------------------------------------------------*

	INCDIR	Includes:
	INCLUDE	whdload.i
	INCLUDE	whdmacros.i

CHIPMEMSIZE	= $80000
	IFD	MEASURE
NEEDEXP		= 1
	ENDC
	IFD	MEASCOP
NEEDEXP		= 1
	ENDC
	IFD	LOGNEW
NEEDEXP		= 1
	ENDC
	IFD	BLTLEN
NEEDEXP		= 1
	ENDC
	IFD	NEEDEXP
EXPMEMSIZE	= $40000		;test builds: measurement logs
	ELSE
EXPMEMSIZE	= 0
	ENDC
INTENA_OFF	= $0008			;PORTS bit we must never clear
BOOT_FRAMES	= 250		;show the loading picture for 5 s (PAL), as
				;the floppy load of the menu took about that

;============================================================================

_base		SLAVE_HEADER			;ws_Security + ws_ID
		dc.w	10			;ws_Version
		dc.w	WHDLF_Disk|WHDLF_NoError|WHDLF_EmulTrap|WHDLF_ClearMem	;ws_flags
		dc.l	CHIPMEMSIZE		;ws_BaseMemSize
		dc.l	0			;ws_ExecInstall
		dc.w	_start-_base		;ws_GameLoader
		dc.w	0			;ws_CurrentDir
		dc.w	0			;ws_DontCache
_keydebug	dc.b	0			;ws_keydebug
_keyexit	dc.b	$59			;ws_keyexit = F10
_expmem		dc.l	EXPMEMSIZE		;ws_ExpMem
		dc.w	_name-_base		;ws_name
		dc.w	_copy-_base		;ws_copy
		dc.w	_info-_base		;ws_info

;============================================================================

_name		dc.b	"MegaDemo 2",0
_copy		dc.b	"1990 Crionics",0
_info		dc.b	"installed by 4RCH4N63L-1111",10
		dc.b	"Version 1.0 (26.12.2026)",0
		EVEN

_resload	dc.l	0
_ctrltags	dc.l	$88000000		;WHDLTAG_ATTNFLAGS_GET
		dc.w	0
_attn		dc.w	0			;AttnFlags (low word of the long)
		dc.l	0			;TAG_DONE

;============================================================================
; entry: a0 = resload base, supervisor mode

_start		lea	_resload(pc),a1
		move.l	a0,(a1)
		move.l	a0,a2
		lea	_ctrltags(pc),a0	;CPU type (_noia's blitter guards)
		jsr	resload_Control(a2)

	;keyboard: our level 2 handler, CIA-A serial port interrupt on
		lea	_level2(pc),a0
		move.l	a0,$68.w
		lea	$bfe001,a1
		move.b	#$7f,$d00(a1)		;CIA-A ICR: all off
		tst.b	$d00(a1)
		and.b	#$bf,$e00(a1)		;CRA: serial port input
		move.b	#$88,$d00(a1)		;CIA-A ICR: SP on
	IFD	DUMPTICKS
		move.b	#$ff,$600(a1)		;test builds: timer B continuous,
		move.b	#$ff,$700(a1)		;longest period (~92 ms), dump with
		move.b	#$11,$f00(a1)		;TDREASON_DEBUG after DUMPTICKS
		move.b	#$82,$d00(a1)		;ICR: TB on
	ENDC
		move.w	#$7fff,$dff09c
		move.w	#$c000|INTENA_OFF,$dff09a

	;caches off: the parts are 1990 68000 code (self-modifying in places)
		moveq	#0,d0			;new CACR bits
		move.l	#$101,d1		;mask: CACRF_EnableI|CACRF_EnableD
		move.l	_resload(pc),a2
		jsr	resload_SetCACR(a2)

	;what the bootblock does: loading picture, then the menu
		move.l	#$59600,d0
		move.l	#$4200,d1
		moveq	#1,d2
		lea	$70000,a0
		move.l	_resload(pc),a2
		jsr	resload_DiskLoad(a2)
		move.l	#0,d0			;bootblock: copper list template
		move.l	#$400,d1
		moveq	#1,d2
		lea	$75000,a0
		jsr	resload_DiskLoad(a2)
		bsr	_bootpic
		move.l	#$1600,d0
		move.l	#$31000,d1
		moveq	#1,d2
		lea	$20000,a0
		move.l	_resload(pc),a2
		jsr	resload_DiskLoad(a2)
		move.w	#BOOT_FRAMES-1,d0
.frame		bsr	_vwff
		dbf	d0,.frame

	;what $50000 does
		move.l	#$5003e,$dff080		;blank copper list
		clr.w	$dff088
		move.w	#$7fff-INTENA_OFF,$dff09a
		move.w	#$7fff,$dff09c
		lea	$20000,a0
		lea	$500.w,a1
		move.l	#$bfff,d7
.copy		move.l	(a0)+,(a1)+
		dbf	d7,.copy

		cmp.l	#$4eb90004,$4a1e	;jsr $47930 (Noia)
		bne	_wrongver
		cmp.l	#$61000b74,$4990	;bsr $5506
		bne	_wrongver
		move.w	#$4ef9,$5506		;trackloader -> jmp _loader
		pea	_loader(pc)
		move.l	(a7)+,$5508
		move.w	#$7fff-INTENA_OFF,$508
		move.w	#$7fff-INTENA_OFF,$4a36
		move.w	#$7fff-INTENA_OFF,$4b24
		move.w	#$7fff-INTENA_OFF,$4c98
	;the line clipper writes a jump table entry into the operand of the
	;jmp $0.l straight after it; a 68020+ has already prefetched that
	;operand and jumps to 0. Use the table entry directly instead.
		cmp.l	#$23d60000,$2f8a	;move.l (a6),$2f92 / jmp $0.l
		bne	_wrongver
		move.l	#$2f164e75,$2f8a	;move.l (a6),-(a7) / rts
		lea	_pt_menu(pc),a0		;music player
		bsr	_patches
		pea	_noia(pc)		;jsr $47930
		move.l	(a7)+,$4a20
		pea	_mad(pc)		;jsr $3e218
		move.l	(a7)+,$4b08
		pea	_pigs(pc)		;jsr $50000
		move.l	(a7)+,$4c88
	IFD	SELECT
	;test builds: the left button always starts row SELECT (0-2), and
	;the menu "presses" it by itself after AUTOFIRE frames
		move.l	#$203c0000,$490c	;move.l #SELECT*4,d0 / nop
		move.l	#(SELECT*4*$10000)+$4e71,$4910
		move.w	#$4eb9,$48f6		;btst #6,$bfe001 -> jsr _autofire
		pea	_autofire(pc)
		move.l	(a7)+,$48f8
		move.w	#$4e71,$48fc
	ENDC
		bsr	_flush
		move.l	#$400,a7
		jmp	$500.w

	IFD	SELECT
	IFND	AUTOFIRE
AUTOFIRE	= 500
	ENDC
; Z set = "left button pressed": once, after AUTOFIRE calls (one per frame)
_autofire	move.l	a0,-(a7)
		lea	_afcnt(pc),a0
		tst.w	(a0)
		beq.b	.no
		subq.w	#1,(a0)			;Z when it reaches 0
		move.l	(a7)+,a0
		rts
.no		cmp.l	a7,a0			;Z clear
		move.l	(a7)+,a0
		rts
_afcnt		dc.w	AUTOFIRE
	ENDC

;----------------------------------------------------------------------------
; the bootblock's picture display: copper list at bootblock+$158 (copied to
; $75158), planes at $70000 + n*$d20, colours after the fifth plane

_bootpic	movem.l	d0-d1/d7/a0-a2,-(a7)
		lea	$75178,a2		;bplpt copper moves
		move.l	#$70000,d0
		moveq	#5-1,d7
.pl		move.w	d0,6(a2)
		swap	d0
		move.w	d0,2(a2)
		swap	d0
		add.l	#$d20,d0
		addq.l	#8,a2
		dbf	d7,.pl
		move.l	d0,a0			;colours
		lea	$751a0,a2
		moveq	#32-1,d7
.col		move.w	(a0)+,2(a2)
		addq.l	#4,a2
		dbf	d7,.col
		bsr	_vwff
		move.l	#$75158,$dff080
		move.w	#$83e0,$dff096		;bootblock: $81e0 (DMAEN was on under the OS)
		movem.l	(a7)+,d0-d1/d7/a0-a2
		rts

;----------------------------------------------------------------------------
; replacement for the trackloader at $5506
; a0 = destination, d0 = first track (cylinder*2+side), d1 = number of tracks

; The original seeks and reads for seconds while the menu's interrupt runs on.
; The menu relies on that: before Noia it moves its screens away ($4948) but
; still erases its last two frames' vector lines in the old place (where
; Noia is loaded); before Madonna its new copper list only starts at the
; next frame, so its interrupt can run once more (from code being loaded
; over). Let a few frames pass before the instant load.
LOAD_FRAMES	= 5

_loader		movem.l	d0-d7/a0-a6,-(a7)
		moveq	#LOAD_FRAMES-1,d7
.settle		bsr	_vwff
		dbf	d7,.settle
		and.l	#$ffff,d0
		and.l	#$ffff,d1
		mulu	#$1600,d0		;disk offset
		mulu	#$1600,d1		;length
		moveq	#1,d2
		move.l	_resload(pc),a2
		move.w	sr,-(a7)
		ori.w	#$700,sr
		jsr	resload_DiskLoad(a2)	;(an interrupt inside the resload
		move.w	(a7)+,sr		;call reached the menu's level 1
						;handler with IMASK 7: it then
						;waits for a level 3 forever)
						;move.w (a7)+,sr
		movem.l	(a7)+,d0-d7/a0-a6
		rts

;----------------------------------------------------------------------------
; Noia Demo at $1c000-$57d00, entry $47930

	IFD	CHKBOB
; test builds: bobs sub-part, at the blitter wait before each bob blit
; ($249a2): abort if the operands written into the blit code are not
; from the size table (size 0 or other modulos)
_chkbob		tst.w	$249de
		beq.b	.bad
		cmp.l	#$3a00ba,$249c4
		beq.b	.m1
		cmp.l	#$3c00bc,$249c4
		bne.b	.bad
.m1		cmp.l	#$ba003a,$249cc
		beq.b	.m2
		cmp.l	#$bc003c,$249cc
		bne.b	.bad
.m2		cmp.l	#$24f1e,a4		;A: masks
		bcs.b	.bad
		cmp.l	#$2971e,a4
		bcc.b	.bad
		cmp.l	#$2971e,a5		;B: images
		bcs.b	.bad
		cmp.l	#$2e000,a5
		bcc.b	.bad
		cmp.l	#$60f08,d0		;C/D: screen
		bcs.b	.bad
		cmp.l	#$76b08,d0
		bcs.b	.ok
.bad		pea	0.w
		pea	$249a2
		pea	TDREASON_DEBUG
		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts
.ok		tst.b	$dff002
.w		btst	#6,$dff002
		bne.b	.w
		rts
	ENDC

_noia
	IFD	STOPBOB
		move.w	#$4eb9,$24222		;test builds: freeze bobs at pass n
		pea	_stopbob(pc)
		move.l	(a7)+,$24224
	ENDC
	IFD	CHKBOB
		move.w	#$4eb9,$249a2
		pea	_chkbob(pc)
		move.l	(a7)+,$249a4
		move.w	#$4e71,$249a8
	ENDC
	IFD	DUMPNOIA
		pea	0.w			;test builds: dump before Noia
		pea	_noia(pc)
		pea	TDREASON_DEBUG
		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts
	ENDC
		move.w	#$7fff-INTENA_OFF,$1dbea
		move.w	#$7fff-INTENA_OFF,$1dc30
		move.w	#$7fff-INTENA_OFF,$21f72
		move.w	#$7fff-INTENA_OFF,$21fb8
		move.w	#$7fff-INTENA_OFF,$31b7a
		move.w	#$7fff-INTENA_OFF,$31bb0
		lea	_rw_noia(pc),a0
		bsr	_setwaits
		lea	_pt_noia(pc),a0
		bsr	_patches
		cmp.l	#$00920032,$24e3e	;bobs copper: DDFSTRT $32
		bne	_wrongver
		move.w	#$0030,$24e40		;OCS fetches it as $30, AGA does not
		bsr	_copnops
		move.w	_attn(pc),d0
		btst	#1,d0			;AFB_68020
		beq.b	.noguard		;68000/010: no race, keep its speed
	IFND	NOGUARD
		lea	_bg_noia(pc),a0
		bsr	_setguards
	ENDC
	IFND	NOEDGE
		cmp.l	#$61000422,$5003a	;bsr.w $5045e
		bne	_wrongver
		cmp.l	#$6100026a,$5003e	;bsr.w $502aa
		bne	_wrongver
		move.w	#$4eb9,$5003a
		pea	_edgecall(pc)
		move.l	(a7)+,$5003c
		move.w	#$4e71,$50040
	ENDC
		lea	$2463c,a0		;bobs part stars
		bsr	_patchstar
		lea	$2ee9e,a0		;pyramid/cube part stars
		bsr	_patchstar
.noguard
		bsr	_flush
		jmp	$47930

;----------------------------------------------------------------------------
; Pigs in Space at $50000-$7f000, entry $50000

_pigs		move.w	#$7fff-INTENA_OFF,$50028
		move.w	#$7fff-INTENA_OFF,$500d2
		lea	_rw_pigs(pc),a0
		bsr	_setwaits
		lea	_pt_pigs(pc),a0
		bsr	_patches
		cmp.l	#$bb754800,$50f6e	;eor.w d5,(a5,d4.l)
		bne	_wrongver
		cmp.l	#$29400040,$50f72	;move.l d0,$40(a4)
		bne	_wrongver
		move.w	#$4eb9,$50f6e
		pea	_pigeor(pc)
		move.l	(a7)+,$50f70
		move.w	#$4e71,$50f74
		bsr	_flush
		jmp	$50000

; Pigs line drawer, first pixel: the offset in d4 can carry garbage in its
; top byte (an endpoint swap hands over the upper word that "swap d3" left,
; then asl.l #8). 24-bit CPUs ignore it; on 32-bit ones the pixel went
; nowhere, and through WHDLoad's MMU (040/060) it was an access fault.
_pigeor		movem.l	d4/a0,-(a7)
		add.l	a5,d4			;a 24-bit address bus drops the
		and.l	#$00ffffff,d4		;top byte of the sum
		move.l	d4,a0
		eor.w	d5,(a0)
		movem.l	(a7)+,d4/a0
		move.l	d0,$40(a4)
		rts

;----------------------------------------------------------------------------
; Madonna end demo at $8000-$7ff00, entry $3e218

_mad		move.w	#$7fff-INTENA_OFF,$1816c
		move.w	#$7fff-INTENA_OFF,$1820e
		move.w	#$7fff-INTENA_OFF,$3e234
		move.w	#$7fff-INTENA_OFF,$3e2d4
		lea	_rw_mad(pc),a0
		bsr	_setwaits
		lea	_pt_mad(pc),a0
		bsr	_patches
		bsr	_flush
		jmp	$3e218

;============================================================================
; Main loop raster waits "cmpi.b #line,$dff006 (or $6(a6)) / bne *" are
; replaced by jsr _rwait. Table per part: dc.l address of the cmpi,
; dc.w 9-bit line. _rwait leaves the line first (a fast CPU may still be on
; it), then waits for it: once per frame on every CPU.

; a0 = table: patch every entry, remember the table for _rwait
_setwaits	movem.l	d0/a0-a2,-(a7)
		lea	_rwtab(pc),a1
		move.l	a0,(a1)
.next		move.l	(a0),d0
		beq.b	.done
		move.l	d0,a1
		cmp.w	#$0c39,(a1)		;cmpi.b #n,$xxxxxxxx.l
		beq.b	.abs
		cmp.w	#$0c2e,(a1)		;cmpi.b #n,$6(a6)
		bne	_wrongver
		lea	6(a1),a2
		bra.b	.bne
.abs		lea	8(a1),a2
.bne		cmp.b	#$66,(a2)		;bne
		bne	_wrongver
		tst.b	1(a2)
		bne.b	.short
		addq.l	#2,a2			;bne.w
.short		addq.l	#2,a2			;a2 = end of the loop
		move.w	#$4eb9,(a1)+		;jsr _rwait
		pea	_rwait(pc)
		move.l	(a7)+,(a1)+
.nop		cmp.l	a2,a1
		beq.b	.ok
		move.w	#$4e71,(a1)+
		bra.b	.nop
.ok		addq.l	#6,a0
		bra.b	.next
.done		movem.l	(a7)+,d0/a0-a2
		rts

_rwtab		dc.l	0

; replaces a raster wait: the return address identifies the table entry
_rwait		movem.l	d0-d2/a0,-(a7)
		move.l	16(a7),d0		;return address
		subq.l	#6,d0
		move.l	_rwtab(pc),a0
.find		move.l	(a0),d1
		beq	_wrongver
		cmp.l	d0,d1
		beq.b	.found
		addq.l	#6,a0
		bra.b	.find
.found		moveq	#0,d1
		move.w	4(a0),d1		;9-bit line
	IFD	DUMPAT
		cmp.l	#DUMPAT,d0		;test builds: dump on the first pass
		bne.b	.nodump			;(or the DUMPPASS'th)
	IFD	DUMPPASS
		move.l	a0,-(a7)
		lea	_dumpcnt(pc),a0
		addq.l	#1,(a0)
		cmp.l	#DUMPPASS,(a0)
		move.l	(a7)+,a0
		bne.b	.nodump
	ENDC
		pea	0.w
		move.l	d0,-(a7)
		pea	TDREASON_DEBUG
		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts
.nodump
	ENDC
	IFD	MEASURE
	;test builds: the original 8-bit wait, then log the pass
.mw		cmp.b	$dff006,d1
		bne.b	.mw
		bsr	_logpass
		movem.l	(a7)+,d0-d2/a0
		rts
	ENDC
		lsl.l	#8,d1			;as VPOSR/VHPOSR bits 16-8
.leave		move.l	$dff004,d0
		and.l	#$1ff00,d0
		cmp.l	d1,d0
		beq.b	.leave
.wait		move.l	$dff004,d0
		and.l	#$1ff00,d0
		cmp.l	d1,d0
		bne.b	.wait
	IFD	LOGNEW
		move.l	16(a7),d0		;test builds: log the new waits
		subq.l	#6,d0
		bsr	_logpass
	ENDC
	IFD	MEASCOP
		bsr	_meascop
	ENDC
		movem.l	(a7)+,d0-d2/a0
		rts

	IFD	NEEDEXP
; test builds: d0 = wait address; log address/CIA-A TOD (frame counter)
; and the 9-bit line in a ring in ExpMem (second half = lines)
_logpass	movem.l	d2/a0,-(a7)
		move.l	_expmem(pc),a0
		move.l	(a0),d2			;ring offset
		addq.l	#4,d2
		and.l	#$1fffc,d2
		bne.b	.nz
		moveq	#4,d2
.nz		move.l	d2,(a0)
	IFD	DUMPLOG
		cmp.l	#DUMPLOG*4,d2		;test builds: dump after DUMPLOG
		bne.b	.nolog			;log entries (any wait)
		pea	0.w
		move.l	d0,-(a7)
		pea	TDREASON_DEBUG
		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts
.nolog
	ENDC
		add.l	d2,a0
		move.l	d0,d2
		lsl.l	#8,d2			;low 24 bits of the address
		move.b	$bfe801,d2		;TOD low = frame counter
		move.l	d2,(a0)
		add.l	#$20000,a0		;same offset in the second half:
		move.l	$dff004,d2		;9-bit line
		lsr.l	#8,d2
		and.l	#$1ff,d2
		move.l	d2,(a0)
		movem.l	(a7)+,d2/a0
		rts
	ENDC

	IFD	MEASCOP
; test builds: after a main loop wait, watch the blitter until line $130 and
; keep, per wait, the last line it was busy (only the copper blits then) and
; the number of passes: ExpMem+$3f000, entries of address.l, line.w, count.w
_meascop	movem.l	d0-d3/a0,-(a7)
		move.l	20+4+16(a7),d0		;_rwait's return address
		subq.l	#6,d0
		moveq	#0,d3			;last busy line
.mcwrap		move.l	$dff004,d2		;waits end at $1xx: first wait for
		lsr.l	#8,d2			;the next frame
		and.l	#$1ff,d2
		cmp.w	#$100,d2
		bcc.b	.mcwrap
.mc		move.l	$dff004,d2
		lsr.l	#8,d2
		and.l	#$1ff,d2
		cmp.w	#$130,d2
		bcc.b	.mcdone
		btst	#6,$dff002
		beq.b	.mc
		move.w	d2,d3
		bra.b	.mc
.mcdone		move.l	_expmem(pc),a0
		add.l	#$3f000,a0
.mcfind		tst.l	(a0)
		beq.b	.mcnew
		cmp.l	(a0),d0
		beq.b	.mcset
		addq.l	#8,a0
		bra.b	.mcfind
.mcnew		move.l	d0,(a0)
.mcset		addq.w	#1,6(a0)
		cmp.w	4(a0),d3
		bls.b	.mcend
		move.w	d3,4(a0)		;max line
.mcend		movem.l	(a7)+,d0-d3/a0
		rts
	ENDC

; Lines measured on a 68000 (A500 timing): several loops that compare with
; $38/$30/$2c have so much work that they really sync on line $138/$130/$12c
; (the same low byte); fast CPUs caught the low line instead, which moved
; the work into the copper's blitter window (see _bltguard).
_rw_noia	dc.l	$1c01e
		dc.w	$138
		dc.l	$2001e
		dc.w	$138
		dc.l	$201f8
		dc.w	$040
		dc.l	$24216
		dc.w	$130
		dc.l	$2e02a
		dc.w	$12c
		dc.l	$47a0a
		dc.w	$0ff
		dc.l	$4ed66
		dc.w	$0ff
		dc.l	$50024
		dc.w	$138
		dc.l	$50048
		dc.w	$138
		dc.l	$502ee
		dc.w	$138
		dc.l	0

_rw_pigs	dc.l	$5028c
		dc.w	$0ff
		dc.l	$5033c
		dc.w	$0f0
		dc.l	$503c2
		dc.w	$0f0
		dc.l	0

_rw_mad		dc.l	$18330
		dc.w	$0ff
		dc.l	$18372
		dc.w	$0ff
		dc.l	$1842c
		dc.w	$0ff
		dc.l	$3e3b2
		dc.w	$0ff
		dc.l	$3ef72
		dc.w	$001
		dc.l	0

	IFD	STOPBOB
_stopbob	addq.w	#1,$24234
		cmp.w	#STOPBOB,$24234
		bne	.r
.l		bra	.l
.r		rts
	ENDC

; Noia's star inits take each star's x from the beam (move.b $7(a6),d0 /
; add.b d1,d0) with a dbra delay of d1 passes between reads: random on a
; 68000, a few even steps on a fast CPU (all stars on diagonal lines). On
; 68020+ the beam is simulated with the 68000 timing of that loop instead.
; a0 = the move.b

_patchstar	cmp.l	#$102e0007,(a0)
		bne	_wrongver
		cmp.w	#$d001,4(a0)
		bne	_wrongver
		move.w	#$4eb9,(a0)+
		pea	_rndstar(pc)
		move.l	(a7)+,(a0)
		rts

; d1 = pass count (256..1), out d0.l = byte x, as the original
_rndstar	move.l	a1,-(a7)
		lea	_beamh(pc),a1
		move.w	d1,d0
		mulu	#7,d0			;14 cycles per delay pass, plus 62
		add.w	#31,d0			;for the rest: colour clocks
		add.w	(a1),d0
.mod		cmp.w	#227,d0			;PAL line
		bcs.b	.ok
		sub.w	#227,d0
		bra.b	.mod
.ok		move.w	d0,(a1)
		add.b	d1,d0
		and.l	#$ff,d0
		move.l	(a7)+,a1
		rts

_beamh		dc.w	0

;============================================================================
; Music players (the same Soundtracker-style replay in every part):
; - the volume is written with move.b $3(a6),$8(a5): a byte write to AUDxVOL,
;   which only a 68000 puts on both halves of the data bus
; - between audio DMA off and on, and after on, the delays are dbra loops
;   (300 or 500 passes: about 7 or 11 raster lines on a 68000)
; - Pigs and Madonna write the repeat pointers right after DMA on
; Table: dc.l address, dc.l the original long there, dc.w kind (offset of
; the replacement routine from _pk), 0-ended. Each is replaced by a jsr
; (plus a nop for the 8 byte dbra delays).

PK_VOL		= _setvol-_pk		;move.b $3(a6),$8(a5) (6 bytes)
PK_DW7		= _dw7-_pk		;move.w #$12c,d0 / dbra d0,* (8 bytes)
PK_DW11		= _dw11-_pk		;move.w #$1f4,d0 / dbra d0,* (8 bytes)
PK_DMAON	= _dmaon-_pk		;move.w d0,$dff096 (6 bytes)

_pt_menu	dc.l	$aeee,$1b6e0003
		dc.w	PK_VOL
		dc.l	0
_pt_noia	dc.l	$321d6,$1b6e0003
		dc.w	PK_VOL
		dc.l	$31efe,$303c012c
		dc.w	PK_DW7
		dc.l	$31f16,$303c012c
		dc.w	PK_DW7
		dc.l	0
_pt_pigs	dc.l	$51cf6,$1b6e0003
		dc.w	PK_VOL
		dc.l	$51b34,$303c01f4
		dc.w	PK_DW11
		dc.l	$51b46,$33c000df
		dc.w	PK_DMAON
		dc.l	0
_pt_mad		dc.l	$1a740,$1b6e0003
		dc.w	PK_VOL
		dc.l	$1a56e,$303c01f4
		dc.w	PK_DW11
		dc.l	$1a580,$33c000df
		dc.w	PK_DMAON
		dc.l	0

_patches	movem.l	d0-d1/a0-a2,-(a7)
.next		move.l	(a0)+,d0
		beq.b	.done
		move.l	d0,a1
		move.l	(a0)+,d0
		cmp.l	(a1),d0
		bne	_wrongver
		swap	d0
		lea	_pk(pc),a2
		moveq	#0,d1
		move.w	(a0)+,d1
		add.l	d1,a2
		move.w	#$4eb9,(a1)+		;jsr routine.l
		move.l	a2,(a1)+
		cmp.w	#$303c,d0		;move.w #n,d0 / dbra: 8 bytes, the
		bne.b	.next			;dbra's offset word left over
		move.w	#$4e71,(a1)
		bra.b	.next
.done		movem.l	(a7)+,d0-d1/a0-a2
		rts

_pk
_setvol		move.l	d0,-(a7)
		moveq	#0,d0
		move.b	$3(a6),d0
		move.w	d0,$8(a5)
		move.l	(a7)+,d0
		rts

_dmaon		move.w	d0,$dff096
		move.l	d0,-(a7)
		move.l	d1,-(a7)
		moveq	#4,d1
		bsr.b	_lines
		move.l	(a7)+,d1
		move.l	(a7)+,d0
		rts

_dw7		move.l	d1,-(a7)
		moveq	#7,d1
		bra.b	_dwl
_dw11		move.l	d1,-(a7)
		moveq	#11,d1
_dwl		bsr.b	_lines
		move.l	(a7)+,d1
		moveq	#-1,d0			;as after the dbra
		rts

; wait for d1 raster line changes (trashes d0/d1)
_lines
.l		move.b	$dff006,d0
.w		cmp.b	$dff006,d0
		beq.b	.w
		subq.w	#1,d1
		bne.b	.l
		rts

;============================================================================
; Noia sub-part at $50000 (balls and vector cubes): the copper does blits of
; its own each frame (a clear at line $15, then a list of ball blits and two
; colour-scroll blits that sets the blitter's pointer high words, modulos and
; masks once at its start). On a 68000 the CPU's blits never fall in that
; window; on faster CPUs they do, and the copper's remaining blits then use
; the CPU's pointers: memory corruption (the cube copper list, the screens).
; The CPU's blitter waits there also wait until the beam is outside the
; copper's window (measured: blitter busy until line $58 on a 68060, $5e on
; a 68020; BG_LAST leaves a margin).

BG_FIRST	= $12			;copper window, 9-bit lines
BG_LAST		= $70

; replaces btst #14,$2(a6) / bne *-6
_bltguard	move.l	d0,-(a7)
	IFD	BLTLEN
		bsr	_bltlen
	ENDC
.again		move.l	$dff004,d0
		lsr.l	#8,d0
		and.w	#$1ff,d0
		cmp.w	#BG_FIRST,d0
		bcs.b	.out
		cmp.w	#BG_LAST,d0
		bls.b	.again
.out		tst.b	$dff002			;first read can be stale
.blit		btst	#6,$dff002
		bne.b	.blit
		move.l	$dff004,d0		;the wait may have run into the
		lsr.l	#8,d0			;window: check again
		and.w	#$1ff,d0
		cmp.w	#BG_FIRST,d0
		bcs.b	.ok
		cmp.w	#BG_LAST,d0
		bls.b	.again
.ok
	IFD	BLTLEN
		move.l	a0,-(a7)
		lea	_bglast(pc),a0
		move.w	d0,(a0)
		lea	_bgsite(pc),a0
		move.l	8(a7),(a0)
		move.l	(a7)+,a0
	ENDC
		move.l	(a7)+,d0
		rts




	IFD	BLTLEN
; test builds: how long the blit started after the previous guard ran
; (lines from that guard's exit until the blitter is idle). ExpMem+$3e000:
; entries of site.l (that guard's return address), max lines.w, its start
; line.w
_bltlen		movem.l	d0-d1/a0,-(a7)
		tst.b	$dff002
.w		btst	#6,$dff002
		bne.b	.w
		move.l	$dff004,d0
		lsr.l	#8,d0
		and.w	#$1ff,d0
		move.w	_bglast(pc),d1
		sub.w	d1,d0
		bpl.b	.p
		add.w	#$139,d0
.p		move.l	_bgsite(pc),d1
		beq.b	.x
		move.l	_expmem(pc),a0
		add.l	#$3e000,a0
.f		tst.l	(a0)
		beq.b	.n
		cmp.l	(a0),d1
		beq.b	.s
		addq.l	#8,a0
		bra.b	.f
.n		move.l	d1,(a0)
.s		cmp.w	4(a0),d0
		bls.b	.x
		move.w	d0,4(a0)
		move.w	_bglast(pc),6(a0)
.x		movem.l	(a7)+,d0-d1/a0
		rts
_bglast		dc.w	0
_bgsite		dc.l	0
	ENDC

; The CPU also writes the new edge colours of the rainbow bars into the copper
; list ($5045e, balls phase), which the copper's blits then scroll. On the
; 68000 that happens late in the frame; on a 68020 it landed among the
; copper's scroll blits: diagonal stripes, then copied into the cube phase.
; replaces bsr.w $5045e / bsr.w $502aa at $5003a ($5045e's own lea operand
; is its variable, so the hook goes in front of the calls)
_edgecall	move.l	d0,-(a7)
.wait		move.l	$dff004,d0
		lsr.l	#8,d0
		and.w	#$1ff,d0
		cmp.w	#BG_FIRST,d0
		bcs.b	.out
		cmp.w	#BG_LAST,d0
		bls.b	.wait
.out		move.l	(a7)+,d0
		jsr	$5045e
		jmp	$502aa			;(at the phase switch it jumps to
						;$50048, as before one long left on
						;the stack, reset when the part ends)

; Noia $50000 copper lists: the copper's last blit (BLTSIZE write) is
; followed straight by a WAIT (balls list: WAIT $ffdf at $529bc, cube list:
; the mirror WAIT at $548b4). With some blitter timings that WAIT went
; through early (seen on a cycle-exact 68030): the balls list then drew its
; bottom bar under the top one, the cube list set the mirror modulos before
; the display (the whole picture read backwards: brown slabs).
; The ball setup's BLTAFWM/BLTALWM := $ffff moves are dropped (every mask
; write in Noia is $ffff; they are set once when the part starts), the
; table moves up 2 slots and 2 copper no-ops go in front of the WAIT, which
; stays put (the demo addresses it).
_copnops	movem.l	d0/a0-a2,-(a7)
		lea	$526e4,a0		;balls: masks, table, scroll blits
		lea	$529bc,a1
		move.l	#$f007fffe,d0		;then wait for line $f0
		bsr.b	.shift
		lea	$5476c,a0		;cube: masks, table (built later)
		lea	$548b4,a1
		move.l	#$a407fffe,d0		;line $a4 (mirror: $a4-$ff)
		bsr.b	.shift
		lea	.ops(pc),a2
.op		move.l	(a2)+,d0		;table base operands
		beq.b	.ops_done
		move.l	d0,a0
		move.l	(a2)+,d0
		cmp.l	(a0),d0
		bne	_wrongver
		subq.l	#8,(a0)
		bra.b	.op
.ops_done	cmp.w	#$4eb9,$50010		;jsr $516f6: the part's init
		bne	_wrongver
		cmp.l	#$000516f6,$50012
		bne	_wrongver
		pea	_copmask(pc)
		move.l	(a7)+,$50012
		movem.l	(a7)+,d0/a0-a2
		rts
.shift		cmp.l	#$0044ffff,(a0)
		bne	_wrongver
		cmp.l	#$0046ffff,4(a0)
		bne	_wrongver
.mv		move.l	8(a0),(a0)+
		lea	8(a0),a2
		cmp.l	a1,a2
		bne.b	.mv
		move.l	d0,(a0)+		;WAIT
		move.l	#$01fe0000,(a0)		;copper no-op
		rts
.ops		dc.l	$50546,$526ec		;fill: lea $526ec,a3
		dc.l	$516f8,$526ec		;init: lea $526ec,a1
		dc.l	$5171e,$54774		;init: lea $54774,a1
		dc.l	$50318,$54774		;phase switch: move.l #$54774,$50546
		dc.l	0

_copmask	move.l	#-1,$dff044		;BLTAFWM/BLTALWM
		jmp	$516f6

; a0 = list of addresses of "btst #14,$2(a6) / bne *-6" (8 bytes), 0-ended
_setguards	movem.l	d0/a0-a1,-(a7)
.next		move.l	(a0)+,d0
		beq.b	.done
		move.l	d0,a1
		cmp.l	#$082e000e,(a1)		;btst #14,$2(a6)
		bne	_wrongver
		cmp.l	#$000266f8,4(a1)	;/ bne *-6
		bne	_wrongver
		move.w	#$4eb9,(a1)+
		pea	_bltguard(pc)
		move.l	(a7)+,(a1)+
		move.w	#$4e71,(a1)
		bra.b	.next
.done		movem.l	(a7)+,d0/a0-a1
		rts

_bg_noia	dc.l	$50320,$50356,$5038c,$50e30,$50f0e,$50f56,0

;============================================================================
; raster waits: wait until the beam has left the line (if a fast CPU is
; still on it), then until it is on it again. Compares all 9 bits of the
; line number: on PAL line 312 has the same low byte as $38.

_vwff		move.l	#$ff00,-(a7)
_vwait		movem.l	d0/d1,-(a7)
		move.l	8(a7),d1
.leave		move.l	$dff004,d0
		and.l	#$1ff00,d0
		cmp.l	d1,d0
		beq.b	.leave
.wait		move.l	$dff004,d0
		and.l	#$1ff00,d0
		cmp.l	d1,d0
		bne.b	.wait
		movem.l	(a7)+,d0/d1
		addq.l	#4,a7
		rts

;============================================================================
; level 2 interrupt: keyboard acknowledge and quit key

_level2		movem.l	d0-d2/a0-a1,-(a7)
		lea	$bfe001,a1
		move.b	$d00(a1),d0		;CIA-A ICR (reading clears it)
	IFD	DUMPTICKS
		btst	#1,d0			;timer B
		beq.b	.notb
		lea	_ticks(pc),a0
		addq.l	#1,(a0)
		cmp.l	#DUMPTICKS,(a0)
		beq.b	.dump
.notb
	ENDC
		btst	#3,d0			;SP: a key
		beq.b	.end
		move.b	$c00(a1),d0		;SDR
		not.b	d0
		ror.b	#1,d0			;raw key code
		or.b	#$40,$e00(a1)		;handshake: SP output, low
		moveq	#3-1,d1			;hold it for 3 raster lines
.line		move.b	$dff006,d2
.wait		cmp.b	$dff006,d2
		beq.b	.wait
		dbf	d1,.line
		and.b	#$bf,$e00(a1)		;SP back to input
		cmp.b	_keyexit(pc),d0
		beq	_exit
	IFD	MEASURE
KEYDUMP		= 1
	ENDC
	IFD	KEYDUMP
		cmp.b	#$58,d0			;test builds: F9 dumps
		beq.b	.dump
	ENDC
.end		move.w	#8,$dff09c
		move.w	#8,$dff09c		;twice for fast CPUs / A4000
		movem.l	(a7)+,d0-d2/a0-a1
		rte
	IFD	DUMPTICKS
MEASURE_OR_DUMP	= 1
	ENDC
	IFD	KEYDUMP
MEASURE_OR_DUMP	= 1
	ENDC
	IFD	MEASURE_OR_DUMP
.dump		move.w	20(a7),-(a7)		;stack: d0-d2/a0-a1, SR, PC
		clr.w	-(a7)			;SR as a long
		move.l	26(a7),-(a7)		;PC
		pea	TDREASON_DEBUG
		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts
	ENDC

;============================================================================

_flush		move.l	a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_FlushCache(a2)
		move.l	(a7)+,a2
		rts

_wrongver	pea	TDREASON_WRONGVER
		bra.b	_abort

_exit		pea	TDREASON_OK
_abort		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts

;============================================================================

	IFD	DUMPPASS
_dumpcnt	dc.l	0
	ENDC
	IFD	DUMPTICKS
_ticks		dc.l	0
	ENDC

		END
