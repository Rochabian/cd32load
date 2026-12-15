; CD32 CD audio player using the shared Akiko DMA command/status transport.
; Original player by Toni Wilen, converted to relocatable code by JOTD.
;
	;;include struct.i
	
;SET_VAR_CONTEXT:MACRO
;	lea	vars(pc),a4
;	ENDM
	MC68020
;;CD32DEBUG=0

; defining this enables save/restore of AKIKO DMA&Intena
; it works on WinUAE, but on the real machine, when restoring previous state
; a constant level 2 interrupt is triggered and it results in a lock-up
;;SAVE_RESTORE_BUG

; 2026-09-19: CDAUDIO_ASYNC_BYTES_PER_TICK removed - unused in this file
; (its only real use was the byte-port command-pacing loop in the
; never-built cd32pio.s, a vestigial transport-pacing constant here).
; CDAUDIO_END_GUARD_FRAMES removed - unused in either transport.
CDAUDIO_ASYNC_NEXT_NONE = 0
CDAUDIO_ASYNC_NEXT_UNPAUSE = 1
CDAUDIO_RESUME_DELAY_TICKS = 12
; 2026-09-19: restored alongside cdaudio_resume_check_confirm (see that
; function's own comment) - ~1s @ 50Hz per confirm-timeout/retry attempt.
CDAUDIO_RESUME_CONFIRM_TIMEOUT_TICKS = 50
CDAUDIO_RESUME_END_GUARD = 2*75		; 2.16: frames - no resume this close to the end
CDAUDIO_RESUME_PRECISE_TRIES = 3	; 2.16: then the track from its start
; 2026-09-21: bounded immediate-retry cap for the stop-command drain wait
; below (cdaudio_stop_continue) - not frame-paced like the resume confirm
; above, a tight poll of cdaudio_service_async, generous headroom.
CDAUDIO_STOP_DRAIN_TIMEOUT = 200
CDAUDIO_FRAMES_PER_SECOND = 75
CDAUDIO_PAL_VBL_PER_SECOND = 50
CDAUDIO_NTSC_VBL_PER_SECOND = 60
; 2026-09-19: CDAUDIO_RESUME_SUBQ_INTERVAL_TICKS/TIMEOUT_TICKS removed -
; gated by CDAUDIO_RESUME_SUBQ_SYNC, never defined in build.ps1, and every
; site that used them (cdaudio_resume_maybe_subq_poll,
; cdaudio_resume_analyze_subq, and several small subq_pending/timeout
; init snippets) has been removed as fully dead code in this same pass.
	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
CDAUDIO_RESUME_STOP_SUBQ_POLLS = 128
CDAUDIO_RESUME_STOP_SUBQ_WAIT_LINES = 16
CDAUDIO_RESUME_STOP_SUBQ_WINDOWS = 4
	ENDC

cd_audio_test
	movem.l	d0-A6,-(a7)
	lea $dff000,a6
	lea $b80000,a5


	lea	oldakikointena(pc),a4
	move.l 8(a5),(A4) ;oldakikointena
	lea	oldakikodma(pc),a4
	move.l $24(a5),(a4)  ; oldakikodma
	lea	oldintena(pc),a4
	move.w $1c(a6),(A4) ; oldintena
	move.w #$7fff,$9a(a6)
	lea	oldlev2(pc),a4
	movec	VBR,A3
	move.l ($68,A3),(a4); oldlev2
	lea	_cd_level2_handler(pc),a4
	move.l A4,($68,A3)

	move.w #$7fff,$9c(a6)
	move.w #$c008,$9a(a6)

	moveq.l	#4,D0
	bsr	cdaudio_play_track
	
	bsr	cdaudio_monitor_play_blocking
	
	bsr	cdaudio_stop

	move.w #$7fff,$9a(a6)
	move.w #$7fff,$9c(a6)
	move.l oldakikodma(pc),$24(a5)
	move.l oldakikointena(pc),8(a5)
	movec	VBR,A3
	move.l oldlev2(pc),($68,A3)
	move.w oldintena(pc),d0
	or.w #$8000,d0
	move.w d0,$9a(a6)

	movem.l	(a7)+,d0-A6
	moveq #0,d0
	rts
	
; 2026-09-19: save_akiko_state/restore_akiko_state removed - gated by
; SAVE_RESTORE_BUG (never defined, real-hardware lock-up risk per the
; comment above at the top of this file), and both call sites were
; themselves inside the same dead gate - fully unreachable, no live
; caller anywhere. See cd32dma.s_before_deadcode_cleanup_backup for the
; original body if ever needed again.


; check CD status
; D0: 0 playing
;     1 playing ended
;     2 not playing/manually stopped
;     3 error ????

cdaudio_status:
	movem.l	d1-A5,-(a7)
	SET_VAR_CONTEXT
	TSTVAR_W	cd_track_playing
	beq.b	.play_not_started

	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	GETVAR_L	loader,a5
	moveq	#CD_AUDIO_DMA_STATUS,d0
	jsr	(a5)
	cmp.b	#$ff,d1
	beq.b	.play_ended
	; Starting and actively playing both mean that the track must not loop yet.
	moveq.l	#0,d0
	bra.b	.out

.play_error
	moveq.l	#3,d0
	bra.b	.out
.play_ended
	moveq.l	#1,d0
.out
	movem.l	(a7)+,d1-A5
	rts
.play_not_started
	moveq.l	#2,d0
	bra	.out
	
cdaudio_monitor_play_blocking:
	movem.l	d0-A6,-(a7)
	lea $b80000,a5
	lea $dff000,a6
	moveq #0,d6
.loop
	move.w play_status(pc),d0
	bmi.s .loop5
	tst.b d0
	bmi.s .play_error
	move.b playing_status(pc),d0
	bmi.s .play_ended

; beamdelay between each test
.loop5
	btst #6,$bfe001
	beq.b	.out
	move.b 6(a6),d0
	cmp.b #100,d0
	bne.s .loop5
.loop2
	move.b 6(a6),d0
	cmp.b #100,d0
	beq.s .loop2
	addq.w #1,d6
	cmp.w #2*50,d6
	bne.s .loop4
	lea cmd_led_on(pc),a0
	bsr.w sendcmd
	bra.s .loop6
.loop4
	cmp.w #4*50,d6
	bne.s .loop3
	lea cmd_led_off(pc),a0
	bsr.w sendcmd
	moveq #0,d6
.loop6
	; get current playing position
	; (track, index, MSF absolute and relative position)
	; only if you need to show current play position.
	; same format as TOC entry
	;lea cmd_subq(pc),a0
	;bsr.w sendcmd
.loop3
	btst #6,$bfe001
	bne.s .loop
.out
.play_error
.play_ended
	movem.l	(a7)+,d0-A6
	rts
	
; 2026-09-15 (ported from our own PIO-era cd32pio.s, 2026-09-18 DMA merge):
; dedicated entry point for a CD-slave's own explicit _cdstop() call, ALWAYS
; doing a full cdaudio_resume_reset regardless of cdio_in_progress - unlike
; the shared cdaudio_stop below (used both for this AND before_cdio's own
; internal auto-mute before a data read, which wants resume state PRESERVED
; so CDDA can auto-resume once the read finishes). cdio_in_progress alone
; can't reliably tell the two callers apart at the exact moment an explicit
; stop runs. See project_cd32_dev_toolkit memory ("cdaudio_stop_explicit")
; for the original PIO-era bug this fixed - the same ambiguity exists here
; regardless of transport, so this stays.
cdaudio_stop_explicit:
	movem.l	d0-A6,-(a7)
	SET_VAR_CONTEXT
	moveq	#0,d5
	IFD	CDAUDIO_RESUME_AFTER_DATA
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.no_force_manual_stop_x
	moveq	#1,d5
.no_force_manual_stop_x
	bsr	cdaudio_resume_reset
	ENDC
	bra	cdaudio_stop_continue

cdaudio_stop:
	movem.l	d0-A6,-(a7)
	SET_VAR_CONTEXT
	moveq	#0,d5
	; During data reads, mute before touching the async queue/Pause command.
	; If a loop replay was just armed, this prevents a short audible CDDA leak.
	TSTVAR_B	cdio_in_progress
	beq.b	.explicit_stop
	bclr #0,$bfe001
	bra.b	cdaudio_stop_continue
.explicit_stop
	IFD	CDAUDIO_RESUME_AFTER_DATA
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.no_force_manual_stop
	moveq	#1,d5
.no_force_manual_stop
	bsr	cdaudio_resume_reset
	ENDC
cdaudio_stop_continue:
	IFD	CDAUDIO_RESUME_AFTER_DATA
	TSTVAR_B	cdio_in_progress
	beq.b	.no_resume_mark
	bsr	cdaudio_resume_prepare_data_stop
.no_resume_mark
	ENDC
	bsr	cdaudio_async_reset
	TSTVAR_W	cd_track_playing
	bne.b	.send_stop
	tst.b	d5
	beq.b	.out		; if track is not playing, stopping can block
.send_stop

	; set flag to 0 now, because if routine is called twice in a row fast enough
	; this can block as the second routine tries to stop an already stopped audio
	CLRVAR_W	cd_track_playing
		

	; 2026-09-19: two whole dead blocks removed here - both entirely
	; unreachable given build.ps1's actual defines:
	; - IFND CDAUDIO_FORCE_STOP_SOFTREINIT (true, live) used to wrap
	;   IFD CDAUDIO_RESUME_SUBQ_DIRECT_DATA (never defined, dead) - so the
	;   whole wrapper produced zero code.
	; - IFD CDAUDIO_RESUME_FAST_DATA_RESTART (never defined in
	;   RelocDefines - only RESUME_AFTER_DATA/STOP_SUBQ_CAPTURE/
	;   STRICT_SUBQ/HW_END_LOOP_TEST are - dead).
	; Control already fell straight through to .send_stop_commands below
	; in the current build; this just makes that explicit in source.

.send_stop_commands
	lea AKIKO_BASE,a5
	; Real drive STOP command $01 with a one-byte packet over DMA.
	lea cmd_stop(pc),a0
	bsr.w sendcmd

	; 2026-09-19: dead CDAUDIO_SOFT_REINIT_AFTER_CDDA snippet removed
	; (never defined, dropped intentionally in the DMA migration).

	TSTVAR_B	cdio_in_progress
	bne.b	.stop_commands_done

	bsr	cdaudio_led_off

.stop_commands_done

	; set the akiko regs just like before cd play
	; 2026-09-19: dead call to restore_akiko_state removed (see that
	; function's own former site for details).

	; 2026-09-21: sendcmd only QUEUES a command under the DMA transport -
	; it does not wait for it to actually go out (cdaudio_dma_queue_command
	; just deposits it; the real send happens later via cd_level2_interrupt,
	; normally ticked once per VBLANK from cdaudio_replay_track). The old
	; PIO cdaudio_stop was fully synchronous at the byte level (sendbyte's
	; own busy-wait - see project_cd32_dev_toolkit memory), and every
	; existing CD-slave (ours and third-party, e.g. an unmodified
	; Gods.cdslave calling a bare _cdstop() with no wait of its own) was
	; written assuming that guarantee. Drain the queue here, bounded,
	; before returning - restores it regardless of transport.
	move.w	#CDAUDIO_STOP_DRAIN_TIMEOUT,d5
.drain_stop_queue
	tst.b	cdaudio_async_cmd_len(pc)
	beq.b	.out
	bsr	cdaudio_service_async
	dbf	d5,.drain_stop_queue

.out
	; stopped
	; mute CD32 CD audio
	bclr #0,$bfe001

	lea	playing_status(pc),a0
	clr.b	(a0)		; so status is correct
	movem.l	(a7)+,d0-A6
	rts

cdaudio_control:
	cmp.l	#'MUTE',d0
	beq.b	cdaudio_mute
	cmp.l	#'UNMT',d0
	beq.b	cdaudio_unmute
	; 2026-09-18 DIAGNOSTIC (now resolved, escape hatch removed 2026-09-19):
	; this used to be IFND-gated so a one-off diagnostic build could
	; disable CNFP dispatch entirely, to test as an isolation variable for
	; the score-screen/Continue-screen corruption - see project_leander_
	; cdda memory. That race's real root cause was found (handle_68's
	; extra cycle cost, unrelated to CNFP), so the diagnostic escape hatch
	; (CD32LOAD_DIAG_NO_CNFP, never actually set anywhere) is no longer
	; needed.
	cmp.l	#'CNFP',d0
	beq.b	cdaudio_confirmed_playing
	cmp.l	#'STRM',d0
	beq.b	cdaudio_stream
	cmp.l	#'SGOT',d0
	beq.b	cdaudio_stream_got
	cmp.l	#'DRVS',d0
	beq.b	cdaudio_stream_state
	cmp.l	#'FAST',d0
	beq.b	cdaudio_video_fast
	cmp.l	#'NWT3',d0		; 2.21: 'FAST' known?
	beq.b	.yes
	cmp.l	#'NWT2',d0		; 2.20: 'DRVS' known?
	beq.b	.yes
	cmp.l	#'NOWT',d0		; 2.17: STRM D1 = 2 known?
	bne.w	cdaudio_status
.yes	rts				; > D0 = 'NOWT' / 'NWT2': yes

; 2.21 - 'FAST': > D0 = a fast RAM block kept at boot for a video player
; (its data ring), D1 = its size; D0 = 0: none (no fast RAM); 2.23: D2 =
; AttnFlags (68030 and up: a version of the video for an accelerator)
cdaudio_video_fast:
	movem.l	a4,-(a7)
	SET_VAR_CONTEXT
	GETVAR_L	vidfast,d0
	moveq	#0,d1
	tst.l	d0
	beq.b	.x
	GETVAR_L	vidfastsize,d1
	GETVAR_L	attnflags,d2
.x	movem.l	(a7)+,a4
	rts

; 2.20 - 'DRVS': > D0 = the drive in stream mode: 0 stopped (the next read
; seeks: the CPU waits for the drive's answer), 1 seeking, 2 streaming
cdaudio_stream_state:
	movem.l	d1-d3/a0-a5,-(a7)
	SET_VAR_CONTEXT
	GETVAR_L	loader,a5
	moveq	#CD_STREAMSTATE,d0
	jsr	(a5)
	movem.l	(a7)+,d1-d3/a0-a5
	rts

; 2.15 - 'STRM', D1 = 1: stream mode, for a CD-slave reading a file part
; after part (a video player): the drive is not paused between 2 reads
; and there is no read delay, so reads that follow each other go on without
; a new seek. D1 = 0: back to normal (the drive is paused).
cdaudio_stream:
	movem.l	d1-d3/a0-a5,-(a7)
	SET_VAR_CONTEXT
	SETVAR_B	d1,cdstream
	lea	stream_memo_name(pc),a0	; 2.18: the file is searched again
	clr.l	(a0)
	GETVAR_L	loader,a5
	moveq	#CD_STREAM,d0
	jsr	(a5)
	movem.l	(a7)+,d1-d3/a0-a5
	moveq	#0,d0
	rts

; 2.17 - 'SGOT': > D0 = bytes the last read copied. With 'STRM' D1 = 2
; (stream mode, no wait) a read copies only the sectors already in the
; drive's ring and returns at once: a video player decodes meanwhile and
; reads again (its own player: no guess of what the drive delivered)
cdaudio_stream_got:
	movem.l	d1-d3/a0-a5,-(a7)
	SET_VAR_CONTEXT
	GETVAR_L	loader,a5
	moveq	#CD_STREAMGOT,d0
	jsr	(a5)
	movem.l	(a7)+,d1-d3/a0-a5
	rts

cdaudio_confirmed_playing:
; D0 out: -1 once genuinely confirmed playing since the last (re)start, 0 otherwise.
	moveq	#0,d0
	cmp.b	#1,playing_status(pc)
	bne.s	.cnfp_not_yet
	moveq	#-1,d0
.cnfp_not_yet
	rts

; 2026-09-16 (patch notes): no A0 save/restore needed - bclr/bset on an
; absolute address and moveq don't touch any address register. Restored
; here 2026-09-18 after the DMA-only transplant reintroduced it.
cdaudio_mute:
	bclr	#0,$bfe001
	moveq	#0,d0
	rts

cdaudio_unmute:
	bset	#0,$bfe001
	moveq	#0,d0
	rts

; test if track playing. If it doesn't, replay it
cdaudio_replay_track:
	movem.l	d0-A6,-(A7)
	SET_VAR_CONTEXT
	TSTVAR_B	realcd32_flag
	beq.b	.no_need_to_play
	TSTVAR_B	cdio_in_progress
	bne.b	.no_need_to_play
	bsr	cdaudio_service_async
	tst.b	cdaudio_async_cmd_len(pc)
	bne.b	.no_need_to_play
	IFD	CDAUDIO_RESUME_AFTER_DATA
	; 2026-09-19: dead calls removed - CDAUDIO_RESUME_STRICT_SUBQ IS
	; defined (build.ps1), so the IFND cdaudio_resume_tick_position call
	; was unreachable; CDAUDIO_RESUME_SUBQ_SYNC is never defined, so the
	; cdaudio_resume_maybe_subq_poll call was too. Both functions removed
	; entirely (see cd32dma.s_before_deadcode_cleanup_backup).
	bsr	cdaudio_resume_service_pending
	bsr	cdaudio_resume_check_confirm
	bsr	cdaudio_resume_soft_loop_check
	tst.b	cdaudio_async_cmd_len(pc)
	bne.b	.no_need_to_play
	tst.b	cdaudio_resume_pending(pc)
	bne.b	.no_need_to_play
	ENDC
	TSTVAR_W	cd_track_loop
	beq.b	.no_need_to_play
	; check if CD track is playing. If it does, check if looped
	GETVAR_W	cd_track_playing,d1
	beq.b	.no_need_to_play
	bsr	cdaudio_status
	cmp.l	#1,d0
	bne.b	.no_need_to_play
	; loop & cd stopped playing and we're in loop mode: play the same track
	moveq.l	#0,d0
	move.w	d1,d0
	moveq.l	#0,d1
	bsr	cdaudio_prepare_async_play
	bsr	cdaudio_service_async
.no_need_to_play
	movem.l	(a7)+,d0-A6
	rts

; Prepare a PLAY+UNPAUSE sequence for the current track without busy-waiting.
; D0: track number. TOC must already be available from an earlier blocking play.
cdaudio_prepare_async_play:
	move.l	d0,d6
	tst.w	toc_done
	beq.w	.play_error

	lea	$dff000,a6
	move.w	#$c008,$9a(a6)
	bset	#0,$bfe001

	move.l	d6,d0
	cmp.b	toc_total(pc),d0
	bcc.w	.play_error
	subq.w	#1,d0
	bmi.w	.play_error
	lsl.w	#2,d0
	lea	toc_data(pc),a1
	add.w	d0,a1
	move.b	(a1)+,d0
	btst	#6,d0	; data track?
	bne.w	.play_error
	lea	cmd_play+1(pc),a0
	; start
	move.b	(a1)+,(a0)+ ;M
	move.b	(a1)+,(a0)+ ;S
	move.b	(a1)+,(a0)+ ;F
	addq.l	#1,a1
	; end
	move.b	(a1)+,(a0)+ ;M
	move.b	(a1)+,(a0)+ ;S
	move.b	(a1)+,(a0) ;F

	IFD	CDAUDIO_RESUME_AFTER_DATA
	bsr	cdaudio_resume_store_cmd_start
	ENDC

	lea	play_status(pc),a0
	clr.w	(a0)
	lea	playing_status(pc),a0
	clr.b	(a0)		; avoid queueing another play while PLAY starts
	bsr	cdaudio_led_on
	lea	cmd_play(pc),a0
	moveq	#CDAUDIO_ASYNC_NEXT_UNPAUSE,d0
	bsr	cdaudio_async_start_cmd
	SETVAR_W	d6,cd_track_playing
.play_error:
	rts

cdaudio_guard_cmd_play_end:
	rts

cdaudio_cmd_play_end_sub_one_frame:
	lea	cmd_play+4(pc),a0
	tst.b	(a0)
	bne.b	.do_sub
	tst.b	1(a0)
	bne.b	.do_sub
	tst.b	2(a0)
	beq.b	.out
.do_sub
	addq.l	#2,a0
	tst.b	(a0)
	beq.b	.borrow_second
	move.b	(a0),d0
	bsr	cdaudio_dec_bcd_byte
	move.b	d0,(a0)
	rts
.borrow_second
	move.b	#$74,(a0)
	subq.l	#1,a0
	tst.b	(a0)
	beq.b	.borrow_minute
	move.b	(a0),d0
	bsr	cdaudio_dec_bcd_byte
	move.b	d0,(a0)
	rts
.borrow_minute
	move.b	#$59,(a0)
	subq.l	#1,a0
	tst.b	(a0)
	beq.b	.out
	move.b	(a0),d0
	bsr	cdaudio_dec_bcd_byte
	move.b	d0,(a0)
.out
	rts

cdaudio_dec_bcd_byte:
	subq.b	#1,d0
	move.b	d0,d1
	and.b	#$0f,d1
	cmp.b	#$0f,d1
	bne.b	.out
	subq.b	#6,d0
.out
	rts

	IFD	CDAUDIO_RESUME_AFTER_DATA
cdaudio_resume_reset:
	lea	cdaudio_resume_enabled(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_pending(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_ready(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_valid(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_delay(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_half(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_active(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_force_loop(pc),a0
	clr.b	(a0)
	; 2026-09-19: restored alongside cdaudio_resume_check_confirm - a reset
	; must also disarm any in-flight confirm/retry watch, or a stale one
	; could keep firing against a track that's no longer the one being
	; resumed.
	lea	cdaudio_resume_confirm_active(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_confirm_timeout(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_retry_count(pc),a0
	clr.b	(a0)
	IFD	CDAUDIO_RESUME_FAST_DATA_RESTART
	lea	cdaudio_resume_restart_beginning(pc),a0
	clr.b	(a0)
	ENDC
	; 2026-09-19: dead cdaudio_resume_subq_pending/timeout/countdown init
	; removed (CDAUDIO_RESUME_SUBQ_SYNC never defined) - those 3 fields'
	; own declarations removed too, see below.
	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
	lea	cdaudio_resume_stop_subq_pending(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_stop_subq_valid(pc),a0
	clr.b	(a0)
	ENDC
	lea	cdaudio_resume_track(pc),a0
	clr.w	(a0)
	lea	cdaudio_resume_frame_accum(pc),a0
	clr.w	(a0)
	lea	cdaudio_resume_msf(pc),a0
	clr.l	(a0)
	lea	cdaudio_resume_end_msf(pc),a0
	clr.l	(a0)
	rts

cdaudio_resume_store_cmd_start:
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.out
	lea	cmd_play+1(pc),a0
	lea	cdaudio_resume_msf(pc),a1
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	clr.b	(a1)
	lea	cdaudio_resume_valid(pc),a0
	st.b	(a0)
	lea	cdaudio_resume_half(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_frame_accum(pc),a0
	clr.w	(a0)
	lea	cdaudio_resume_pending(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_ready(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_delay(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_active(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_force_loop(pc),a0
	clr.b	(a0)
	IFD	CDAUDIO_RESUME_FAST_DATA_RESTART
	lea	cdaudio_resume_restart_beginning(pc),a0
	clr.b	(a0)
	ENDC
	; 2026-09-19: dead cdaudio_resume_subq_pending/timeout/countdown init
	; removed (CDAUDIO_RESUME_SUBQ_SYNC never defined).
	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
	lea	cdaudio_resume_stop_subq_pending(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_stop_subq_valid(pc),a0
	clr.b	(a0)
	ENDC
.out
	rts

cdaudio_resume_prepare_data_stop:
	movem.l	d0/a0,-(a7)
	SET_VAR_CONTEXT
	; 2026-09-19: dead cdaudio_resume_subq_pending/timeout clear removed
	; (CDAUDIO_RESUME_SUBQ_SYNC never defined).
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.out
	lea	cdaudio_resume_ready(pc),a0
	clr.b	(a0)
	TSTVAR_W	cd_track_playing
	beq.b	.out
	tst.b	cdaudio_resume_valid(pc)
	beq.b	.out
	IFD	CDAUDIO_RESUME_FAST_DATA_RESTART
	lea	cdaudio_resume_restart_beginning(pc),a0
	st.b	(a0)
	ELSE
	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
	bsr	cdaudio_resume_capture_stop_subq
	IFD	CDAUDIO_RESUME_STRICT_SUBQ
	tst.b	cdaudio_resume_stop_subq_valid(pc)
	beq.b	.out
	ENDC
	ENDC
	ENDC
	GETVAR_W	cd_track_playing,d0
	lea	cdaudio_resume_track(pc),a0
	move.w	d0,(a0)
	lea	cdaudio_resume_pending(pc),a0
	st.b	(a0)
.out
	movem.l	(a7)+,d0/a0
	rts

	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
cdaudio_resume_capture_stop_subq:
	movem.l	d0-d7/a0-a6,-(a7)
	SET_VAR_CONTEXT
	lea	cdaudio_resume_stop_subq_valid(pc),a0
	clr.b	(a0)
	IFD	CDAUDIO_RESUME_STRICT_SUBQ
	; Only the response to this SubQ request may provide the resume MSF.
	lea	cdaudio_resume_valid(pc),a0
	clr.b	(a0)
	ENDC
	tst.w	toc_done
	beq.b	.out
	lea	cdaudio_resume_stop_subq_pending(pc),a0
	st.b	(a0)

	lea	$dff000,a6
	move.w	$1c(a6),d5	; INTENAR
	move.w	#$0008,$9a(a6)	; avoid re-entering the level 2 handler

	lea	AKIKO_BASE,a5
	moveq	#0,d7
	lea	cmd_subq(pc),a0
	bsr.w	sendcmd

	moveq	#CDAUDIO_RESUME_STOP_SUBQ_WINDOWS-1,d4
.poll_window
	moveq	#CDAUDIO_RESUME_STOP_SUBQ_POLLS-1,d6
.poll
	bsr	cd_level2_interrupt
	tst.b	cdaudio_resume_stop_subq_pending(pc)
	beq.b	.done
	move.w	#CDAUDIO_RESUME_STOP_SUBQ_WAIT_LINES,d0
	bsr	BeamDelay
	dbf	d6,.poll
	dbf	d4,.poll_window
	lea	cdaudio_resume_stop_subq_pending(pc),a0
	clr.b	(a0)
.done
	btst	#3,d5
	beq.b	.out
	move.w	#$8008,$9a(a6)
.out
	movem.l	(a7)+,d0-d7/a0-a6
	rts

cdaudio_resume_analyze_stop_subq:
	movem.l	d0-d2/a0-a1,-(a7)
	SET_VAR_CONTEXT
	lea	cdaudio_resume_stop_subq_pending(pc),a1
	tst.b	(a1)
	beq.b	.out
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.out
	TSTVAR_W	cd_track_playing
	beq.b	.out
	move.b	3(a0),d0
	and.b	#$0f,d0
	cmp.b	#1,d0
	bne.b	.out
	add.w	#10,a0
	lea	cdaudio_resume_msf(pc),a1
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	clr.b	(a1)
	lea	cdaudio_resume_stop_subq_pending(pc),a1
	clr.b	(a1)
	lea	cdaudio_resume_valid(pc),a1
	st.b	(a1)
	lea	cdaudio_resume_stop_subq_valid(pc),a1
	st.b	(a1)
	lea	cdaudio_resume_frame_accum(pc),a1
	clr.w	(a1)
.out
	movem.l	(a7)+,d0-d2/a0-a1
	rts
	ENDC

cdaudio_prepare_async_resume_play:
	movem.l	d0-d6/a0-a6,-(a7)
	SET_VAR_CONTEXT
	moveq.l	#0,d6
	move.w	cdaudio_resume_track(pc),d6
	beq.b	.play_error
	tst.w	toc_done
	beq.b	.play_error

	lea	$dff000,a6
	move.w	#$c008,$9a(a6)
	bset	#0,$bfe001

	move.l	d6,d0
	cmp.b	toc_total(pc),d0
	bcc.b	.play_error
	subq.w	#1,d0
	bmi.b	.play_error
	lsl.w	#2,d0
	lea	toc_data(pc),a1
	add.w	d0,a1
	move.b	(a1)+,d0
	btst	#6,d0	; data track?
	bne.b	.play_error
	; 2.16: resume only from a position inside the track and not in its
	; last seconds. The position is the SUBQ captured when a data read
	; stopped the drive: a read at the end of the track (or while the loop
	; restart was still seeking) gives the end or the next track - a PLAY
	; from there to the end never starts, and check_confirm used to resend
	; it forever (silence, the loop never came back). Play the track from
	; its start instead.
	lea	cdaudio_resume_msf(pc),a0
	bsr	cdaudio_msf_to_frames
	move.l	d0,d2			; resume position
	move.l	a1,a0
	bsr	cdaudio_msf_to_frames	; track start
	cmp.l	d0,d2
	bcs.b	.from_start
	lea	4(a1),a0
	bsr	cdaudio_msf_to_frames	; track end (next track start)
	sub.l	#CDAUDIO_RESUME_END_GUARD,d0
	cmp.l	d0,d2
	bcs.b	.in_track
.from_start
	lea	cdaudio_resume_active(pc),a0
	clr.b	(a0)
	move.l	d6,d0
	bsr	cdaudio_prepare_async_play
	bra.b	.play_error
.in_track
	lea	cmd_play+1(pc),a0
	lea	cdaudio_resume_msf(pc),a2
	move.b	(a2)+,(a0)+ ;M
	move.b	(a2)+,(a0)+ ;S
	move.b	(a2)+,(a0)+ ;F
	addq.l	#4,a1	; skip current track start MSF and next ctrl/adr
	move.b	(a1)+,(a0)+ ;M
	move.b	(a1)+,(a0)+ ;S
	move.b	(a1)+,(a0) ;F
	bsr	cdaudio_guard_cmd_play_end
	lea	cmd_play+4(pc),a0
	lea	cdaudio_resume_end_msf(pc),a1
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	clr.b	(a1)
	lea	cdaudio_resume_active(pc),a0
	st.b	(a0)
	lea	cdaudio_resume_force_loop(pc),a0
	clr.b	(a0)

	lea	play_status(pc),a0
	clr.w	(a0)
	lea	playing_status(pc),a0
	clr.b	(a0)
	bsr	cdaudio_led_on
	lea	cmd_play(pc),a0
	moveq	#CDAUDIO_ASYNC_NEXT_UNPAUSE,d0
	bsr	cdaudio_async_start_cmd
	SETVAR_W	d6,cd_track_playing
.play_error
	movem.l	(a7)+,d0-d6/a0-a6
	rts

; 2.16: A0 = BCD M,S,F > D0 = frames (75 per second)
cdaudio_msf_to_frames:
	movem.l	d1-d2,-(a7)
	moveq	#0,d1
	move.b	(a0),d1
	bsr.b	.bin
	move.l	d1,d2
	mulu.w	#60,d2
	moveq	#0,d1
	move.b	1(a0),d1
	bsr.b	.bin
	add.l	d1,d2
	mulu.w	#75,d2
	moveq	#0,d1
	move.b	2(a0),d1
	bsr.b	.bin
	add.l	d1,d2
	move.l	d2,d0
	movem.l	(a7)+,d1-d2
	rts
.bin	move.w	d1,d0
	lsr.w	#4,d0
	mulu.w	#10,d0
	and.w	#$0f,d1
	add.w	d0,d1
	rts

cdaudio_resume_after_cdio:
	movem.l	d0/a0,-(a7)
	tst.b	cdaudio_resume_pending(pc)
	beq.b	.out
	tst.b	cdaudio_resume_valid(pc)
	beq.b	.out
	move.w	cdaudio_resume_track(pc),d0
	beq.b	.out
	lea	cdaudio_resume_delay(pc),a0
	move.b	#CDAUDIO_RESUME_DELAY_TICKS,(a0)
	lea	cdaudio_resume_ready(pc),a0
	st.b	(a0)
.out
	movem.l	(a7)+,d0/a0
	rts

cdaudio_resume_service_pending:
	movem.l	d0/a0,-(a7)
	SET_VAR_CONTEXT
	tst.b	cdaudio_resume_pending(pc)
	beq.b	.out
	TSTVAR_B	cdio_in_progress
	bne.b	.out
	tst.b	cdaudio_async_cmd_len(pc)
	bne.b	.out
	tst.b	cdaudio_resume_ready(pc)
	beq.b	.out
	lea	cdaudio_resume_delay(pc),a0
	tst.b	(a0)
	beq.b	.resume_now
	subq.b	#1,(a0)
	bne.b	.out
.resume_now
	lea	cdaudio_resume_pending(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_ready(pc),a0
	clr.b	(a0)
	IFD	CDAUDIO_RESUME_FAST_DATA_RESTART
	tst.b	cdaudio_resume_restart_beginning(pc)
	beq.b	.precise_resume
	lea	cdaudio_resume_restart_beginning(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_active(pc),a0
	clr.b	(a0)
	moveq.l	#0,d0
	move.w	cdaudio_resume_track(pc),d0
	beq.b	.out
	moveq.l	#0,d1
	bsr	cdaudio_prepare_async_play
	bra.b	.arm_confirm
.precise_resume
	ENDC
	bsr	cdaudio_prepare_async_resume_play
.arm_confirm
	; 2026-09-19: restored - this confirm-and-retry watch (cdaudio_resume_
	; check_confirm, ticked every frame from cdaudio_replay_track) was
	; lost during the 2026-09-18 DMA transplant, same as CNFP was (CNFP
	; got restored then, this didn't). Instead of firing the resume and
	; hoping, arm a watch that verifies it actually took and retries if
	; not - see cdaudio_resume_check_confirm's own comment.
	lea	cdaudio_resume_confirm_active(pc),a0
	st.b	(a0)
	lea	cdaudio_resume_confirm_timeout(pc),a0
	move.b	#CDAUDIO_RESUME_CONFIRM_TIMEOUT_TICKS,(a0)
	lea	cdaudio_resume_retry_count(pc),a0
	clr.b	(a0)
.out
	movem.l	(a7)+,d0/a0
	rts

; 2026-09-19: cdaudio_resume_maybe_subq_poll removed - gated by
; CDAUDIO_RESUME_SUBQ_SYNC, never defined in build.ps1, no live caller
; (its one call site was removed earlier in this same pass).

; 2026-09-14 originally, restored 2026-09-19 (DMA port, see the comment at
; cdaudio_resume_service_pending's own .arm_confirm for why): don't just
; trust a resume-play command fired correctly - verify it (same "confirm,
; don't guess" principle already validated for OurRout's own CD sync this
; project) and retry if it didn't take. Ticked every frame from
; cdaudio_replay_track, same as the service routine above. playing_status
; is the same passively-updated flag CNFP already reads elsewhere - no
; extra command sent, safe to poll.
cdaudio_resume_check_confirm:
	movem.l	d0-d6/a0-a6,-(a7)
	SET_VAR_CONTEXT
	tst.b	cdaudio_resume_confirm_active(pc)
	beq.b	.out
	cmp.b	#1,playing_status(pc)
	bne.b	.not_yet
	; confirmed - genuinely playing again, we're done
	lea	cdaudio_resume_confirm_active(pc),a0
	clr.b	(a0)
	bra.b	.out
.not_yet
	lea	cdaudio_resume_confirm_timeout(pc),a0
	tst.b	(a0)
	beq.b	.timed_out
	subq.b	#1,(a0)
	bra.b	.out
.timed_out
	; mandatory condition (explicit project requirement): the CD MUST
	; resume playing - never give up and go silent. Retry forever, every
	; tick, until playing_status genuinely confirms success. Non-blocking:
	; this is still just a periodic re-arm, not a CPU spin loop, so the
	; rest of the machine keeps running while we wait - only the resume
	; attempt itself repeats indefinitely. cdaudio_resume_track/msf/
	; end_msf are all still intact (nothing here clears them) - just fire
	; the same resume play again.
	IFD	CDAUDIO_RESUME_FAST_DATA_RESTART
	tst.b	cdaudio_resume_active(pc)
	bne.b	.retry_precise
	moveq.l	#0,d0
	move.w	cdaudio_resume_track(pc),d0
	beq.b	.out
	moveq.l	#0,d1
	bsr	cdaudio_prepare_async_play
	bra.b	.retry_rearm
.retry_precise
	ENDC
	; 2.16: the precise resume did not take after a few tries: never
	; give up, but from the start of the track (still retried forever)
	lea	cdaudio_resume_retry_count(pc),a0
	cmp.b	#CDAUDIO_RESUME_PRECISE_TRIES,(a0)
	bcc.b	.retry_start
	addq.b	#1,(a0)
	bsr	cdaudio_prepare_async_resume_play
	bra.b	.retry_rearm
.retry_start
	lea	cdaudio_resume_active(pc),a0
	clr.b	(a0)
	moveq.l	#0,d0
	move.w	cdaudio_resume_track(pc),d0
	beq.b	.out
	bsr	cdaudio_prepare_async_play
.retry_rearm
	lea	cdaudio_resume_confirm_timeout(pc),a0
	move.b	#CDAUDIO_RESUME_CONFIRM_TIMEOUT_TICKS,(a0)
.out
	movem.l	(a7)+,d0-d6/a0-a6
	rts

cdaudio_resume_soft_loop_check:
	movem.l	d0-d6/a0-a6,-(a7)
	SET_VAR_CONTEXT
	tst.b	cdaudio_resume_active(pc)
	beq.b	.out
	TSTVAR_B	cdio_in_progress
	bne.b	.out
	tst.b	cdaudio_async_cmd_len(pc)
	bne.b	.out
	TSTVAR_W	cd_track_loop
	beq.b	.out
	tst.b	cdaudio_resume_force_loop(pc)
	bne.b	.restart_from_beginning
	IFD	CDAUDIO_RESUME_HW_END_LOOP_TEST
	bra.b	.out
	ENDC
	TSTVAR_W	cd_track_playing
	beq.b	.out
	cmp.b	#1,playing_status(pc)
	bne.b	.out
	bsr	cdaudio_resume_reached_end
	tst.b	d0
	beq.b	.out
.restart_from_beginning
	moveq.l	#0,d0
	move.w	cdaudio_resume_track(pc),d0
	beq.b	.out
	lea	cdaudio_resume_force_loop(pc),a0
	clr.b	(a0)
	lea	cdaudio_resume_active(pc),a0
	clr.b	(a0)
	moveq.l	#0,d1
	bsr	cdaudio_prepare_async_play
	bsr	cdaudio_service_async
.out
	movem.l	(a7)+,d0-d6/a0-a6
	rts

cdaudio_resume_reached_end:
	lea	cdaudio_resume_msf(pc),a0
	lea	cdaudio_resume_end_msf(pc),a1
	move.b	(a0)+,d0
	cmp.b	(a1)+,d0
	bhi.b	.reached
	bcs.b	.not_reached
	move.b	(a0)+,d0
	cmp.b	(a1)+,d0
	bhi.b	.reached
	bcs.b	.not_reached
	move.b	(a0)+,d0
	cmp.b	(a1)+,d0
	bcs.b	.not_reached
.reached
	moveq	#1,d0
	rts
.not_reached
	moveq	#0,d0
	rts

	IFD	CDAUDIO_RESUME_SUBQ_SYNC
cdaudio_resume_analyze_subq:
	movem.l	d0-d2/a0-a2/a4,-(a7)
	SET_VAR_CONTEXT
	move.l	a0,a2
	lea	cdaudio_resume_subq_pending(pc),a1
	tst.b	(a1)
	beq.b	.ignore
	clr.b	(a1)
	lea	cdaudio_resume_subq_timeout(pc),a1
	clr.b	(a1)
	lea	cdaudio_resume_subq_countdown(pc),a1
	move.b	#CDAUDIO_RESUME_SUBQ_INTERVAL_TICKS,(a1)
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.out
	TSTVAR_B	cdio_in_progress
	bne.b	.out
	TSTVAR_W	cd_track_playing
	beq.b	.out
	move.b	3(a0),d0
	and.b	#$0f,d0
	cmp.b	#1,d0
	bne.b	.out
	add.w	#10,a0
	lea	cdaudio_resume_msf(pc),a1
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	clr.b	(a1)
	lea	cdaudio_resume_valid(pc),a1
	st.b	(a1)
	lea	cdaudio_resume_half(pc),a1
	clr.b	(a1)
	lea	cdaudio_resume_frame_accum(pc),a1
	clr.w	(a1)
	tst.b	cdaudio_resume_active(pc)
	beq.b	.out
	move.b	5(a2),d0
	bsr	cdaudio_bcd_to_bin_byte
	moveq.l	#0,d1
	move.w	cdaudio_resume_track(pc),d1
	cmp.w	d1,d0
	beq.b	.out
	lea	cdaudio_resume_force_loop(pc),a1
	st.b	(a1)
	bra.b	.out
.ignore
	tst.w	toc_done
	beq.b	.out
.out
	movem.l	(a7)+,d0-d2/a0-a2/a4
	rts

cdaudio_bcd_to_bin_byte:
	move.b	d0,d2
	lsr.b	#4,d2
	lea	bcdtens(pc),a1
	move.b	0(a1,d2.w),d2
	and.b	#15,d0
	add.b	d2,d0
	and.w	#$00ff,d0
	rts
	ENDC

cdaudio_resume_tick_position:
	movem.l	d0-d2/a0,-(a7)
	SET_VAR_CONTEXT
	tst.b	cdaudio_resume_enabled(pc)
	beq.b	.out
	tst.b	cdaudio_resume_valid(pc)
	beq.b	.out
	TSTVAR_B	cdio_in_progress
	bne.b	.out
	TSTVAR_W	cd_track_playing
	beq.b	.out
	moveq	#CDAUDIO_PAL_VBL_PER_SECOND,d2
	TSTVAR_L	ntsc_flag
	bne.b	.video_rate_ntsc
	bra.b	.video_rate_ok
.video_rate_ntsc
	moveq	#CDAUDIO_NTSC_VBL_PER_SECOND,d2
.video_rate_ok
	lea	cdaudio_resume_frame_accum(pc),a0
	move.w	(a0),d0
	add.w	#CDAUDIO_FRAMES_PER_SECOND,d0
.emit_frame
	cmp.w	d2,d0
	bcs.b	.store_accum
	sub.w	d2,d0
	move.w	d0,(a0)
	bsr	cdaudio_resume_add_frame
	lea	cdaudio_resume_frame_accum(pc),a0
	move.w	(a0),d0
	bra.b	.emit_frame
.store_accum
	move.w	d0,(a0)
.out
	movem.l	(a7)+,d0-d2/a0
	rts

cdaudio_resume_add_frame:
	lea	cdaudio_resume_msf+2(pc),a0
	move.b	(a0),d0
	bsr	cdaudio_resume_inc_bcd_byte
	cmp.b	#$75,d0
	bcs.b	.store
	moveq	#0,d0
	move.b	d0,(a0)
	subq.l	#1,a0
	move.b	(a0),d0
	bsr	cdaudio_resume_inc_bcd_byte
	cmp.b	#$60,d0
	bcs.b	.store
	moveq	#0,d0
	move.b	d0,(a0)
	subq.l	#1,a0
	move.b	(a0),d0
	bsr	cdaudio_resume_inc_bcd_byte
.store
	move.b	d0,(a0)
	rts

cdaudio_resume_inc_bcd_byte:
	addq.b	#1,d0
	move.b	d0,d1
	and.b	#$0f,d1
	cmp.b	#$0a,d1
	bcs.b	.out
	addq.b	#$06,d0
.out
	rts
	ENDC

cdaudio_async_reset:
	lea	cdaudio_async_cmd_len(pc),a0
	clr.b	(a0)
	lea	cdaudio_async_cmd_pos(pc),a0
	clr.b	(a0)
	lea	cdaudio_async_cmd_next(pc),a0
	clr.b	(a0)
	rts

; Read and cache the CD TOC before the game starts. This keeps the first
; in-game cdaudio_play_track call on the non-blocking path.
cdaudio_cache_toc:
	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	movem.l	d0-d7/a0-a6,-(a7)
	SET_VAR_CONTEXT
	TSTVAR_B	realcd32_flag
	beq.b	.dma_out
	tst.w	toc_done
	bne.b	.dma_out
	GETVAR_L	loader,a5
	moveq	#CD_AUDIO_DMA_GETTOC,d0
	moveq	#0,d1
	jsr	(a5)
	tst.l	d0
	bne.b	.dma_out
	move.l	d1,d6		; last physical track
	beq.b	.dma_out
	move.l	d6,d0
	addq.l	#1,d0		; tracks plus lead-out entry
	lea	toc_total(pc),a0
	move.b	d0,(a0)
	lea	toc_found(pc),a0
	move.b	d0,(a0)
	lea	toc_data(pc),a2
	moveq	#1,d5
.dma_toc_loop:
	move.l	d5,d1
	moveq	#CD_AUDIO_DMA_GETTOC,d0
	jsr	(a5)
	tst.l	d0
	bne.b	.dma_failed
	cmp.l	d6,d5
	bls.b	.dma_normal_track
	moveq	#-1,d2		; lead-out marker used by the local TOC layout
.dma_normal_track:
	move.b	d2,(a2)+
	move.l	d1,d0
	swap	d0
	move.b	d0,(a2)+
	move.l	d1,d0
	lsr.l	#8,d0
	move.b	d0,(a2)+
	move.b	d1,(a2)+
	addq.l	#1,d5
	move.l	d6,d0
	addq.l	#1,d0
	cmp.l	d0,d5
	bls.b	.dma_toc_loop
	lea	toc_done(pc),a0
	st.b	(a0)
	bra.b	.dma_out
.dma_failed:
	lea	toc_total(pc),a0
	clr.b	(a0)
	lea	toc_found(pc),a0
	clr.b	(a0)
.dma_out:
	; CDL_AUDIO_DMA_GETTOC (cd32loader.asm) clobbers A4 (the engine's own
	; RelVar base, LEA locals(PC),A4) and never restores it. Re-establish
	; it unconditionally before returning to the caller - cdaudio_play_track
	; (and whatever it calls next, cdaudio_prepare_async_play in particular)
	; assumes A4 is still the real RelVar base and uses SETVAR_W/GETVAR_L
	; on it without re-deriving it itself. This corruption was latent in
	; the ORIGINAL code too (any successful GETTOC call already clobbered
	; A4 the same way) but rarely observable, since toc caching used to
	; only succeed later in gameplay, away from anything else A4-sensitive
	; running right after. The 2026-09-19 retry fix makes it succeed here,
	; for the very first time, right in the middle of the intro's own
	; _cdplay call chain - the black-screen regression on the second
	; attempt at this fix.
	SET_VAR_CONTEXT
	movem.l	(a7)+,d0-d7/a0-a6
	rts

; A0: command packet template
; D0.B: next async stage
cdaudio_async_start_cmd:
	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	move.b	d0,d5
	bsr.w	cdaudio_dma_queue_command
	bsr.w	cdaudio_async_reset
	cmp.b	#CDAUDIO_ASYNC_NEXT_UNPAUSE,d5
	bne.b	.dma_done
	lea	cmd_unpause(pc),a0
	bsr.w	cdaudio_dma_queue_command
.dma_done:
	rts

cdaudio_service_async:
	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	; Polling fallback for a missed level-2 edge. This is only called while
	; CDIO is idle, so it safely advances and drains the shared DMA parser.
	bsr.w	cd_level2_interrupt
	rts

; D0: track number
; D1: flags (0: loop play, 1: single play, 2: loop play with data resume)
cdaudio_play_track:
	movem.l	d0-A6,-(a7)
	move.l	d0,d6		; track number
	SET_VAR_CONTEXT

	IFD	CDAUDIO_RESUME_AFTER_DATA
	cmp.w	#2,d1
	beq.b	.resume_mode
	bsr	cdaudio_resume_reset
	bra.b	.resume_mode_done
.resume_mode
	lea	cdaudio_resume_enabled(pc),a0
	st.b	(a0)
	moveq.l	#0,d0
	move.w	cdaudio_resume_track(pc),d0
	beq.b	.resume_pending_check
	cmp.l	d6,d0
	beq.b	.resume_pending_check
	bsr	cdaudio_resume_reset
	lea	cdaudio_resume_enabled(pc),a0
	st.b	(a0)
.resume_pending_check
	tst.b	cdaudio_resume_pending(pc)
	beq.b	.resume_mode_done
	moveq.l	#0,d0
	move.w	cdaudio_resume_track(pc),d0
	cmp.l	d6,d0
	bne.b	.resume_mode_done
	moveq.l	#-1,d0
	CLRVAR_W	cd_track_playing
	SETVAR_W	d0,cd_track_loop
	bra.w	play_error
.resume_mode_done
	ENDC

	bsr	cdaudio_async_reset
	; enable level 2 interrupt
	lea $dff000,a6
	move.w #$c008,$9a(a6)
	
	; reset playing status
	lea	playing_status(pc),a0
	clr.b	(a0)		; so status is correct

	; Unmute CD32 CD audio
	bset #0,$bfe001
	; 2026-09-19: dead call to save_akiko_state removed (see that
	; function's own former site for details).
	
	moveq.l	#0,d2
	tst.w	d1
	beq.b	.loop_mode
	cmp.w	#2,d1
	bne.b	.loop_mode_done
.loop_mode
	moveq.l	#-1,d2	; 0 and 2 mean loop
.loop_mode_done
	CLRVAR_W	cd_track_playing
	SETVAR_W	d2,cd_track_loop

	tst.w	toc_done
	beq.b	.need_blocking_play
	move.l	d6,d0
	bsr	cdaudio_prepare_async_play
	bsr	cdaudio_service_async
	bra	play_error
.need_blocking_play
	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	bsr.w	cdaudio_cache_toc
	tst.w	toc_done
	beq.w	play_error
	move.l	d6,d0
	bsr.w	cdaudio_prepare_async_play
	bra.w	play_error

play_error:
	movem.l	(a7)+,d0-A6
	rts

sendcmd
	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	bra.w	cdaudio_dma_queue_command

cdaudio_dma_queue_command:
	movem.l	d0-d3/a0-a5,-(a7)
	SET_VAR_CONTEXT
	GETVAR_L	loader,a5
	moveq	#CD_AUDIO_DMA_QUEUE,d0
	jsr	(a5)
	movem.l	(a7)+,d0-d3/a0-a5
	rts

dma_layout_compat_table_1
	dc.b 1,1,1,1,12,2,1,1,4,1,2,0,0,0,0,0

dma_layout_compat_table_2
	dc.b 0,2,2,2,2,2,15,20,0,0,2,0,0,0,0,0

_cd_level2_handler:
	bsr	cd_level2_interrupt
	; this may have been CIA-A timer interrupt
	; remove if you handle CIA-A interrupts properly
	tst.b $bfed01
	move.w #$0008,$dff09c
	rte

; 2026-09-19: cd_level3_interrupt removed - was wrapped in IFEQ 1 (always
; false, 1 never equals 0), permanently dead/unfinished (own comment trails
; off "if so,"), no caller anywhere.

cd_level2_interrupt:
	; 2026-09-19: IFD CDAUDIO_AKIKO_DMA wrapper removed (permanently on).
	movem.l	d0-d2/a0-a5,-(sp)
	SET_VAR_CONTEXT
	GETVAR_L	loader,a5
	moveq	#CD_AUDIO_DMA_SERVICE,d0
	jsr	(a5)
.dma_fetch:
	lea	statusout(pc),a0
	moveq	#CD_AUDIO_DMA_FETCH,d0
	jsr	(a5)
	tst.w	d1
	beq.b	.dma_out
	; FETCH advances A0 while copying. The status parser, like the original
	; byte-port path, must receive the beginning of the complete packet.
	lea	statusout(pc),a0
	bsr.w	analyze_status
	bra.b	.dma_fetch
.dma_out:
	movem.l	(sp)+,d0-d2/a0-a5
	rts

; called from level 2 interrupt
analyze_status
	move.b (a0),d0
	and.b #15,d0
	; TEMP store value here
	;;bsr	log_byte

	cmp.b #6,d0 ;TOC/SUBQ
	bne.w .nottoc
	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
	tst.b	cdaudio_resume_stop_subq_pending(pc)
	beq.b	.not_stop_subq
	bsr	cdaudio_resume_analyze_stop_subq
	bra.w	.exitstatus
.not_stop_subq
	ENDC
	IFD	CDAUDIO_RESUME_SUBQ_SYNC
	tst.w	toc_done
	beq.b	.handle_toc
	bsr	cdaudio_resume_analyze_subq
	bra.w	.exitstatus
.handle_toc
	ENDC
	lea bcdtens(pc),a2
	lea toc_data(pc),a1
	moveq #0,d0
	move.b 5(a0),d0 ;track (bcd)
	
	; TEMP store value here
	;;bsr	log_byte
	
	cmp.b #$a0,d0
	bcs.s .notax
	cmp.b #$a2,d0 ;last msf
	bne.s .nota2
	lea	toc_total(pc),a4
	tst.b (a4); toc_total ;zero? something is wrong.
	beq.w .exitstatus
	move.b toc_total(pc),d0
	subq.b #1,d0
	lsl.w #2,d0
	add.w d0,a1
	tst.b (a1) ;have already?
	bne.w .exitstatus
	; last MSF
	st.b (a1)+
	add.w #10,a0
	move.b (a0)+,(a1)+ ;M (bcd)
	move.b (a0)+,(a1)+ ;S (bcd)
	move.b (a0)+,(a1)+ ;F (bcd)
	lea	toc_found(pc),a4
	addq.b #1,(A4); toc_found
	bra.w .exitstatus
.nota2
	cmp.b #$a1,d0 ;last track
	bne.w .exitstatus
	move.b 10(a0),d0 ;last track number (bcd)
	move.b d0,d1
	lsr.b #4,d1
	move.b 0(a2,d1.w),d1
	and.b #15,d0
	add.b d0,d1
	addq.b #1,d1
	lea	toc_total(pc),a4
	move.b d1,(A4); toc_total ;save total tracks+1
	bra.w .exitstatus
	; normal track entry
.notax
	moveq #0,d1
	move.b d0,d1
	lsr.b #4,d1
	move.b 0(a2,d1.w),d1
	and.b #15,d0
	add.b d0,d1
	subq.b #1,d1 ;min 1
	bmi.w .exitstatus
	cmp.b #99,d1 ;max 99
	bhi.w .exitstatus
	move.w d1,d0
	lsl.w #2,d1 ;*4
	add.w d1,a1
	tst.b (a1)
	bne.s .exitstatus ;already filled
	move.b 3(a0),d0
	move.b d0,d1
	and.b #15,d0
	cmp.b #1,d0 ;position entry?
	bne.s .exitstatus
	move.b d1,(a1)+ ; ctrladr
	add.w #10,a0
	move.b (a0)+,(a1)+ ;M (bcd)
	move.b (a0)+,(a1)+ ;S (bcd)
	move.b (a0)+,(a1)+ ;F (bcd)
	lea	toc_found(pc),a4
	addq.b #1,(A4); toc_found
	bra.s .exitstatus
	
.nottoc
	; don't change, most play status bits
	; are unknown and not checked by
	; existing code, this does same
	; tests as KS ROM code.
	cmp.b #4,d0 ;play status
	bne.s .notplay
	move.b 1(a0),d1
	lea	play_status(pc),a4
	clr.b (A4); play_status
	move.b d1,(1,A4) ; play_status+1
	and.b #$78,d1
	lea	playing_status(pc),a4
	tst.b (A4)  ;playing_status
	bne.s .notstart
	cmp.b #8,d1
	bne.s .notstart
	; now playing
	move.b #1,(A4); playing_status
	bra.s .notplay
.notstart
	cmp.b #1,(A4) ; playing_status
	bne.s .notplay
	tst.b d1
	bne.s .notplay
	; end reached
	move.b #-1,(A4); playing_status	
.notplay

.exitstatus
	rts

bcdtens
	dc.b 0,10,20,30,40,50,60,70,80,90
	even

cmd_toc
	dc.b $04, $00,$00,$00, $00,$00,$00, $03,$00,$00,$00,$00

cmd_play
	dc.b $04, $00,$00,$00, $00,$00,$00, $00,$00,$00,$04,$00
	; $4 + BCD START MSF + BCD END MSF

cmd_stop
	dc.b $01

cmd_pause
	dc.b $02

cmd_unpause
	dc.b $03

cmd_led_on
	dc.b $05,$01

cmd_led_off
	dc.b $05,$00

; drive LED lit while a CD audio track plays (the CD32's own drive command,
; not the power LED / audio filter bit of the CIA)
cdaudio_led_state
	dc.b 0
	even
cdaudio_led_on:
	movem.l	a0,-(a7)
	lea	cdaudio_led_state(pc),a0
	st.b	(a0)
	lea	cmd_led_on(pc),a0
	bsr.w	sendcmd
	movem.l	(a7)+,a0
	rts
cdaudio_led_off:
	movem.l	a0,-(a7)
	lea	cdaudio_led_state(pc),a0
	tst.b	(a0)
	beq.b	.x		; already off: nothing to send
	sf.b	(a0)
	lea	cmd_led_off(pc),a0
	bsr.w	sendcmd
.x	movem.l	(a7)+,a0
	rts

cmd_subq
	dc.b $06

cmd_info
	dc.b $07

	even

play_status
	dc.w -1
playing_status
	dc.b 0
	; flag to avoid rescanning toc each time a track is played
	; thanks John Girvin for the change!
toc_done:
	dc.b	0
	even

TOC_SIZE = 4

toc_total
	dc.b 0 ;tracks+1
toc_found
	dc.b 0
	; very minimal toc data
	;0 = CTRL/ADR field
	;1 = M (BCD)
	;2 = S (BCD)
	;3 = F (BCD)
toc_data
	dcb.b TOC_SIZE*100,0

oldakikointena
	dc.l 0
oldakikodma
	dc.l 0
oldintena
	dc.w 0
oldlev2
	dc.l 0
	
statuspacket_size
	dc.w 0
statuspacket_offset
	dc.w 0
statuspacket_start_addr
	dc.l 0

statusoffset
	dc.w 0
statusout
	IFD CD32DEBUG
	dcb.b 65536,0
	ELSE
	; technically only 22 bytes needed
	; but added some extra space if sender
	; and receiver goes out of sync
	dcb.b 48,0
	ENDC
statusoutend

cdaudio_async_cmd_len
	dc.b	0
cdaudio_async_cmd_pos
	dc.b	0
cdaudio_async_cmd_next
	dc.b	0
cdaudio_async_cmd_index
	dc.b	0
cdaudio_async_cmd_buffer
	dcb.b	14,0	; 12 command bytes + checksum + slop
	; 2026-09-19: cdaudio_reinit_after_cdda_needed/_busy declarations
	; removed - CDAUDIO_SOFT_REINIT_AFTER_CDDA never defined, no
	; remaining reference anywhere (all call sites removed in this pass).
	IFD	CDAUDIO_RESUME_AFTER_DATA
cdaudio_resume_enabled
	dc.b	0
cdaudio_resume_pending
	dc.b	0
cdaudio_resume_ready
	dc.b	0
cdaudio_resume_valid
	dc.b	0
cdaudio_resume_delay
	dc.b	0
cdaudio_resume_half
	dc.b	0
cdaudio_resume_active
	dc.b	0
cdaudio_resume_force_loop
	dc.b	0
; 2026-09-19: restored alongside cdaudio_resume_check_confirm - confirm-
; and-retry state for the resume-play trigger (replaces blindly trusting
; a fixed pre-fire delay with actually verifying playback resumed, and
; retrying if it didn't).
cdaudio_resume_confirm_active
	dc.b	0
cdaudio_resume_confirm_timeout
	dc.b	0
cdaudio_resume_retry_count
	dc.b	0
	IFD	CDAUDIO_RESUME_FAST_DATA_RESTART
cdaudio_resume_restart_beginning
	dc.b	0
	ENDC
	IFD	CDAUDIO_RESUME_SUBQ_SYNC
cdaudio_resume_subq_pending
	dc.b	0
cdaudio_resume_subq_timeout
	dc.b	0
cdaudio_resume_subq_countdown
	dc.b	0
	ENDC
	IFD	CDAUDIO_RESUME_STOP_SUBQ_CAPTURE
cdaudio_resume_stop_subq_pending
	dc.b	0
cdaudio_resume_stop_subq_valid
	dc.b	0
	ENDC
	even
cdaudio_resume_track
	dc.w	0
cdaudio_resume_frame_accum
	dc.w	0
cdaudio_resume_msf
	dc.b	0,0,0,0
cdaudio_resume_end_msf
	dc.b	0,0,0,0
	ENDC
	even
