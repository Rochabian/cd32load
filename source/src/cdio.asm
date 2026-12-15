	XDEF	stop_akiko_activity
; big beam delay in case of an error, or between 2 reads
; READDELAY: 10000 => 650 ms wait
;            2000  => 130 ms wait
;            approx 1,5 ms per unit

; 2026-09-17: adaptive readdelay support - see before_cdio's own comment
; at the actual skip/wait decision for the full reasoning. CIA-A TOD
; registers: a free-running real-time clock, unaffected by interrupt
; masking (unlike relying on CIA/VBL interrupts firing, which JOTD's own
; original readdelay comment correctly notes can't be trusted here) -
; already proven reliable elsewhere in this codebase for exactly this
; kind of elapsed-time measurement (cd32loader.asm's get_timer_value_in_d3,
; used by check_irq's own timeout logic). Duplicated locally (not XREF'd
; from cd32loader.asm) rather than changing cross-file linkage for 3
; instructions - matches this project's own established convention (see
; cd32loader.asm's own INTENA/INTENAR, redefined locally after RNLoader's
; removal rather than shared via an include).
CIAA_TDLO	EQU	$BFE801
CIAA_TDMD	EQU	$BFE901
CIAA_TDHI	EQU	$BFEA01
; TOD ticks at 50Hz (PAL - matches this project's PAL-forced assumption
; elsewhere, e.g. eclock_freq) = 20ms/tick. readdelay_value's own units:
; per the doc comment above, 10000u=650ms/2000u=130ms => ~0.065ms/unit,
; so 1 TOD tick (20ms) =~ 20/0.065 =~ 308 readdelay units.
TOD_TICKS_TO_READDELAY_UNITS = 308

get_read_timer:
	MOVEQ	#0,D3
	MOVE.B	CIAA_TDHI,D3
	SWAP	D3
	MOVE.B	CIAA_TDMD,D3
	LSL.W	#8,D3
	MOVE.B	CIAA_TDLO,D3
	RTS

retrydelay:
	GETVAR_L	retrydelay_value,D5
readdelay_d5
.loop1
	tst.l	d5
	beq.b	.nodelay	; don't wait
	move.l  d5,-(a7)
    move.b	$dff006,d5
.loop2
	cmp.b	$dff006,d5
	beq.s	.loop2
	move.l	(a7)+,d5
	subq.l	#1,d5
	bne.b	.loop1
.nodelay
	rts

	
start_akiko_activity:
	RTS

	
stop_akiko_activity:
	; completely disabled until proven more useful than harmful
	RTS
	
	; Toni: It probably is also good idea to clear B80024.L to disable all Akiko DMA, it also aborts all still active transfers.
	; Actually it is safer to only clear bits 27, 29, 30 and 31 (DMA bits) and not touch other bits (flags/control bits). 
	; not done...
	
	; JOTD: well, sorry Toni, but this code is toxic on a real CD32. It stops INTENA and never switches it back again
	; so the loading freezes. It works on WinUAE, but not on the real thing
	
	
	;and.l	#AKIKO_DMA_STOP,AKIKO_DMA
	;move.l	#0,AKIKO_INTENA	; disable all Akiko CD interrupts
	;move.w	#0,AKIKO_TRANSFER_REQ ; clear possible still active transfer complete interrupt request.	
	; (It may be active if loader prefetches following sectors and prefetching is still active)
.skip
	rts

	
	
direct_psygore_cdio:
	; Unmute CD32 CD audio ouch it's horrible DON'T DO THAT!!
	;; bset #0,$bfe001

	;; CDIO logging seems to work. Useful when CD32load crashes
	bsr	log_cdio
	
	movem.l	D3-D6/A5,-(a7)
	SET_VAR_CONTEXT
	
	; this routine stops the audio CD (not possible to read audio & data at the same time)
	; so better force CD audio stop, else the next cd audio stop locks up (because of looping test)
	; (if audio wasn't playing, this has no effect)
	
	bsr before_cdio

	; 2026-09-19: dead call to cdaudio_maybe_soft_reinit_after_cdda removed
	; (CDAUDIO_SOFT_REINIT_AFTER_CDDA dropped intentionally in the DMA
	; migration, see build.ps1's own comment - the shared DMA ring/parser
	; is meant to remove architecturally the class of problem this worked
	; around).


	GETVAR_L	nb_retries,d6
	GETVAR_L	loader,a5

	move.l	d0,d3	; command
.loop
	move.l	d3,d0
	; psygore routine trashes A0 & A1, so if we want to retry...
	movem.l	A0-A1,-(a7)
	jsr		(a5)
	movem.l	(a7)+,A0-A1
	swap	d0
	clr.w	d0		; remove status
	swap	d0
	
	; TEMP introduce bugs to force retry
;	btst	#7,$bfe001
;	bne.b	.nobug
;	tst.l	d6
;	beq	.nobug
;	move.w	#-10,d0
;	cmp.l	#CD_READFILEOFFSET,d3
;	bne.b	.nobug
;	move.l	#CDLERR_READOFFSET,d0	; introduce bug TEMP TEMP
.nobug
	; CD loader sometimes return strange $200 return code or real machine
	; (Chaos Engine 2) but that's probably because of interrupt occurring
	; and trashing the whole thing, so nevermind that
	tst.w	d0
	beq.b	.sk
	
	cmp.w	#CDLERR_NODATA,d0
	beq.b	.retry
	cmp.w	#CDLERR_NODISK,d0
	beq.b	.retry
	cmp.w	#CDLERR_IRQ,d0
	beq.b	.retry
	cmp.w	#CDLERR_DRIVEINIT,d0
	beq.b	.retry
	cmp.w	#CDLERR_BADTOC,d0
	beq.b	.retry
	cmp.w	#CDLERR_READOFFSET,d0
	beq.b	.retry
	cmp.w	#CDLERR_CMDREAD,d0
	beq.b	.retry
	
	; temp if kickstart loaded don't test for those
	TSTVAR_B	disable_file_dir_error
	bne	.sk
	; retry only on some errors
	; we don't want kickemu Examine() call to fail (they test with CURRENTDIR
	; to check if object is a file or a dir, so it can fail)
	; also if a file doesn't exist, it's not necessarily an issue
	; (so we ruled out CDLERR_FILENOTFOUND, CDLERR_DIRNOTFOUND)
	; it's the same when WHDLF_NoError isn't set BTW
	movem.l	d1,-(a7)
	GETVAR_W	whdflags,D1
	and.l	#WHDLF_NoError,d1
	movem.l	(a7)+,d1
	beq.b	.sk
	
	; whatever the error is, just retry
;	bra.b	.retry
	
;	cmp.w	#CDLERR_FILENOTFOUND,d0
;	beq.b	.retry
;	cmp.w	#CDLERR_DIRNOTFOUND,d0
;	beq.b	.retry
;	bra.b	.sk
.retry
	; wait a while before retrying
	TSTVAR_L	debug_flag
	beq.b	.nocol3
	move.w	#$F00,$dff180
.nocol3
	bsr	retrydelay
	TSTVAR_L	debug_flag
	beq.b	.nocol4
	move.w	#$0,$dff180
.nocol4
	dbf	d6,.loop	; retry only if NODISK or CMDREAD (happens on real hardware)
	pea	cdio_error_message(pc)
	bra	SHOW_DEBUGSCREEN_1
.sk

	bsr	after_cdio

	
	movem.l	(A7)+,D3-D6/A5
	rts




; <D0: command: known commands
;  0: read
;  3: get file size
;  4: change directory
; <A0: file/dir name
; <A1: destination (if needed by command: ex read)
; <A2: cd buffers (ex: $1E0000)
; return
; >D0: error code
;  0: OK
;  -$18: file not found
;  -$19: directory not found
;  others????
; >D1: file size (command 3)

	; some games (ex: Pinball Dreams with A6) set up a fixed register which is used during interrupts! Using A6 outside interrupts
	; disrupts game interrupt handling
	; this is not perfect since any register could be used like this, but cdio is the slowest part of the patch code and thus the more
	; likely to set registers used by interrupts.
	; of course, there could be any convention for games doing this: ex: D0 is set with a particular value, but that does not happen.
	; Usually, it's high-end address registers that are used like that: A4?, A5 (seen somewhere I don't remember), A6 (PDreams)
	;
	; cdio uses a lot of registers, that's why cdio code has been protected against it by blocking interrupts
	; we use custom registers instead of SR so cdio can be called from user state

	include	"custom.asm"

	
direct_robnorthen_cdio:
	
	movem.l	d2-d7/A4-A5,-(A7)
	
	moveq.l	#0,D4
	SET_VAR_CONTEXT
	
	bsr	before_cdio

	; 2026-09-19: dead call to cdaudio_maybe_soft_reinit_after_cdda removed
	; (see the other call site's comment above for the full explanation).

	GETVAR_L	nb_retries,d3

	GETVAR_L	loader,A5
.retry
	movem.l	d0/d3/d4/a0/a1/a2,-(A7)

	
	jsr	(A5)
	move.l	d0,d2	; save return code
	movem.l	(A7)+,d0/d3/d4/a0/a1/a2	; restore parameters for possible retry
	tst.l	D2
	beq.b	.ok
	
	bsr	retrydelay

	; set current dir can return $FFFFFFFB
	cmp.l	#-$18,d2
	beq.b	.filenotfound
	cmp.l	#-$19,d2
	beq.b	.directorynotfound
	dbf	D3,.retry
.err
	pea	cdio_error_message(pc)
	bra	SHOW_DEBUGSCREEN_1

.directorynotfound
.filenotfound
	moveq.l	#-1,D2
.ok
	move.l	D2,D0
	bsr	after_cdio
	
	move.l	D2,D0
	movem.l	(A7)+,d2-d7/A4-A5
	
	rts
	
cdio_error_message:
	dc.b	"cdio read error after nb_retries",0
	even

; < expects A4 with vars

; > D4: saved intena value

before_cdio:
	movem.l	d5/A3,-(a7)
	lea	$dff000,a3
	; Mark CDIO first so the vertical blank replay helper cannot restart a
	; looped CDDA track while we are trying to switch back to data reads.
	SETVAR_B	#1,cdio_in_progress
	; this routine (I don't know exactly why) stops the audio CD
	; so better clear the playing flag, else the next cd audio stop locks up (because of looping test)
	bsr	cdaudio_stop
	; 2026-09-18 DMA merge: the bit-29 PIO-status-drain that used to live
	; here (2026-09-14/16) is GONE - it existed specifically because the
	; old byte-port CDDA receiver could leave Akiko INTREQ bit 29 stuck
	; mid-packet, with nothing else around to consume it. Under the DMA-
	; only transport there's no separate byte-port receiver at all - CDDA
	; and DATA share the same ring/parser (CDL_008C), which naturally
	; drains any pending packet as part of ordinary dispatch. Replaced by
	; akiko_prepare_data_irq_mode (below) - Rochabian's own DMA-only
	; branch, see project_cd32_dev_toolkit memory for the full merge
	; history - a much simpler defensive INTENA mask, not a drain loop.
	bsr	akiko_prepare_data_irq_mode
	; experimental: some disk-based games crash when reading data
	; when the cached version works perfectly. Maybe we should wait a while
	; between the reads
	;
	; 2026-09-17: made ADAPTIVE (user's own idea, verified technically
	; sound this session - see project_cd32_dev_toolkit memory for the
	; full reasoning/open questions). The delay above is genuinely needed
	; only between 2 CLOSELY-SPACED reads (JOTD's own comment says as
	; much: "there's no reliable way to time the calls... too bad for
	; counting the time with CIA or VBL") - if the player has genuinely
	; been doing something else (e.g. wandering a room with no further
	; data access) for longer than the delay's own equivalent duration
	; already, waiting again here serves no purpose. Deliberately an
	; ALL-OR-NOTHING decision (skip entirely, or do the full original
	; wait) with a 1.5x safety margin on the threshold - NOT a precisely-
	; scaled "wait only the remainder", to keep the arithmetic simple and
	; err conservative (never waits LESS than the original flat delay
	; would have whenever there's genuine doubt).
	; 2026-09-18 DIAGNOSTIC (now resolved, escape hatch removed 2026-09-19):
	; this used to be IFND-gated so a one-off diagnostic build could
	; revert to the plain unconditional flat delay, to test as an
	; isolation variable for the score-screen/Continue-screen corruption -
	; see project_leander_cdda memory. That race's real root cause was
	; found (handle_68's extra cycle cost, unrelated to this adaptive
	; delay), so the diagnostic escape hatch (CD32LOAD_DIAG_NO_ADAPTIVE_
	; READDELAY, never actually set anywhere) is no longer needed.
	GETVAR_L	readdelay_value,d5
	beq	.nodelay
	TSTVAR_B	cdstream		; 2.15: stream mode, no delay
	bne	.nodelay
	; 2026-09-23: ADAPTIVEDELAY=OFF boot-line tooltype (main.asm) - some
	; games (e.g. Apidya, whose slave triggers CD_DRIVEINIT immediately
	; followed by CD_READFILEOFFSET/CD_READLBAOFFSET for the same logical
	; read via its own on-demand buffer-(re)init pattern) are broken by
	; the MERE PRESENCE of the adaptive computation below on this hot path
	; - proven to be its CPU cycle cost (get_read_timer's CIA reads plus
	; the DIVU.W), not its branch outcome: bypassing only the branch while
	; still executing the computation did NOT fix it, only fully skipping
	; the computation did. See project_apidya_cd32_cdda memory. This flag
	; lets such a game skip straight to the plain pre-2026-09-17 flat delay
	; (JOTD's original unconditional behavior) without running any of the
	; adaptive computation at all. Default (flag clear) is UNCHANGED for
	; every other project.
	TSTVAR_L	adaptivedelay_off_flag
	bne.b	.do_delay
	; 2026-09-24: D1 must be saved too - it holds the caller's read size
	; (direct_psygore_cdio: CD_READFILEOFFSET etc.). Trashing it was the
	; real cause of the Apidya/QA 5310 corrupt reads, not a cycle cost.
	movem.l	d0-d1/d3,-(a7)
	bsr	get_read_timer
	GETVAR_L	last_read_timestamp,d0
	sub.l	d0,d3			; d3 = elapsed TOD ticks since last read
	move.l	d5,d0
	divu.w	#TOD_TICKS_TO_READDELAY_UNITS,d0
	and.l	#$0000ffff,d0		; divu.w's quotient is the low word only
	move.l	d0,d1
	lsr.l	#1,d1
	add.l	d1,d0			; d0 = threshold ticks * 1.5 (safety margin)
	cmp.l	d0,d3
	movem.l	(a7)+,d0-d1/d3
	bcs.b	.do_delay		; elapsed < threshold -> still delay
	bra.b	.nodelay		; elapsed >= threshold -> skip entirely
.do_delay
	TSTVAR_L	debug_flag
	beq.b	.nocol1
	move.w	#$0F0,$dff180
.nocol1
	bsr	readdelay_d5
	TSTVAR_L	debug_flag
	beq.b	.nodelay
	move.w	#$000,$dff180
.nodelay
	bsr	get_read_timer
	SETVAR_L	d3,last_read_timestamp
	move.w	(intenar,a3),D4
	move.w	#$0008,(intena,a3)	; disable level 2 interrupts first
	move.w	#$0008,(intreq,a3)	; clear level 2 interrupt request	
	
	TSTVAR_L	cdfreeze_flag
	beq.b	.nofreeze		; if flag is set, then don't freeze interrupts when loading
	move.w	#$7FFF,(intena,a3)	; disable interrupts
.nofreeze
	bsr	start_akiko_activity	; does nothing right now
	movem.l	(a7)+,d5/A3
	rts

after_cdio
	; 2026-09-16: this is now the ONE after_cdio for both modes. The former
	; cdio_preloadall.asm had its own copy that called
	; cdaudio_resume_after_cdio UNCONDITIONALLY, ignoring D0 - no comment
	; ever justified that, and it looks like a simplification rather than a
	; deliberate choice. This (normal-mode) version is the stricter one: it
	; only arms the CDDA resume when the read actually SUCCEEDED, and
	; disarms resume_ready/resume_delay when it failed. D0 was verified to
	; be well defined at both call sites (it holds the read's own error
	; code at .sk, and D2's result at .ok). So PRELOADALL mode gains that
	; guard - the single intentional behaviour change of the engine merge.
	; If CDDA ever fails to come back after a data read under PRELOADALL,
	; look here first.
	movem.l	A0/A3,-(a7)
	lea	$dff000,a3
	bsr	stop_akiko_activity		; does nothing right now
	bsr	akiko_leave_data_irq_mode
	IFD	CDAUDIO_RESUME_AFTER_DATA
	tst.w	D0
	beq.b	.cdio_success
	lea	cdaudio_resume_ready(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_delay(pc),a0
	clr.b	(a0)
.cdio_success
	ENDC
	CLRVAR_B	cdio_in_progress

	;;bsr	RestoreCIARegs
	or.w	#$8000,D4
	;move.w	#$7FFF,$DFF09C	; clear interrupt requests, some games don't like that!!
	; drop the PORTS request latched while level 2 was off and Akiko was
	; polled: it would reach the game's level 2 vector as a phantom
	; interrupt. Real level 2 sources (CIA-A, pending Akiko IRQ) keep their
	; line asserted and set it again at once.
	move.w	#$0008,(intreq,a3)
	move.w	D4,(intena,a3)	; restore interrupt register state
	IFD	CDAUDIO_RESUME_AFTER_DATA
	tst.w	D0
	beq.b	.resume_after_cdio_ok
	bra.b	.no_resume_after_cdio
.resume_after_cdio_ok
	bsr	cdaudio_resume_after_cdio
.no_resume_after_cdio
	ENDC
	movem.l	(a7)+,A0/A3
	rts

; 2026-09-18 DMA merge (Rochabian's DMA-only branch, see
; project_cd32_dev_toolkit memory) - replaces this file's own former bit-29
; PIO-status drain (see before_cdio's own note).
akiko_prepare_data_irq_mode:
	STORE_REGS	D0/A4
	SET_VAR_CONTEXT
	TSTVAR_B	realcd32_flag
	beq.b	.out
	; Once STOP has been sent, mask legacy byte-port IRQs so stale replies
	; left by code that ran before CD32Load cannot hit the DMA data path.
	move.l	AKIKO_INTENA,d0
	and.l	#AKIKO_CDINTERRUPT_NO_BYTEPORT_MASK,d0
	move.l	d0,AKIKO_INTENA
.out
	RESTORE_REGS	D0/A4
	rts

akiko_leave_data_irq_mode:
	STORE_REGS	D0/A4
	SET_VAR_CONTEXT
	TSTVAR_B	realcd32_flag
	beq.b	.out
	IFD	CDAUDIO_AKIKO_DMA
	; CDDA and DATA share the same DMA rings in this build. Keep their IRQs
	; armed so a queued resume PLAY can continue from the loader's final state.
	bra.b	.out
	ENDC
.out
	RESTORE_REGS	D0/A4
	rts

; 2026-09-19: cdaudio_maybe_soft_reinit_after_cdda removed - gated by
; CDAUDIO_SOFT_REINIT_AFTER_CDDA, dropped intentionally in the DMA
; migration (build.ps1's own comment), no live caller (both call sites
; removed above). See cdio.asm_before_deadcode_cleanup_backup for the
; original body if ever needed again.

	; only for Psygore loader
	; logs the parameters values/strings
	; if a "red screen" occurs, the last attempted operation
	; will be displayed
	
log_cdio:
	movem.l	d0/a1-a3,-(a7)
	cmp.l	#CD_DRIVEINIT,d0
	bne.b	.1
	lea	.cddriveinit(pc),a3
.set_read_speed
	bsr	.log_command_name
	lea	.speed2x(pc),a3
	cmp.l	#CDREADSPEEDX1,d1
	bne.b	.2x
	lea	.speed1x(pc),a3	
.2x
	lea	.d1reg(pc),a3
	bsr	.log_parameter_name
	bsr	.log_string_parameter
	bra	.out
.1
	cmp.l	#CD_SETREADSPEED,d0
	bne.b	.2
	lea	.cdsetreadspeed(pc),a3
	bra.b	.set_read_speed
.2
	cmp.l	#CD_CURRENTDIR,d0
	bne.b	.3
	lea	.cdcurrentdir(pc),a3
	bsr	.log_command_name
	lea	.a0reg(pc),a3
	bsr	.log_parameter_name
	move.l	a0,a3
	bsr	.log_string_parameter
	bra	.out
.3
	cmp.l	#CD_GETFILEINFO,d0
	bne.b	.4
	lea	.cdgetfileinfo(pc),a3
	bsr	.log_command_name
	move.l	a0,a3
	bsr	.log_string_parameter
	lea	.a0reg(pc),a3
	bsr	.log_parameter_name
	bra	.out
.4
	cmp.l	#CD_READFILE,d0
	bne.b	.5
	lea	.cdreadfile(pc),a3
	bsr	.log_command_name
	lea	.a0reg(pc),a3
	bsr	.log_parameter_name
	move.l	a0,a3
	bsr	.log_string_parameter
	bra	.out
.5
	cmp.l	#CD_READFILEOFFSET,d0
	bne.b	.out
	
	lea	.cdreadfileoffset(pc),a3
	bsr	.log_command_name
	lea	.a0reg(pc),a3
	bsr	.log_parameter_name
	move.l	a0,a3	; filename
	bsr	.log_string_parameter
	lea	.a1reg(pc),a3
	bsr	.log_parameter_name
	move.l	a1,a3	; dest
	bsr	.log_hex_parameter
	lea	.d1reg(pc),a3
	bsr	.log_parameter_name
	move.l	d1,a3	; size
	bsr	.log_hex_parameter
	lea	.d2reg(pc),a3
	bsr	.log_parameter_name
	move.l	d2,a3	; offset
	bsr	.log_hex_parameter

.out
	movem.l	(a7)+,d0/a1-a3
	rts
	
; < A3: command name
; > A2: buffer to write params to
.log_command_name
	; reset command buffer
	lea	LAST_IO_CALL(pc),a2
.copyname
	move.b	(a3)+,(a2)+
	bne.b	.copyname
	rts
; <> A2: buffer to write param name to
; < A3: string to copy
.log_parameter_name:
	move.b	#',',(-1,a2)
	bsr	.copyname
	subq.l	#1,a2
	move.b	#'=',(a2)+
	clr.b	(a2)+
	rts
	
; <> A2: buffer to write param to
; < A3: string to copy
.log_string_parameter:
	move.b	#'"',(-1,a2)
	bsr	.copyname
	move.b	#'"',(-1,a2)
	clr.b	(a2)+
	rts
; <> A2: buffer to write param to
; < D0: value to write
.log_hex_parameter
	move.l	a3,d0
	subq.l	#1,a2
	move.l	a2,a1
; in: D0: number
; in: A1: pointer to destination buffer
; out: nothing
	bsr	HexToString
	add.l	#10,a2
	rts

.d0reg:
	dc.b	"d0",0
.d1reg:
	dc.b	"d1",0
.d2reg:
	dc.b	"d2",0
.a0reg:
	dc.b	"a0",0
.a1reg:
	dc.b	"a1",0
	
.speed1x:
	dc.b	"1X",0
.speed2x:
	dc.b	"2X",0
.cddriveinit
	dc.b	"CD_DRIVEINIT",0
.cdsetreadspeed
	dc.b	"CD_SETREADSPEED",0
.cdcurrentdir
	dc.b	"CD_CURRENTDIR",0
.cdgetfileinfo
	dc.b	"CD_GETFILEINFO",0
.cdreadfile
	dc.b	"CD_READFILE",0
.cdreadfileoffset
	dc.b	"CD_READFILEOFFSET",0
	even
	
;CD_DRIVEINIT				;init the CD drive
; IN:	D1 = CDREADSPEEDX1 or CDREADSPEEDX2
;	A0 = APTR CD-ROM buffer (24-bit & 64k-aligned (&zeroed) memory, size: $11600 bytes)
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;
;CD_INFOSTATUS				;get info status
; IN:	-
; OUT:	D0 = (CDSTSF.w<<16!CDLERR.w)
;
;CD_SETREADSPEED			;set the CD read speed
; IN:	D1 = CDREADSPEEDX1 or CDREADSPEEDX2
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;
;CD_CURRENTDIR				;set a current dir
; IN:	A0 = APTR full path
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;
;CD_READSECTOR				;read sectors from CD
; IN:	D1 = sector offset
;	D2 = number of sectors (1 sector = 2048 bytes)
;	A1 = APTR destination
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;	D1 = bytes read
;
;CD_GETFILEINFO				;get file size and sector offset
; IN:	A0 = APTR filename
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;	D1 = sector offset
;	D2 = file size
;
;CD_READFILE				;read a file
; IN:	A0 = APTR filename
;	A1 = APTR destination
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;	D1 = bytes read
;
;CD_READFILEOFFSET			;read a file part
; IN:	D1 = size
;	D2 = offset
;	A0 = APTR filename
;	A1 = APTR destination
; OUT:	D0 = (CDSTF.w<<16!CDLERR.w)
;	D1 = bytes read
