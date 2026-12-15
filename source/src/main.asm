	include	"macros.i"
	include	"whdload.i"
	include	"whdmacros.i"

	include	"exec/types.i"
	include	"exec/memory.i"
	include	"exec/libraries.i"
	include	"exec/execbase.i"

	include "dos/dos.i"
	include "dos/var.i"
	include "dos/dostags.i"
	include "dos/dosextens.i"
	include "intuition/intuition.i"
	include	"hardware/cia.i"
	include	"hardware/custom.i"
	include	"hardware/intbits.i"
	include	"graphics/gfxbase.i"
	include	"graphics/videocontrol.i"
	include	"graphics/view.i"
	include	"devices/console.i"
	include	"devices/conunit.i"
	include	"libraries/lowlevel.i"
	INCLUDE	"workbench/workbench.i"
	INCLUDE	"workbench/startup.i"
	
	include "lvo/exec.i"
	include "lvo/dos.i"
	include "lvo/lowlevel.i"
	include "lvo/graphics.i"

	include	"struct.i"

	XDEF	EntryPoint

	; 2026-09-16: single unified engine - the former preloadall_* twins
	; (a second, separately compiled copy of the whole engine) are gone,
	; PRELOADALL is now a runtime branch inside this one engine.
	XREF	reloc_start
	XREF	reloc_end
	XREF	pgloader
	XREF	pgloader_end

	XREF	whd_bootstrap
	XREF	debugger_nmi
	XREF	stop_akiko_activity
	
MIN_CDBUFFER_ADDRESS = $10000
	
; keymap.library
_LVOSetKeyMapDefault   equ     -30     ; Functions in V36 or higher (2.0)
_LVOAskKeyMapDefault   equ     -36
_LVOMapRawKey          equ     -42
_LVOMapANSI            equ     -48


MAJOR_VERSION = 2
MINOR_VERSION = 2
SUBMINOR_VERSION = 4

SET_VAR_CONTEXT:MACRO
	lea	reloc_start,A4
	ENDM
	
PARSEHEXARG:MACRO
	move.l	(A0)+,D0
	beq.b	.sk\@
	move.l	D0,A1
	bsr	HexStringToNum
	;tst.b	D0
	;beq.b	.sk\@
	SETVAR_B	D0,\1_keycode
.sk\@
	ENDM
	
EntryPoint:
	move.l	A7,OriginalStack
	move.l	A0,TaskArgsPtr
	move.l	D0,TaskArgsLength
	move.l	$4.w,_SysBase		;store execbase in fastmem
	move.l	_SysBase,a6		;exec base
	JSRLIB	Forbid
	sub.l	A1,A1
	JSRLIB	FindTask		;find ourselves
	move.l	D0,TaskPointer
	move.l	D0,A0
	move.l	(TC_SPLOWER,A0),D0
	add.l	#$100,D0	; 256 bytes for safety
	move.l	D0,TaskLower	; for task check
	move.l	#TaskName,LN_NAME(a0)	; sets task name
	move.l	#-1,pr_WindowPtr(A0)	;�no more system requesters (insert volume...)
	JSRLIB	Permit

	lea	dosname(pc),a1
	moveq.l	#0,d0
	JSRLIB	OpenLibrary
	move.l	d0,_DosBase

	move.l	TaskPointer(pc),A4
	tst.l	pr_CLI(A4)
	bne.b	.fromcli

	; gets wb message

	lea	pr_MsgPort(A4),A0
	JSRLIB	WaitPort
	lea	pr_MsgPort(A4),A0
	JSRLIB	GetMsg
	move.l	D0,RtnMess
	
	
.fromcli
	bsr	OpenOutput
	bsr	start
	
exit:
	SET_VAR_CONTEXT
	move.l	allocated_filecache(pc),d0
	beq.b	.nopreloadfree
	move.l	d0,a1
	move.l	allocated_filesize(pc),d0
	move.l	_SysBase,A6
	JSRLIB	FreeMem	
	clr.l	allocated_filecache
.nopreloadfree
	bsr	FreeMultiPreloadFiles
	tst.l	preloadall_flag
	beq.b	.nopreloadallfree
	bsr	FreePreloadAllFiles
.nopreloadallfree
	bsr	FreeLbaCacheAllFiles
	GETVAR_L	kick_and_rtb_size,d0
	beq.b	.nokickfree
	GETVAR_L	kickstart_ptr,A1
	move.l	_SysBase,A6
	JSRLIB	FreeMem
	SETVAR_L	#0,kick_and_rtb_size
.nokickfree
	move.l	slave_start(pc),d0
	beq.b	.nofree
	move.l	d0,a1
	move.l	slave_alloc_size(pc),d0
	move.l	_SysBase,A6
	JSRLIB	FreeMem
.nofree
	move.l	_DosBase(pc),D0
	beq.b	.skipcd
	move.l	rdargs_struct(pc),D1
	beq.b	.noargsfree		; already freed/not parsed
	move.l	D0,A6
	JSRLIB	FreeArgs
.noargsfree
	move.l	_SysBase,A6
	move.l	_DosBase(pc),D0
	beq.b	.skipcd
	move.l	d0,a1
	JSRLIB	CloseLibrary
.skipcd
	move.l	_SysBase,A6
	move.l	_LowlevelBase(pc),D0
	beq.b	.skipcl
	move.l	d0,a1
	JSRLIB	CloseLibrary
.skipcl

	; replies to workbench

	move.l	RtnMess(pc),d0
	tst.l	D0
	beq.b	.cliend

	JSRLIB	Forbid
	move.l	D0,A1
	JSRLIB	ReplyMsg
	; no permit here??
	JSRLIB	Permit
.cliend
	moveq.l	#0,D0
	rts

slave_alloc_error:
		SET_VAR_CONTEXT
		PRINT_MSG	error_prefix
		PRINT	"Cannot allocate "
		GETVAR_L	slaves_size,D0
		PRINTH	D0
		PRINTLN	" bytes for slave(s)"
		bra.b	CloseAll

ReadArgsErr:
		PRINT_ERROR_MSG	readargs_error
		PRINT_MSG	help
		bra.b	CloseAll
		
CloseAll:
	move.l	OriginalStack,A7
	bra	exit

; Relocates a single hunk executable already copied to its final address
; < A0 = hunk contents as read (code followed by the reloc hunks)
; < D1 = size read, A1 = final address, A2 = file header (8 longs)
; HUNK_RELOC32 and the short forms (RELOC32SHORT, DREL32) are applied,
; SYMBOL/DEBUG hunks skipped
RelocSlaveHunk:
	STORE_REGS
	cmp.l	#$3F3,(A2)		; HUNK_HEADER
	bne	.done
	cmp.l	#1,8(A2)		; single hunk only
	bne	.done
	move.l	28(A2),D0		; HUNK_CODE size in longs
	and.l	#$3FFFFFFF,D0
	lsl.l	#2,D0
	lea	(A0,D1.L),A3		; end of data read
	lea	(A0,D0.L),A2		; relocation hunks
	move.l	A1,D6			; relocation base
.next
	cmp.l	A3,A2
	bcc	.done
	move.l	(A2)+,D2
	and.l	#$3FFFFFFF,D2
	cmp.l	#$3EC,D2		; HUNK_RELOC32
	beq.b	.reloc32
	cmp.l	#$3FC,D2		; HUNK_RELOC32SHORT
	beq.b	.reloc16
	cmp.l	#$3F7,D2		; HUNK_DREL32 (short form in executables)
	beq.b	.reloc16
	cmp.l	#$3F0,D2		; HUNK_SYMBOL
	beq.b	.symbol
	cmp.l	#$3F1,D2		; HUNK_DEBUG
	beq.b	.debug
	bra	.done			; HUNK_END or anything else
.reloc32
	move.l	(A2)+,D3		; amount
	beq.b	.next
	addq.l	#4,A2			; hunk number (0)
.r32
	move.l	(A2)+,D4
	add.l	D6,(A1,D4.L)
	subq.l	#1,D3
	bne.b	.r32
	bra.b	.reloc32
.reloc16
	moveq	#0,D3
	move.w	(A2)+,D3		; amount
	beq.b	.align
	addq.l	#2,A2			; hunk number
.r16
	moveq	#0,D4
	move.w	(A2)+,D4
	add.l	D6,(A1,D4.L)
	subq.l	#1,D3
	bne.b	.r16
	bra.b	.reloc16
.align
	move.l	A2,D2
	sub.l	A0,D2
	and.w	#2,D2
	add.l	D2,A2			; back to long alignment
	bra.b	.next
.symbol
	move.l	(A2)+,D2		; name length in longs
	beq.b	.next
	and.l	#$FFFFFF,D2
	lsl.l	#2,D2
	add.l	D2,A2
	addq.l	#4,A2			; value
	bra.b	.symbol
.debug
	move.l	(A2)+,D2
	lsl.l	#2,D2
	add.l	D2,A2
	bra	.next
.done
	RESTORE_REGS
	rts

LoadSlave:
	SET_VAR_CONTEXT
	; *** Open the file

	move.l	#slave_name,D1
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,D6
	beq	.noslave	; very unlikely!

	; ** read the (single hunk) file header: code size for the relocation
	move.l	D6,D1
	move.l	#whd_slave_header,D2
	moveq	#$20,D3
	JSRLIB	Read
	; ** Read the contents
	move.l	D6,D1
	move.l	whd_slave_size,D3
	move.l	slave_start(pc),D2
	JSRLIB	Read
	; ** Close the file
	move.l	D6,D1
	JSRLIB	Close
	
	; now same thing for CD slave if exists
    ; (and hasn't been disabled)
	tst.b	cd_slave_name
	beq	.out
	move.l	#cd_slave_name,D1
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,D6
	beq	.nocdslave	; very unlikely!

	; ** read the (single hunk) file header
	move.l	D6,D1
	move.l	#cd_slave_header,D2
	moveq	#$20,D3
	JSRLIB	Read
	; ** Read the contents
	move.l	D6,D1
	move.l	cd_slave_size(pc),D3
	move.l	slave_start(pc),D2
	add.l	cd_slave_offset(pc),D2
	JSRLIB	Read
	; ** Close the file
	move.l	D6,D1
	JSRLIB	Close
.out	
	rts
.noslave
	PRINT_MSG	error_prefix
	PRINT		"Cannot read "
	PRINT_MSG	slave_name
	PRINTLN	
	bra	CloseAll
.nocdslave
	PRINT_MSG	error_prefix
	PRINT		"Cannot read "
	PRINT_MSG	cd_slave_name
	PRINTLN	
	bra	CloseAll

; the aim here is to see if a joystick is connected in port 1 with JOYPAD=2
; in that case, button remapping won't work, and so won't joypad detection
; if JOYPAD=2 AND joystick is connected in port 2 AND joypad is connected in port 1,
; then set JOYPAD=1 and map joypad 2 controls to joypad 1
;
; of course this only works on real hardware. On winuae, joystick/joypad detection fails

VTRANS:MACRO
	GETVAR_B	joy1_\1_keycode,D0
	SETVAR_B	D0,joy0_\1_keycode
	ENDM
	
CheckJoypads:
	SET_VAR_CONTEXT
    
    
	lea	lowname(pc),a1
	moveq.l	#0,d0
	move.l	$4.W,A6
	JSRLIB	OpenLibrary
	move.l	D0,_LowlevelBase
	beq.b	.nolowl	; A1200/A600: maybe not present: who cares?
	move.l	D0,A6
    ; wait a while, first reads are unreliable (first detects a joystick even
    ; if joypad is connected, then detects joypad but no buttons...)
    ; I've seen a more delirious loop even in DeluxeGalaga code.
    ; I suppose the author went crazy and read the joypad 500 times!!
    ; better wait between the reads.
    move.l  #3,d2
.rloop
    move.l  #100,d0
    bsr BeamDelay
	moveq	#1,D0
	JSRLIB	ReadJoyPort
    dbf d2,.rloop
	move.l	d0,d1
    

	and.l	#JP_TYPE_MASK,D0
	cmp.l	#JP_TYPE_JOYSTK,D0
	bne.b	.exit		; no joystick in port 1: direct jump to button test
    
    ; now port 1 has a joystick. transfer control buttons to joypad 0 if
    ; joypad is connected in port 0
	moveq	#0,D0
	JSRLIB	ReadJoyPort
 
	moveq	#0,D0
	JSRLIB	ReadJoyPort
	move.l	d0,d1
	and.l	#JP_TYPE_MASK,D0
	cmp.l	#JP_TYPE_GAMECTLR,D0
	bne.b	.exit		; no joypad in port 0: forget it
	; 0: no joypad remapping
	; 1: joyport 0 remapping only
	; 2: joyport 1 remapping only (default)
	; 3: both joyports remapping

	GETVAR_L	joypad_flag,D0
	cmp.l	#2,D0		; port 1 and only port 1
	bne	.exit
	; we are in the target configuration, swap ports (doesn't seem to work)
	SETVAR_L	#1,joypad_flag		; port 1 remap only
	move.l	#1,swapjoy

	; set values for joypad 0 from values from joypad 1
	VTRANS	play
	VTRANS	red
	VTRANS	fwd
	VTRANS	bwd
	VTRANS	fwdbwd
	VTRANS	green
	VTRANS	blue
	VTRANS	yellow

.exit
 	; D1 has joypad state
	; if some button is pressed, enable CUSTOMx
	; don't consider RED button since it could be used to run the game on startup menus
;	btst	#JPB_BUTTON_RED,D1
;	beq.b	.nored	
;.nored
	; 2026-09-18: the per-button diagnostic color flash (colordelay_button)
	; removed per the user's request - it was flashing visibly during the
	; boot/PicBoot menu whenever a CD32 pad CUSTOM button was held. The
	; flag detection itself (customN_flag, cd_slave_name) is kept - only
	; the visual+delay is gone.
	btst	#JPB_BUTTON_BLUE,D1
	beq.b	.noblue
	SETVAR_L	#-1,custom1_flag
.noblue
	btst	#JPB_BUTTON_YELLOW,D1
	beq.b	.noyellow
	SETVAR_L	#-1,custom2_flag
.noyellow
	btst	#JPB_BUTTON_FORWARD,D1
	beq.b	.noforward
	SETVAR_L	#-1,custom5_flag
.noforward
	btst	#JPB_BUTTON_REVERSE,D1
	beq.b	.noreverse
	SETVAR_L	#-1,custom4_flag
.noreverse
	btst	#JPB_BUTTON_GREEN,D1
	beq.b	.nogreen
	SETVAR_L	#-1,custom3_flag
.nogreen
	btst	#JPB_BUTTON_PLAY,D1
	beq.b	.noplay
    ; as if cd slave hasn't been specified
	clr.b   cd_slave_name
.noplay
.nolowl
	rts

; < D0: rgb
colordelay_button:
	movem.l	d1,-(a7)
	move.l	d0,d1
	move.l	#$1000,d0
	bsr	colordelay
	movem.l	(a7)+,d1
	rts
	
colordelay:
; < D0: numbers of vertical positions to wait
; < D1: color $0rgb
.bd_loop1
	move.w  d0,-(a7)
    move.b	$dff006,d0	; VPOS
.bd_loop2
	move.w	d1,$dff180
	cmp.b	$dff006,d0
	beq.s	.bd_loop2
	move.w	(a7)+,d0
	dbf	d0,.bd_loop1
	rts
	
; < D0: Kickstart base name, D1: size, D5: CRC16
LoadKick:
	STORE_REGS
	SETVAR_L	D1,kicksize
	moveq.l	#0,D1
	move.w	D5,D1
	SETVAR_L	D1,kickcrc
	move.l	#kickstart_suffix,D1
	bsr	StrcpyAsm		; compose full filename

	move.l	D1,D0
	bsr	StrlenAsm
	move.l	D1,A0
	add.l	D0,A0
	move.l	A0,rtb_suffix_ptr
	; add .RTB suffix
	move.b	#'.',(a0)+
	move.b	#'R',(a0)+
	move.b	#'T',(a0)+
	move.b	#'B',(a0)+
	move.l	#kickstart_filename,D0
	; get RTB size
	bsr	GetFileLength
	move.l	D0,D4
	bmi	.nortb
	
	GETVAR_L	kicksize,D1
	GETVAR_L	kickcrc,D5


	add.l	D1,D0	; kick+RTB size
	SETVAR_L	D0,kick_and_rtb_size

	
	moveq.l	#0,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	SETVAR_L	D0,kickstart_ptr
	; now read the .RTB file
	move.l	#kickstart_filename,D1
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,D6
	beq	.nortb	; very unlikely!

	; ** Read the file
	move.l	D6,D1
	move.l	D4,D3	; read all file
	GETVAR_L	kickstart_ptr,D2
	ADDVAR_L	kicksize,d2
	JSRLIB	Read
	; ** Close the .RTB file
	move.l	D6,D1
	JSRLIB	Close
		

	; now read kickstart file (remove .RTB suffix)
	move.l	rtb_suffix_ptr(pc),A0
	clr.b	(A0)
	move.l	#kickstart_filename,D1
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,D6
	beq	.nortb
	; ** Read the file
	move.l	D6,D1
	GETVAR_L	kicksize,D3	; read all file
	GETVAR_L	kickstart_ptr,D2
	JSRLIB	Read
	; ** Close the kickstart file
	move.l	D6,D1
	JSRLIB	Close

	; perform CRC just in case

	GETVAR_L	kickstart_ptr,A0
	GETVAR_L	kicksize,d0
	bsr	CRC16
	cmp.w	D5,D0	; checks with provided CRC
	bne	.wrong_kick_crc

	RESTORE_REGS
	rts
	
.kickerr
	LEA	kickstart_filename(pc),A1
	bsr	Display
	PRINTLN
	bra	CloseAll
.nortb
	PRINT_MSG	error_prefix
	PRINTLN	"RTB file not found: "
	bra.b	.kickerr
.wrong_kick_crc:
	PRINT_MSG	error_prefix
	PRINTLN	"Wrong kickstart CRC for file "
	bra.b	.kickerr

rtb_suffix_ptr:
	dc.l	0
memconfig_value:
	dc.l	0
addchipmem_value:
	dc.l	0
addexpmem_value:
	dc.l	0
LinkSlaveInfo:
	SET_VAR_CONTEXT
	; first check CD slave if any
	tst.l	cd_slave_offset
	beq.b	.no_cd_slave
	move.l	slave_start,A1
	add.l	cd_slave_offset,A1
	move.l	$4(A1),D0
	cmp.l	#"CD32",D0
	beq.b	.cdslok
	PRINT_MSG	error_prefix
	PRINTLN	"CD Slave is illegal (no CD32LOAD prefix)"
	bra	CloseAll
.cdslok	
.no_cd_slave
	move.l	slave_start,A1
	move.l	$4(A1),D0
	cmp.l	#"WHDL",D0
	beq.b	.slok
	PRINT_MSG	error_prefix
	PRINTLN	"Slave is illegal (no WHDLOADS prefix)"
	bra	CloseAll
.slok
	cmp.w	#WHDLOAD_EMU_VERSION,ws_Version(A1)
	bls.b	.versionok
	PRINT_MSG	error_prefix
	PRINTLN	"Slave requires a newer WHDLoad version than 20"
	bra	CloseAll
.versionok
	; WHDLoad v20: alternate memory configuration chosen by MEMCONFIG
	move.l	memconfig_value(pc),D0
	beq.b	.nomemconfig
	cmp.w	#20,ws_Version(A1)
	bcs.b	.memconfigerr
	moveq.l	#0,D1
	move.w	ws_MemConfig(A1),D1
	beq.b	.memconfigerr
	lea	(A1,D1.L),A0
.memconfigloop
	tst.l	(A0)
	beq.b	.memconfigerr
	subq.l	#1,D0
	beq.b	.memconfigfound
	addq.l	#8,A0
	bra.b	.memconfigloop
.memconfigerr
	PRINT_MSG	error_prefix
	PRINTLN	"MEMCONFIG: no such memory configuration in the Slave"
	bra	CloseAll
.memconfigfound
	move.l	(A0)+,ws_BaseMemSize(A1)
	move.l	(A0),ws_ExpMem(A1)
.nomemconfig
	; WHDLoad v20: ADDCHIPMEM/ADDEXPMEM, KiB rounded up to 4 KiB
	move.l	addchipmem_value(pc),D0
	beq.b	.noaddchipmem
	bsr	.kib_to_bytes
	add.l	D0,ws_BaseMemSize(A1)
.noaddchipmem
	move.l	addexpmem_value(pc),D0
	beq.b	.noaddexpmem
	cmp.w	#8,ws_Version(A1)	; no ws_ExpMem before v8
	bcs.b	.noaddexpmem
	bsr	.kib_to_bytes
	tst.l	ws_ExpMem(A1)
	bpl.b	.addexp
	neg.l	D0		; optional ExpMem: grows the optional size
.addexp
	add.l	D0,ws_ExpMem(A1)
.noaddexpmem
	bra.b	.memdone
.kib_to_bytes
	addq.l	#3,D0
	lsr.l	#2,D0
	moveq.l	#12,D1
	lsl.l	D1,D0
	rts
.memdone
	move.l	force_chipmem,D0
	bne.b	.forcechip
	move.l	ws_BaseMemSize(A1),D0
.forcechip
	move.l	D0,ws_BaseMemSize(A1)
	SETVAR_L	D0,maxchip
	SETVAR_L	D0,top_game_mem

	SETVAR_W	ws_Flags(A1),whdflags
	move.w	ws_Version(A1),D2
	cmp.w	#16,D2
	bcc.b	.kick16
	; before v16 the Slave calls resload_LoadKick itself: preload the
	; image it names, the runtime call then finds it in ExpMem
	bsr	ScanLoadKick
	tst.l	D0
	beq.b	.nokick
	bra.b	.checkkick
.kick16
	moveq.l	#0,D0
	move.w	ws_kickname(A1),D0
	beq.b	.nokick
	add.l	A1,D0
	move.l	ws_kicksize(A1),D1
	move.w	ws_kickcrc(A1),D5
.checkkick
	; ATM cannot loadkick with rn/idehd
	;tst.l	idehd_flag
	;bne	.kickrnerror
	;tst.l	rncd_flag
	;bne	.kickrnerror
	; cannot LoadKick if alternate CDBUFFER is set
	TSTVAR_L	cdio_buffer_2
	beq.b	.canloadkick
	PRINT_MSG	error_prefix
	PRINTLN	"Cannot execute KickEmu slaves with CDBUFFER2 set"
	bra	CloseAll	
.canloadkick
	bsr	LoadKick
	
.nokick
	move.w	ws_Version(A1),D2
	cmp.w	#8,D2
	bcs.b	.noext				; not supported before version 8!
	move.l	ws_ExpMem(A1),D1
	beq.b	.noext				; no expansion memory required, no need to check force expmem
	bpl.b	.acceptexp
	; cannot afford optional memory unless forced
	neg.l	D1		; optional extsize
	tst.l	force_optional_memory_flag
	bne.b	.acceptexp
	; cancel expansion memory
	clr.l	ws_ExpMem(a1)
	bra.b	.noext
.acceptexp
	move.l	force_expmem,D0
	beq.b	.forceexp
	move.l	D0,D1
.forceexp
	SETVAR_L	D1,extsize
	ADDVAR_L	top_game_mem,D1
	SETVAR_L	D1,top_game_mem
	GETVAR_L	maxchip,D0

	move.l	D0,ws_ExpMem(A1)		; ext memory replaces ext size!
	;;add.l	D1,D0

.noext

	lea	data_str(pc),a0
	tst.b	(a0)
	bne.b	.nocurdir		; CurrentDir overridden: don't use data subdir from the slave
	
	; no DATA keyword on command line: read slave current dir
	moveq.l	#0,D0
	add.w	ws_CurrentDir(A1),D0
	beq	.nocurdir
	add.l	A1,D0	; sub directory
	move.l	d0,-(a7)
; < D1: dirname (modified)
; < D2: filename
; < D3: max buffer size

	LEAVAR	data_directory,A0
	move.l	A0,D1
	move.l	D0,D2
	move.l	#$80,D3
	bsr	AddPart
	move.l	(a7)+,d0
	
	; apply same thing to unhacked data directory
	lea	unhacked_data_directory(pc),A0
	move.l	A0,D1
	move.l	D0,D2
	move.l	#$80,D3
	bsr	AddPart
	
	
.nocurdir	
	IFEQ	1
	PRINT	"Base+exp mem size: "
	PRINTH	D0
	PRINTLN
	
	moveq.l	#0,D0
	move.w	ws_Flags(A1),D0
	PRINT	"Flags: "
	PRINTH	D0
	PRINTLN
	ENDC

	SETVAR_B	ws_keyexit(A1),quitkey
	move.b	#$7E,ws_keydebug(A1) ; trash the keydebug so slaves which hardcode debug stuff won't trigger it

	rts

.kickrnerror:
		SET_VAR_CONTEXT
		PRINT_MSG	error_prefix
		PRINT	"RNCD/IDEHD is not compatible with kickstart emulation (yet)"
		bra.b	CloseAll

vbr_alloc_error:
	PRINT_MSG	error_prefix
	PRINT	"Cannot allocate $100 bytes for VBR!!"
	bra	CloseAll
	
FreezeAll:
	MOVE.W	#$7FFF,intena+$DFF000
	MOVE.W	#$7FFF,dmacon+$DFF000
	MOVE.W	#$7FFF,intreq+$DFF000
	MOVE.W	#$7FFF,adkcon+$DFF000
	rts
ReadArgsString:
	dc.b	"SLAVE/A,CDSLAVE/K,DATA/K,CUSTOM/K,CUSTOM1/K/N,CUSTOM2/K/N,CUSTOM3/K/N,CUSTOM4/K/N,CUSTOM5/K/N,"
	dc.b	"FORCECHIP/K,FORCEEXP/K,FORCEOPT/S,"
	dc.b	"NTSC/S,PAL/S,BUTTONWAIT/S,FILTEROFF/S,D/S,PRETEND=TEST/S,NOVBRMOVE/S,CPUCACHE/S,IDEHD/S,DISKUNIT/K/N,"
	dc.b	"JOYPAD/K/N,"
	dc.b	"JOY1RED/K,JOY1GREEN/K,JOY1YELLOW/K,JOY1BLUE/K,JOY1FWD/K,JOY1BWD/K,JOY1PLAY/K,JOY1FWDBWD/K,"
	dc.b	"JOY1RIGHT/K,JOY1LEFT/K,JOY1UP/K,JOY1DOWN/K,"
	dc.b	"JOY0RED/K,JOY0GREEN/K,JOY0YELLOW/K,JOY0BLUE/K,JOY0FWD/K,JOY0BWD/K,JOY0PLAY/K,JOY0FWDBWD/K,"
	dc.b	"JOY0RIGHT/K,JOY0LEFT/K,JOY0UP/K,JOY0DOWN/K,"
	dc.b	"VK/K,VM/K,VMDELAY/K/N,VMMODDELAY/K/N,VMMODBUT/K,"
	dc.b	"CDBUFFER/K,CDBUFFER2/K,FREEBUFFER/K,NB_READ_RETRIES/K/N,CDFREEZE/S,NOBUFFERCHECK/S,RETRYDELAY/K/N,READDELAY/K/N,RESLOAD_TOP/K,TIMEOUT/K/N,AUTOREBOOT/S,"
	dc.b	"FREEZEKEY/K,FILECACHE/S,PRELOAD/K,PRELOAD1/K,PRELOAD2/K,PRELOAD3/K,PRELOAD4/K,PRELOAD5/K,PRELOAD6/K,PRELOAD7/K,PRELOADALL/S,CACHELBAALL/S,USEFASTMEM/S,MASKINT2/S,MASKINT6/S,CDX1/S,DEBUG/S,FAILSAFE/S,ADAPTIVEDELAY/K,MEMCONFIG/K/N,ADDCHIPMEM/K/N,ADDEXPMEM/K/N"		; PRELOAD is different from WHDLoad option
	dc.b	0
	even
	
start:
	tst.l	RtnMess
	bne	.wbunsup
	
	SET_VAR_CONTEXT
	CLRVAR_L	preload_cache_start
	CLRVAR_L	preload_cache_end
	CLRVAR_L	lba_cache_entries
	CLRVAR_L	lba_cache_entries_end
	CLRVAR_L	lba_cache_count
	; see how much chipmem we have (lame!!)
	move.l	#10,D0
	move.l	#MEMF_CHIP|MEMF_REVERSE,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	move.l	d0,d4
	move.l	d0,a1
	move.l	#10,D0
	JSRLIB	FreeMem
	
	; round to the upper 512k
	add.l	#$80000,d4
	and.l	#$FFF80000,d4
	move.l	d4,d0
	SETVAR_L	d0,top_system_chipmem
	
	; with WinUAE with 4MB chip, MaxLocMem still returns $200000 whereas I can alloc blocks above $300000 using MEMF_REVERSE
	; so I'm not using it, since I use WinUAE 4MB setting to test CDBUFFER locations. The alloc method above works fine
	; when memory is not all taken of course!
	
	;move.l	MaxLocMem(a6),d0		; gives wrong results when chipmem is above 2MB (WinUAE)
	SETVAR_L	d0,resload_top	; TODO adapt if fastmem
	
	sub.l	#CD_BUFFER_SIZE,D0
	move.l	D0,max_cdbuffer_address
	
	; 3000 ~ 200 ms => time to wait between 2 reads when a fail occurs
	; should not be set to a value lower than that
	; tests on WinUAE show that game that work on real hardware have a 150ms delay between each ead
	; games using a lower value tend to fail
	SETVAR_L	#3000,retrydelay_value
	; time to wait between 2 reads, period (this will wait even if the reads are
	; far away from each other, there's no reliable way to time the calls since interrupts
	; can be disabled, too bad for counting the time with CIA or VBL
	SETVAR_L	#3000,readdelay_value
	SETVAR_L	#709379,eclock_freq	; PAL forced: TODO adapt NTSC
	SETVAR_L	#2,nb_retries
	; default values for joypad 1
	SETVAR_B	#$19,joy1_play_keycode	; P
	SETVAR_B	#$50,joy1_bwd_keycode	; F1
	SETVAR_B	#$51,joy1_fwd_keycode	; F2
	
	SETVAR_B	#$44,joy1_green_keycode	; RETURN
	SETVAR_B	#$40,joy1_blue_keycode	; SPACE
	SETVAR_B	#$64,joy1_yellow_keycode	; left-ALT
	SETVAR_B	#$45,joy1_fwdbwd_keycode	; ESC
	
	; default values for joypad 0
	SETVAR_B	#$19,joy0_play_keycode	; P	;(same as player 1)
	SETVAR_B	#$52,joy0_bwd_keycode	; F3
	SETVAR_B	#$53,joy0_fwd_keycode	; F4
	
	SETVAR_B	#$01,joy0_green_keycode	; 1
	SETVAR_B	#$02,joy0_blue_keycode	; 2
	SETVAR_B	#$41,joy0_yellow_keycode	; backspace
	SETVAR_B	#$45,joy0_fwdbwd_keycode	; ESC

	move.l	#ReadArgsString,d1
	move.l	#ProgArgs,d2
	moveq.l	#0,d3
	move.l	_DosBase,A6

	JSRLIB	ReadArgs

	move.l	d0,rdargs_struct		;NULL is OK
	beq	ReadArgsErr
	
	
	; ** copy the object name in a buffer

	
	lea	ProgArgs(pc),A0
	move.l	(A0)+,D0
	beq.b	.skn
	move.l	#slave_name,D1
	bsr	StrcpyAsm
.skn
	move.l	(A0)+,D0
	beq.b	.skcds
	LEA	cd_slave_name(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
.skcds
	move.l	(A0)+,D0
	beq.b	.skd
	LEA	data_str(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
.skd
	move.l	(A0)+,D0
	beq.b	.sku
	LEAVAR	custom_str,A1
	move.l	A1,D1
	bsr	StrcpyAsm
.sku
	SETVAR_L	#2,joypad_flag	; default: mapping on port 2 only

	; *** users flags
	
	move.l	(A0)+,D0
	beq.b	.skc1
	move.l	D0,A1
	SETVAR_L	(a1),custom1_flag
.skc1
	move.l	(A0)+,D0
	beq.b	.skc2
	move.l	D0,A1
	SETVAR_L	(a1),custom2_flag
.skc2
	move.l	(A0)+,D0
	beq.b	.skc3
	move.l	D0,A1
	SETVAR_L	(a1),custom3_flag
.skc3
	move.l	(A0)+,D0
	beq.b	.skc4
	move.l	D0,A1
	SETVAR_L	(a1),custom4_flag
.skc4
	move.l	(A0)+,D0
	beq.b	.skc5
	move.l	D0,A1
	SETVAR_L	(a1),custom5_flag
.skc5
	move.l	(A0)+,D0	; FORCECHIP
	beq.b	.nofchip
	move.l	D0,A1
	bsr	HexStringToNum
	tst.l	D0
	beq.b	.nofchip
	move.l	D0,force_chipmem
.nofchip
	move.l	(A0)+,D0	; FORCEEXP
	beq.b	.nofexp
	move.l	D0,A1
	bsr	HexStringToNum
	tst.l	D0
	beq.b	.nofexp
	move.l	D0,force_expmem
.nofexp
	move.l	(a0)+,force_optional_memory_flag	; FORCEOPT
		
	SETVAR_L	(A0)+,ntsc_flag		; Force NTSC
	bne.b	.skippal
	SETVAR_L	(A0),pal_flag		; Force PAL
.skippal
	add.l	#4,a0
	SETVAR_L	(A0)+,buttonwait_flag	; waits fire after loads to be able to read
	SETVAR_L	(A0)+,filteroff_flag			; CHANGE IT IF ADD OTHER TOOLTYPES BETWEEN
	SETVAR_L	(A0)+,d_flag			; CHANGE IT IF ADD OTHER TOOLTYPES BETWEEN
	move.l	(A0)+,pretend_flag
	SETVAR_L	(A0)+,novbrmove_flag
	SETVAR_L	(A0)+,cpucache_flag
	move.l	(A0)+,idehd_flag
	; 0-3
	move.l	(A0)+,D0
	beq.b	.skdu
	move.l	D0,A1
	move.l	(a1),diskunit_number
.skdu
	move.l	(A0)+,D0
	beq.b	.skjoy
	move.l	D0,A1
	; 0: no joypad remapping
	; 1: joyport 0 remapping only
	; 2: joyport 1 remapping only (default)
	; 3: both joyports remapping
	SETVAR_L	(a1),joypad_flag	
	beq.b	.skjoy
	st.b	explicit_joypad_option
.skjoy
	
	
	PARSEHEXARG	joy1_red
	PARSEHEXARG	joy1_green
	PARSEHEXARG	joy1_yellow
	PARSEHEXARG	joy1_blue
	PARSEHEXARG	joy1_fwd
	PARSEHEXARG	joy1_bwd
	PARSEHEXARG	joy1_play
	PARSEHEXARG	joy1_fwdbwd
	
	PARSEHEXARG joy1_right
	PARSEHEXARG joy1_left
	PARSEHEXARG joy1_up
	PARSEHEXARG joy1_down
	
	PARSEHEXARG	joy0_red
	PARSEHEXARG	joy0_green
	PARSEHEXARG	joy0_yellow
	PARSEHEXARG	joy0_blue
	PARSEHEXARG	joy0_fwd
	PARSEHEXARG	joy0_bwd
	PARSEHEXARG	joy0_play
	PARSEHEXARG	joy0_fwdbwd
	
	PARSEHEXARG joy0_right
	PARSEHEXARG joy0_left
	PARSEHEXARG joy0_up
	PARSEHEXARG joy0_down
	
	move.l  (A0)+,D0	; VK
	tst.b	D0
	beq.b	.skipvk
	move.l	D0,A1
	bsr	HexStringToNum
	tst.b	D0
	beq.b	.skipvk
	SETVAR_B	D0,vk_button
	
.skipvk
	move.l  (A0)+,D0	; VM
	tst.b	D0
	beq.b	.skipvm
	move.l	D0,A1
	bsr	HexStringToNum
	tst.b	D0
	beq.b	.skipvm
	SETVAR_B	D0,vm_button
.skipvm

	move.l		(A0)+,D0	; VMDELAY
	beq.b		.skipvmdelay
	move.l		D0,A1
	SETVAR_L	(a1),vm_delay
	SETVAR_B	#1,vm_enabled
	
.skipvmdelay
	move.l		(A0)+,D0	; VMMODDELAY
	beq.b		.skipvmoddelay
	move.l		D0,A1
	SETVAR_L	(a1),vm_modifierdelay
	SETVAR_B	#1,vm_enabled
	
.skipvmoddelay
	move.l  (A0)+,D0		; VMMODBUT
	tst.b	D0
	beq.b	.skipvmodifybutton
	move.l	D0,A1
	bsr	HexStringToNum
	tst.b	D0
	beq.b	.skipvmodifybutton
	SETVAR_B	D0,vm_modifierbutton
	
.skipvmodifybutton
	move.l	(A0)+,D0	; CDBUFFER
	beq.b	.skb
	LEA	cdio_asked_buf_str(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
	
	lea	cdio_asked_buf_str(pc),a1
	bsr	HexStringToNum
	; D0 holds main CDBUFFER address
	cmp.l	#MIN_CDBUFFER_ADDRESS,D0
	bcs	.buferror
	cmp.l	max_cdbuffer_address(pc),D0
	bcc	.buferror
	and.l	#$FFFF0000,d0	; align on 64k or won't work
	SETVAR_L	D0,cdio_buffer_1

.skb
; optional alternate CDBUFFER address
	move.l	(A0)+,D0	; CDBUFFER2
	beq.b	.skb2
	LEA	cdio_asked_buf_str(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
	
	lea	cdio_asked_buf_str(pc),a1
	bsr	HexStringToNum
	; D0 holds alternate CDBUFFER address
	cmp.l	#MIN_CDBUFFER_ADDRESS,D0
	bcs	.buferror
	cmp.l	max_cdbuffer_address(pc),D0
	bcc	.buferror
	and.l	#$FFFF0000,d0	; align on 64k or won't work
	; we want buffer 1 below buffer 2: force it
	; it will minimze the dynamic buffer selection tests
	GETVAR_L	cdio_buffer_1,D1
	cmp.l	D0,D1
	bcs.b	.ok
	; not what we want: swap them
	exg.l	D0,D1
	SETVAR_L	D1,cdio_buffer_1
.ok
	SETVAR_L	D0,cdio_buffer_2

.skb2
; optional FREEBUFFER address. When using CDBUFFER2, this is required
	move.l	(A0)+,D0		; FREEBUFFER
	beq.b	.skb3
	LEA	cdio_asked_buf_str(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
	
	lea	cdio_asked_buf_str(pc),a1
	bsr	HexStringToNum
	; D0 holds free/swap buffer address, can be anywhere
	cmp.l	max_cdbuffer_address(pc),D0
	bcc	.buferror
	SETVAR_L	D0,free_buffer

.skb3

	move.l	(A0)+,D0	; NB_READ_RETRIES
	beq.b	.skretries
	move.l	D0,A1
	SETVAR_L	(a1),nb_retries
.skretries
	SETVAR_L	(A0)+,cdfreeze_flag	; CDFREEZE
	SETVAR_L	(A0)+,nobuffercheck_flag	; NOBUFFERCHECK
	bne.b	.skc
	
	GETVAR_L	cdio_buffer_1,d0
	beq.b	.skc
	cmp.l	#MIN_CDBUFFER_ADDRESS,D0
	bcs	.buferror
	cmp.l	max_cdbuffer_address(pc),D0
	bcc	.buferror

.skc
	move.l	(A0)+,D0	; RETRYDELAY
	beq.b	.skrtd
	move.l	D0,A1
	SETVAR_L	(a1),retrydelay_value
.skrtd
	move.l	(A0)+,D0	; READDELAY
	beq.b	.skrd
	move.l	D0,A1
	SETVAR_L	(a1),readdelay_value
.skrd

	move.l	(A0)+,D0	; RESLOAD_TOP
	beq.b	.skrl
	LEA	cdio_asked_buf_str(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
	move.l	A1,D0
	bsr	ToUpperAsm
	
	lea	cdio_asked_buf_str(pc),a1
	bsr	HexStringToNum

	cmp.l	#$10000,D0
	bcs	.resload_error
	CMPVAR_L	top_system_chipmem,D0
	bcc	.resload_error
	
	SETVAR_L	d0,resload_top
	; if resload_top is set, enable nobuffercheck
	SETVAR_L	#1,nobuffercheck_flag
	
.skrl
	move.l	(A0)+,D0	; TIMEOUT
	beq.b	.skto
	move.l	D0,A1
	move.l	(a1),timeout_in_seconds
.skto
	SETVAR_L	(a0)+,autoreboot_flag

	move.l	(A0)+,D0
	beq.b	.skdk
	move.l	D0,A1
	bsr	HexStringToNum
	SETVAR_B	d0,freeze_key
.skdk
	SETVAR_L	(a0)+,filecache_flag
	
	move.l	(A0)+,D0
	beq.b	.skpreload
	lea	preload_file(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
	SETVAR_L	#1,filecache_flag	; PRELOAD implies FILECACHE
	SETVAR_L	#1,delay_cdinit_flag	; PRELOAD implies delay_cdinit_flag
.skpreload
	lea	multi_preload_files(pc),A2
	moveq	#PRELOAD_MULTI_MAX-1,D7
.multi_preload_args
	move.l	(A0)+,D0
	beq.b	.sk_multi_preload
	move.l	A2,D1
	bsr	StrcpyAsm
	SETVAR_L	#1,delay_cdinit_flag
.sk_multi_preload
	lea	PRELOAD_NAME_SIZE(A2),A2
	dbf	D7,.multi_preload_args
	move.l	(a0)+,preloadall_flag
	beq.b	.skpreloadall
	SETVAR_L	#1,delay_cdinit_flag
.skpreloadall
	move.l	(a0)+,cachelbaall_flag
	beq.b	.skcachelbaall
	tst.l	preloadall_flag
	beq.b	.skcachelbaall
	clr.l	cachelbaall_flag
.skcachelbaall
	SETVAR_L	(a0)+,use_fastmem
	SETVAR_L	(a0)+,mask_int_2_flag
	SETVAR_L	(a0)+,mask_int_6_flag
	SETVAR_L	(a0)+,cdreadspeedx1_flag	; only with Psygore reader
	SETVAR_L	(a0)+,debug_flag
	tst.l	(a0)+	; failsafe
	beq.b	.nofailsafe
	; failsafe activates flags which degrade CD32load features but give more chance
	; to programs to work: equivalent to JOYPAD=0 CDFREEZE CD1X
	; MASKINT6 isn't included because it can also cause issues
	; MASKINT2 isn't included because CDFREEZE overrides it
	SETVAR_L	#-1,cdreadspeedx1_flag
	SETVAR_L	#-1,cdfreeze_flag
	SETVAR_B	#0,vbl_redirect
	CLRVAR_L	joypad_flag
.nofailsafe
	move.l	(a0)+,d0	; ADAPTIVEDELAY/K string (or 0 if not given)
	beq.b	.noadaptivedelay
	move.l	d0,a1
	cmpi.b	#'O',(a1)+
	bne.b	.noadaptivedelay
	cmpi.b	#'F',(a1)+
	bne.b	.noadaptivedelay
	cmpi.b	#'F',(a1)+
	bne.b	.noadaptivedelay
	SETVAR_L	#-1,adaptivedelay_off_flag
.noadaptivedelay
	; WHDLoad v20 memory options
	move.l	(a0)+,d0	; MEMCONFIG/K/N: alternate ws_MemConfig set (1 = first)
	beq.b	.nomemconfig
	move.l	d0,a1
	move.l	(a1),memconfig_value
.nomemconfig
	move.l	(a0)+,d0	; ADDCHIPMEM/K/N: KiB added to BaseMem
	beq.b	.noaddchipmem
	move.l	d0,a1
	move.l	(a1),addchipmem_value
.noaddchipmem
	move.l	(a0)+,d0	; ADDEXPMEM/K/N: KiB added to ExpMem
	beq.b	.noaddexpmem
	move.l	d0,a1
	move.l	(a1),addexpmem_value
.noaddexpmem

	; end of arguments
    
	; swap joypad 1=>0 if joypad in port 0
	; also check if buttons pressed to enable CUSTOMx tooltypes
    ; and disable CD play
	bsr	CheckJoypads

	
	lea	cdx_name(pc),A0
	move.b	2(A0),D0
	add.l	diskunit_number(pc),D0	; CDx:
	move.b	D0,2(A0)
	move.l	A0,D0
	move.l	d0,a1
	bsr	ObjectExists
	tst.l	D0
	beq.b	.cdexists
	move.l	#1,idehd_flag	; CD does not exist: force IDE HD
.cdexists
	move.l	#slave_name,D1
	bsr	IsAbs
	; make slave name absolute
	tst.l	D0
	beq.b	.absok
	; get current dir string
	lea	nullname(pc),A0
	move.l	A0,D1
	move.l	#ACCESS_READ,D2
	move.l	_DosBase,A6
	JSRLIB	Lock
	move.l	D0,D4
	move.l	D0,D1
	lea		current_dir(pc),A0
	move.l	A0,D2
	move.l	#$100,D3
	JSRLIB	NameFromLock
	move.l	D4,D1
	JSRLIB	UnLock
	
	lea		current_dir(pc),A0
	move.l	A0,D1
	move.l	#slave_name,D2
	move.l	#$100,D3
	bsr	AddPart
	; transfer in slave_name
	move.l	A0,D0
	move.l	D2,D1
	bsr	StrcpyAsm
.absok
	move.l	#slave_name,D1
	; default: data_directory is the same as slave directory
	lea	unhacked_data_directory(pc),A0
	move.l	A0,D2
	bsr	Dirname

	move.l	#slave_name,D0
	lea	tmpstring2(pc),A0
	move.l	A0,D1
	bsr	StrcpyAsm
; hack data dir to CD0:/DH0:
.skipcolon:
	move.b	(a0),d1
	beq.b	.scout
	addq.l	#1,A0
	cmp.b	#':',d1
	bne.b	.skipcolon
	subq.l	#1,A0
	; turn device to CD0: (hack but 1: difficult to convert label to device and 2: CD0: could be a SCSI-CDROM anyway)
	move.l	diskunit_number(pc),d0
	add.b	#'0',d0
	move.b	d0,-(A0)
	tst.l	idehd_flag
	bne.b	.fromhd
	move.b	#'D',-(A0)
	move.b	#'C',-(A0)
	bra.b	.scout
.fromhd
	; from HD: we have to use RN loader
	SETVAR_B	#1,use_rn_loader
	move.b	#'H',-(A0)
	move.b	#'D',-(A0)
.scout

	; default: data_directory is the same as slave directory
	move.l	A0,D1
	LEAVAR	data_directory,A0
	move.l	A0,D2
	bsr	Dirname

; < D1: dirname (modified)
; < D2: filename
; < D3: max buffer size
; > D0: !=0 if ok, =0 if buffer overflow

	LEA	data_str(pc),A0
	tst.b	(a0)
	beq.b	.nodata
	move.l	A0,D2
	LEAVAR	data_directory,A0
	move.l	A0,D1
	move.l	#$80,D3
	bsr	AddPart
	
	LEA	data_str(pc),A0
	move.l	A0,D2
	lea	unhacked_data_directory(pc),A0
	move.l	A0,D1
	move.l	#$80,D3
	bsr	AddPart
	
.nodata
	GETVAR_L	top_system_chipmem,D4
	cmp.l	#$100000,D4
	bcc.b	.chipok
	PRINT_MSG	error_prefix
	PRINT	"Program needs at least 1MB chipmem, found "
	PRINTH	D4
	PRINTLN	" bytes."
	bra	CloseAll
.chipok
	; get slave size
	move.l	#slave_name,D0
	bsr	GetFileLength
	tst.l	D0
	bmi	.noslave
	sub.l	#$20,D0
	bmi	.noslave
	move.l	D0,whd_slave_size
	move.l	d0,d4
	
	tst.b	cd_slave_name
	beq.b	.nocdslave
	move.l	#cd_slave_name,d0
	bsr	GetFileLength
	sub.l	#$20,D0
	bmi	.nocdslave
	move.l	D0,cd_slave_size
	add.l	#4,d4
	and.l	#$FFFFFFFC,d4	; align 4 bytes
	move.l	d4,cd_slave_offset
	add.l	d0,d4			; add cd slave size
.nocdslave
	; slave + cdslave size + align
	SETVAR_L	d4,slaves_size
	move.l	d4,slave_alloc_size
	move.l	d4,d0
	; alloc slave memory
	;;move.l	slave_size(pc),d0
	move.l	#MEMF_PUBLIC,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	move.l	d0,slave_start
	beq	slave_alloc_error
	
	; check CD buffer consistency
	GETVAR_L	cdio_buffer_2,D0
	beq.b	.noaltcd
	TSTVAR_L	free_buffer
	bne.b	.fzok
	; error: free buffer is not defined
	PRINT_MSG	error_prefix
	PRINTLN	"When CDBUFFER2 is defined, FREEBUFFER must also be defined"
	bra	CloseAll
.fzok
	; would be good to check freezone overlap with buffers too

	GETVAR_L	cdio_buffer_1,D1
	cmp.l	D0,D1
	bne.b	.bdiff	; different addresses: OK
	; error: cd buffers are located at the same aligned address
	PRINT_MSG	error_prefix
	PRINTLN	"CDBUFFER2 must be located at a different location than CDBUFFER"
	bra	CloseAll
.bdiff
	sub.l	D0,D1
	bcc.b	.pos
	neg.l	D1
.pos
	cmp.l	#CD_BUFFER_SIZE,D1
	bcc.b	.noaltcd
	; check that CDBUFFER 1&2 are not too close
	PRINT_MSG	error_prefix
	PRINTLN	"CDBUFFER2 must be far enough of CDBUFFER (at least $20000 bytes)"
	bra	CloseAll	
.noaltcd
	tst.l	idehd_flag
	beq	.skipchk
	lea	data_str(pc),A1
	move.l	#ACCESS_READ,D2
	move.l	a1,d1
	move.l	_DosBase,a6
	JSRLIB	Lock
	move.l	d0,d1
	beq.b	.skipchk	; cannot happen
	
	move.l	d1,d3	; save lock
	move.l	#infobuffer,D2
	JSRLIB	Info
	tst.l	d0
	beq.b	.skipchk	; cannot happen
	
	lea	infobuffer(pc),a1
	move.l	(id_BytesPerBlock,a1),d0

	
	cmp.l	#$200,d0	; 512 block size or error
	beq.b	.sizeok
	PRINT_MSG	error_prefix
	move.l	d3,d1	; saved lock
	JSRLIB	UnLock		; unlock subdirectory
	PRINTLN	"Data disk block size must be 512 bytes"
	bra	CloseAll
.sizeok
	move.l	(id_DiskType,a1),d0
	clr.b	d0
	cmp.l	#$444F5300,d0
	beq.b	.typeok
	move.l	d3,d1	; saved lock
	JSRLIB	UnLock		; unlock subdirectory
	PRINT_MSG	error_prefix
	PRINTLN	"Data disk type should be DOS"
	bra	CloseAll
.typeok
	move.l	d3,d1	; saved lock
	JSRLIB	UnLock		; unlock subdirectory
	moveq.l	#0,d2
.skipchk

	
	; load slave from disk
	bsr	LoadSlave

	
	; display info about slave & fill structures
	bsr	LinkSlaveInfo
	; directory cache: appended to the resident Slave block (slaves_size)
	bsr	LoadDirCache

	; detect debugger and adapt resload_top if needed

	bsr	DetectDebugger
	
	; automatic cd buffer computation
	bsr	ComputeCdBuffer
	
	; store attnflags to rel zone
	bsr	ComputeAttnFlags
	; rawkey->ascii tables for WHDLTAG_KEYTRANS_GET, needs the OS
	bsr	MakeRawTable
	
	GETVAR_L	attnflags,D0	; save attnflags in fastmem
	btst	#AFB_68010,D0
	bne.b	.vbrok
	; 68000: force NOVBRMOVE
	SETVAR_L	#1,novbrmove_flag
.vbrok

	TSTVAR_L	novbrmove_flag
	beq.b	.novbm

	tst.b	explicit_joypad_option
	beq.b	.noejo
	; explicit joypad option set and NOVBRMOVE/68000 CPU:
	; enable special VBL interrupt remap to be able to enjoy remap on A600/68000/IDEHD or NOVBRMOVE
	SETVAR_B	#1,vbl_redirect
.noejo
	TSTVAR_L	mask_int_6_flag
	beq.b	.novbm
	PRINT_MSG	error_prefix
	PRINT	"NOVBRMOVE cannot be used alongside MASKINT6"
	bra	CloseAll	
.novbm
	lea	unhacked_data_directory(pc),A1
	move.l	A1,D0
	bsr	ObjectExists
	tst.l	d0
	beq.b	.data_exists
	PRINT_MSG	error_prefix
	PRINT		"Cannot lock "
	lea	unhacked_data_directory(pc),A1
	bsr	Display
	PRINTLN	
	bra	CloseAll
	
	
.data_exists
	; compute read buffer address (useful only if FILECACHE is on or RNCD/HD is needed
	GETVAR_L	top_game_mem,D0
	; don't forget to add RTB size or file will be corrupted by RTB copy
	; on whd bootstrap
	ADDVAR_L	kick_and_rtb_size,D0
	SUBVAR_L	kicksize,D0
	add.l	#$F,D0
	and.l	#$FFFFFFF0,D0		; align on $10 byte boundary
	SETVAR_L	D0,read_buffer_address
	
	; try to load file in cache
	tst.b	preload_file
	beq.b	.nopreload
	; if PRELOAD is set with some file, we try to AllocAbs the datablock computed
	; above to read the big file using AmigaOS ROM CD routines, supposedly more reliable
	; and also avoid interactions between game & cd loader
	
	; compose full path of preload file
; < D1: dirname (modified)
; < D2: filename
; < D3: max buffer size

	; TODO: if IDEHD mode and not DH0, PRELOAD won't be effective. But PRELOAD is not really useful in IDE mode
	LEAVAR	data_directory,A1
	move.l	a1,d0
	move.l	#tmpstring2,d1
	bsr		StrcpyAsm
	
	move.l	#preload_file,d2
	move.l	#200,D3
	bsr	AddPart
	
	move.l	#tmpstring2,d0
	bsr		GetFileLength
	move.l	d0,allocated_filesize	; save it
	bmi.b	.preload_file_error

	move.l	_SysBase,A6
	; here we allocate PRELOAD memory for the file passed as arguments
	TSTVAR_L	use_fastmem
	beq.b	.nofast
	move.l	#MEMF_FAST|MEMF_CLEAR,d1
	JSRLIB	AllocMem
	tst.l	d0
	beq	.fastfail
	; set NOBUFFERCHECK: fastmem is used, so it will work okay
	; and buffer check computation doesn't account for fastmem so better
	; disable it now or it will fail
	SETVAR_L	#1,nobuffercheck_flag
	bra.b	.cont
.nofast
	GETVAR_L	read_buffer_address,A1
	JSRLIB	AllocAbs		; caveat: if memory is taken, it won't work
.cont
	move.l	d0,allocated_filecache
	beq.b	.alloc_error

	; the value will be different because of rounding
	; that's why we added a $10 safety margin because previous bytes
	; will be used for RTB data end (and not allocated)
	SETVAR_L	d0,read_buffer_address	
	
	; all OK: load file in memory
	move.l	#tmpstring2,D1		; full file path
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,D6
	beq	.alloc_error	; very unlikely!!

	; ** Read the contents
	move.l	D6,D1
	move.l 	allocated_filesize(pc),D3
	move.l	allocated_filecache(pc),D2
	JSRLIB	Read

	; ** Close the file

	move.l	D6,D1
	JSRLIB	Close

	
	; register the file in the resload cache, else it would be useless to have read it
	move.l	#preload_file,d0
	LEAVAR	last_loaded_file,a0
	move.l	a0,d1
	bsr	StrcpyAsm
	SETVAR_L	allocated_filesize,last_loaded_filesize
	bra.b	.nopreload
.preload_file_error
	PRINT	"Warning: PRELOAD option cancelled: cannot lock file '"
	lea	tmpstring2(pc),A1
	bsr	Display
	PRINTLN	"'"
	bra.b	.nopreload
.alloc_error
	; could also happen for fast memory allocation failure, but in that case, we exit with a
	; fatal error instead
	PRINT	"Warning: PRELOAD option cancelled: cannot alloc absolute memory at "
	GETVAR_L	read_buffer_address,A1
	move.l	a1,d0
	PRINTH	d0
	PRINTLN
	
.nopreload
	tst.l	preloadall_flag
	beq.b	.domultipreload
	bsr	LoadPreloadAllFiles
	bra.b	.skipmultipreload
.domultipreload
	bsr	LoadMultiPreloadFiles
.skipmultipreload
	bsr	LoadLbaCacheAllFiles
	; 2026-09-15: RNLoader removed entirely - confirmed dead code for this
	; whole project series (only ever selected when the IDEHD startup-
	; sequence argument is present, which no project using this build
	; passes). Rochabian's own suggestion. Always use the Psygore CD
	; loader now (the awesome change Psygore made was to be able to load
	; a file partially, which allows to run more games. Big kudos for
	; that!) - no more idehd_flag branch, no more dual-loader memory cost.
	move.l	#pgloader_end,loader_len
	sub.l	#pgloader,loader_len
	move.l	#pgloader,loader_start
.relocend
	; 2026-09-16: one engine for both modes now - no second set of
	; addresses to pick between (PRELOADALL is decided at runtime inside
	; the engine itself, off preload_all_entries).
	move.l	#reloc_start,active_reloc_start
	move.l	#reloc_end,active_reloc_end
	move.l	#whd_bootstrap,active_whd_bootstrap
	move.l	active_reloc_end(pc),D0
	sub.l	active_reloc_start(pc),D0
	move.l	d0,reloc_len	; relocatable but not optional I/O code
	add.l	loader_len,d0
	move.l	d0,resload_len	; total relocated (not including slave)

	
	tst.l	timeout_in_seconds
	beq.b	.xx
	; timeout overrides buttonwait
	CLRVAR_L	buttonwait_flag
	
	TSTVAR_L	novbrmove_flag
	beq.b	.xx
	PRINT_MSG	error_prefix
	PRINT		"TIMEOUT and NOVBRMOVE cannot be set together"
	PRINTLN
	bra	CloseAll
.xx
	
	tst.l	pretend_flag
	beq		.nodisplayparams

	; display parameters
	PRINT	"Slave file: "
	PRINT_MSG	slave_name
	PRINT " "
	move.l	whd_slave_size,D0
	PRINTH	D0
	PRINT " bytes"
	PRINTLN
	tst.b	cd_slave_name
	beq.b	.nocdslave1
	PRINT	"CD Slave file: "
	PRINT_MSG	cd_slave_name
	PRINT " "
	move.l	cd_slave_size,D0
	PRINTH	D0
	PRINT " bytes"
	PRINTLN
.nocdslave1
	PRINT	"Data root dir (hacked for raw drive name): "
	LEAVAR	data_directory,A1
	bsr	Display
	PRINTLN
	PRINT	"Data root dir: "
	lea	unhacked_data_directory(pc),A1
	bsr	Display
	
	moveq.l	#0,d0
	PRINTLN
	PRINT	"JOY1BLUE: "
	GETVAR_B	joy1_blue_keycode,D0
	PRINTH	D0
	PRINTLN
	PRINT	"JOY1YELLOW: "
	GETVAR_B	joy1_yellow_keycode,D0
	PRINTH	D0
	PRINTLN
	PRINT	"JOY1GREEN: "
	GETVAR_B	joy1_green_keycode,D0
	PRINTH	D0
	PRINTLN
	PRINT	"JOY1RED: "
	GETVAR_B	joy1_red_keycode,D0
	PRINTH	D0
	PRINTLN
	PRINT	"JOY1PLAY: "
	GETVAR_B	joy1_play_keycode,D0
	PRINTH	D0
	PRINTLN
	PRINT	"VIRTUAL MOUSE: "
	GETVAR_L	vm_delay,D0
	PRINTH	D0
	PRINTLN
	PRINT	"RESLOAD_TOP: "
	GETVAR_L	resload_top,D0
	PRINTH	D0
	PRINTLN
	PRINT	"RETRYDELAY: "
	GETVAR_L	retrydelay_value,D0
	PRINTH	D0
	PRINTLN
	PRINT	"READDELAY: "
	GETVAR_L	readdelay_value,D0
	PRINTH	D0
	PRINTLN
	PRINT	"resload+slave(s) len: "
	move.l	resload_len,D0
	ADDVAR_L	slaves_size,d0
	PRINTH	D0
	PRINTLN
	
	tst.l	swapjoy
	
	beq.b	.noswap
	PRINTLN	"*** Joystick <-> Joypad mapping swap ***"
.noswap
	move.l	debugger_nmi,d0
	beq.b	.nodebugger
	PRINT	"HRTMon detected at "
	PRINTH	D0
	PRINTLN
.nodebugger
	moveq.l	#0,d0
	GETVAR_B	freeze_key,d0
	beq.b	.nodkset
	PRINT	"FREEZEKEY: "
	PRINTH	D0
	PRINTLN
.nodkset
	GETVAR_L	nb_retries,d0
	PRINT	"NB_READ_RETRIES: "
	PRINTH	D0
	PRINTLN

	TSTVAR_L	filecache_flag
	beq.b	.nofilecache
	PRINTLN	"File cache/preloading activated"
	tst.l	allocated_filecache
	beq.b	.nofilecache
	PRINT	"File '"
	lea	preload_file(pc),a1
	bsr	Display
	PRINT	"' preloaded at "
	move.l	allocated_filecache(pc),d0
	PRINTH	D0
	PRINTLN
	
.nofilecache
	TSTVAR_L	cdfreeze_flag
	beq.b	.nocdfreeze
	PRINTLN	"Interrupts disabled when loading from CD (CDFREEZE)"
.nocdfreeze

	tst.l	idehd_flag
	beq.b	.noide
	PRINTLN	"IDE RN HD loader activated"	
.noide
	PRINTLN
	PRINT	"Custom arg: "
	LEAVAR	custom_str,A1
	bsr	Display
	PRINTLN
	PRINT	"Custom1: "
	GETVAR_L	custom1_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Custom2: "
	GETVAR_L	custom2_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Custom3: "
	GETVAR_L	custom3_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Custom4: "
	GETVAR_L	custom4_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Custom5: "
	GETVAR_L	custom5_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Joypad: "
	GETVAR_L	joypad_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Forced display mode: "
	TSTVAR_L	pal_flag

	beq.b	.skp
	PRINT	"PAL"
	bra	.noforce
.skp
	TSTVAR_L	ntsc_flag
	beq	.sknf
	PRINT	"NTSC"
	bra	.noforce
.sknf
	PRINT	"none"
.noforce
	PRINTLN
	PRINT	"Novbrmove: "
	GETVAR_L	novbrmove_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"68000/NOVBRMOVE VBLank redirect: "
	moveq	#0,D0
	GETVAR_B	vbl_redirect,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Buttonwait: "
	GETVAR_L	buttonwait_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Debug start: "
	GETVAR_L	d_flag,D0
	PRINTH	D0
	PRINTLN
	PRINT	"CD buffer address: "
	GETVAR_L	cdio_buffer_1,D0
	PRINTH	D0
	PRINTLN
	GETVAR_L	cdio_buffer_2,D0
	beq.b	.skipcd2
	PRINT	"Second CD buffer address: "
	PRINTH	D0
	PRINTLN
	PRINT	"Free buffer address: "
	GETVAR_L	free_buffer,D0
	PRINTH	D0
	PRINTLN
.skipcd2
	PRINT	"Top game chipmem: "
	GETVAR_L	maxchip,D0
	PRINTH	D0
	PRINTLN
	PRINT	"Top game mem: "
	GETVAR_L	top_game_mem,D0
	PRINTH	D0
	PRINTLN


	IFEQ	1
	cmp.l	#AKIKO_ID,AKIKO_BASE
	bne.b	.skipakdump

	; leave time to pause / CD state to stabilize (???)
	PRINTLN	"Akiko registers: "
	move.l	_DosBase(pc),A6
	move.l	#200,D1
	JSRLIB	Delay
	lea	AKIKO_BASE,A0
	moveq	#15,D2
.akikoloop
	PRINTH	A0
	PRINT	" = "
	move.l	(A0)+,d0
	PRINTH	d0
	PRINTLN
	dbf		d2,.akikoloop
.skipakdump
	ENDC
	
	bra	CloseAll
.nodisplayparams	

	; most games only use one buffer: set default
	GETVAR_L	cdio_buffer_1,D0
	SETVAR_L	D0,cdio_buffer

	TSTVAR_L	use_fastmem
	beq.b	.nofastavail
	
	; try to alloc reloc memory in fastmem (SX32/winuae debug config or terrible fire CD32 board)
	GETVAR_L	slaves_size,d0
	add.l	resload_len,D0
	move.l	d0,D2
	move.l	#MEMF_FAST|MEMF_CLEAR,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	tst.l	D0
	beq.b	.nofastavail
	add.l	D2,D0
	move.l	d0,fast_reloc_end
	
.nofastavail

	; 2.21: a block of fast RAM kept for a video player in a CD-slave ('FAST'):
	; its data ring there (an accelerator board reads the chip RAM slowly: a
	; 68030 TF330 decoded twice slower than the stock 68020 from chip)
	move.l	#MEMF_FAST|MEMF_LARGEST,D1
	move.l	_SysBase,A6
	JSRLIB	AvailMem
	cmp.l	#VIDFAST_BIG*2,D0	; 2.22: 4 MB if 8 MB are free (room
	bcs.b	.vsmall			; left to the game), else 1 MB
	SETVAR_L	#VIDFAST_BIG,vidfastsize
	bra.b	.valloc
.vsmall	cmp.l	#VIDFAST_SIZE,D0
	bcs.b	.novidfast
	SETVAR_L	#VIDFAST_SIZE,vidfastsize
.valloc	GETVAR_L	vidfastsize,D0
	move.l	#MEMF_FAST,D1
	JSRLIB	AllocMem
	SETVAR_L	D0,vidfast		; (0: none)
.novidfast

	; delay before shutting OS
	move.l	_DosBase,A6
	move.l	#50,D1
	JSRLIB	Delay

	cmp.l	#AKIKO_ID,AKIKO_BASE
	bne.b	.skipaksave
	; sets the "real CD32" flag. Older versions of Winuae only have CAFE in B80000
	; CD32 & newer WinUAE versions have C0CACAFE in $B80000
	SETVAR_B	#1,realcd32_flag
	; disable all Akiko CD interrupts
	bsr		stop_akiko_activity	
.skipaksave:
	
	; sprites to normal size (useful?)
	
	; degrade display
	lea	gfxname(pc),a1
	moveq.l	#0,d0
	move.l	_SysBase,A6
	JSRLIB	OpenLibrary
	move.l	D0,_GfxBase
	
	
	move.l	_GfxBase,A6
	; save bplcon & chiprev bits so resload_Control can recall them
	SETVAR_W	(gb_system_bplcon0,A6),system_bplcon0
	SETVAR_B	(gb_ChipRevBits0,A6),system_chiprev_bits

	;move.l	gb_ActiView(A6),my_actiview
	;move.l	gb_copinit(A6),my_copinit
	sub.l	A1,A1
	JSRLIB	LoadView
	JSRLIB	WaitTOF
	JSRLIB	WaitTOF

	; a boot picture tool still running (PicBoot...) loads its view again
	; as soon as it is removed: don't wait for no view forever (2 s max),
	; our own copperlist replaces the display anyway
	moveq	#100,D2
.wav
	tst.l	(gb_ActiView,a6)
	beq.b	.wavok
	JSRLIB	WaitTOF
	subq.w	#1,D2
	bne.b	.wav
.wavok
	JSRLIB	WaitTOF

	
	bsr	DegradeBandWidth
	; allocate memory for safe copperlist
	
	lea	$1000.W,a0
	move.l	#-2,(a0)	; end of copperlist
	
	lea	$DFF000,A5
	; copperlist is valid
	move.l	a0,(cop1lc,a5)
	move.l	a0,(cop2lc,a5)
	
	IFEQ	1
	lea	$DFF000+bplpt,A5
	; zero bitplanes: disabled, seems to crash HD mode!!!
	; plus no test AGA/ECS
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	move.l	A0,(A5)+
	ENDC

	; init custom chips with values expected in kickstart 1.3
	; some games did not take the hassle to set them


	move.w	#0,(bltamod,a5)
	move.w	#0,(bltbmod,a5)
	move.w	#0,(bltcmod,a5)
	move.w	#0,(bltdmod,a5)
	move.w	#0,(bltadat,a5)
	move.w	#0,(bltbdat,a5)
	move.w	#0,(bltcdat,a5)
	
	; Panza Kick Boxing display was too large (some pixels missing)

	move.w	#$1200,(bplcon0,A5)
	move.w	#$0,(bplcon1,A5)	; new from JST v4.7

	; the others were set since Keith told me to set them to 0
	; ex: clear bitplane modulos (gfx problem in Brat)

	move.w	#$0024,(bplcon2,A5)	; sprite priority (Battle Squadron)
	move.w	#$0C40,(bplcon3,A5)
	move.w	#$0011,(bplcon4,A5)	; sprite color table order (Jim Power)
	move.w	#$0,(bpl1mod,A5)
	move.w	#$0,(bpl2mod,A5)

	; set blitter masks to all ones (Lemmings)

	move.w	#$FFFF,(bltafwm,A5)	
	move.w	#$FFFF,(bltalwm,A5)
	
	move.w	#0,(bltamod,A5)
	move.w	#0,(bltbmod,A5)
	move.w	#0,(bltcmod,A5)
	move.w	#0,(bltdmod,A5)

	TSTVAR_L	cpucache_flag
	bne	.5		; Disable ALL caches unless "cpucache" flag is set

	moveq.l	#0,D0
	moveq.l	#-1,D1
	move.l	_SysBase,A6
	JSRLIB	CacheControl
.5
	; resload_SetCPU state: instruction cache on only with CPUCACHE
	moveq.l	#0,D0
	TSTVAR_L	cpucache_flag
	beq.b	.5nc
	move.l	#WCPUF_IC,D0
.5nc
	SETVAR_L	D0,cpu_props

	; freeze interrupts,DMA & go supervisor
	
	bsr	FreezeAll
	bsr	SupervisorMode
	move	#$2000,SR	; like WHDLoad (interrupts are still off because of INTENA)
	
	bsr	InitCIAs
	
	SET_VAR_CONTEXT


	move.l	fast_reloc_end(pc),A6
	cmp.l	#0,A6
	bne.b	.relocfast
	GETVAR_L	resload_top,A6
.relocfast
	GETVAR_L	slaves_size,D0
	sub.l	D0,A6
	SETVAR_L	A6,whd_slave_reloc_start			; relocated slave start
	tst.l	cd_slave_size
	beq.b	.skipcd
	move.l	A6,-(a7)
	add.l	cd_slave_offset,a6
	SETVAR_L	A6,cd_slave_reloc_start			; relocated slave start
	move.l	(a7)+,A6
.skipcd
	; copy slave(s) in memory
	move.l	A6,A1
	move.l	slave_start,A0
	;;move.l	slave_size,D0
	bsr	CopyMem
	; apply the hunk relocations for the final address, like LoadSeg does
	; for WHDLoad (Slaves are not required to be PC-relative)
	move.l	slave_start,A0
	move.l	whd_slave_size,D1
	lea	whd_slave_header(pc),A2
	move.l	A6,A1
	bsr	RelocSlaveHunk
	move.l	cd_slave_size(pc),D1
	beq.b	.nocdreloc
	move.l	slave_start,A0
	add.l	cd_slave_offset(pc),A0
	lea	cd_slave_header(pc),A2
	move.l	A6,A1
	add.l	cd_slave_offset(pc),A1
	bsr	RelocSlaveHunk
.nocdreloc
	move.l	dircache_offset(pc),D0
	beq.b	.nodircache
	add.l	A6,D0			; copied with the Slave(s)
	SETVAR_L	D0,dircache_start
.nodircache
	; copy CD/HD loader in memory
	sub.l	loader_len,A6

	move.l	loader_start,A0
	move.l	A6,A1
	move.l	loader_len,D0
	bsr	CopyMem
	
	; store relocated version in variables
	SETVAR_L	A6,loader
	
	; now copy reloc part in memory
	sub.l	reloc_len,A6

	; 2026-09-16: the whole RelVar block used to be memcpy'd from this
	; engine's copy into the PRELOADALL engine's own private copy right
	; here, because each engine carried its own duplicate set of every
	; variable. With a single engine there is one block, written directly
	; by the bootstrap above and read by that same engine afterwards -
	; nothing to clone, nothing that can fall out of sync.

	move.l	active_reloc_start(pc),A0
	move.l	A6,A1
	move.l	reloc_len,D0
	bsr	CopyMem


	move.l	A6,A0
	move.l	active_whd_bootstrap(pc),D0
	sub.l	active_reloc_start(pc),D0
	add.l	D0,A0	; bootstrap relocated entry
	jmp	(A0)
.wbunsup
	rts
	
.fastfail
	PRINT_MSG	error_prefix
	PRINT		"Cannot use USEFASTMEM option, no/not enough fast memory"
	PRINTLN
	bra	CloseAll

.noslave
	PRINT_MSG	error_prefix
	PRINT		"Cannot lock "
	PRINT_MSG	slave_name
	PRINTLN
	bra	CloseAll
	
.buferror
	PRINT_MSG	error_prefix
	PRINT	"CD buffer must be within range $10000-"
	GETVAR_L	top_system_chipmem,D0
	sub.l	#$12000,d0
	PRINTH	D0
	PRINTLN
	bra	CloseAll
.resload_error
	PRINT_MSG	error_prefix
	PRINTLN	"resload_top must be within range $10000-"
	GETVAR_L	top_system_chipmem,D0
	PRINTH	D0
	PRINTLN
	bra	CloseAll

ComputeCdBuffer:
	SET_VAR_CONTEXT
		
	TSTVAR_L	cdio_buffer_1
	bne.b	.cdset			; already configured: skip

	move.l	fast_reloc_end(pc),A6
	cmp.l	#0,A6
	beq.b	.resloadchip
	; slave/reloc is in fastmem: put buffer as high as possible
	GETVAR_L	resload_top,A6
	bra.b	.store
.resloadchip
	; below: Slave(s), then loader, then engine (same order as the final
	; copy). resload_len is not computed yet at this point, so the sizes
	; are taken from the link symbols directly.
	GETVAR_L	resload_top,A6
	GETVAR_L	slaves_size,D0
	sub.l	d0,A6
	move.l	#pgloader_end,D0
	sub.l	#pgloader,D0
	sub.l	D0,A6
	move.l	#reloc_end,D0
	sub.l	#reloc_start,D0
	sub.l	D0,A6
.store
	sub.l	#CD_BUFFER_SIZE,A6
	move.l	A6,D0
	clr.w	D0		; align on 64k
	SETVAR_L	D0,cdio_buffer_1			; aligned on 64k
	TSTVAR_L	nobuffercheck_flag
	bne.b	.sc
	move.l	slave_start,A1
	move.l	ws_BaseMemSize(A1),D0
	CMPVAR_L	cdio_buffer_1,D0
	beq.b	.ok
	bcc.b	.basemem_err
.ok
	GETVAR_L	top_game_mem,D0
	CMPVAR_L	cdio_buffer_1,D0
	beq.b	.sc
	bcc.b	.expmem_err
.sc
	; if CDBUFFER is set by the user, then don't check the buffer, trust the user
.cdset
	rts
.basemem_err:
	PRINT_MSG	error_prefix
	PRINT	"Basemem ("
	GETVAR_L	maxchip,D0
	PRINTH	D0
	PRINT	") > cdbuffer ("
	GETVAR_L	cdio_buffer_1,D0
	PRINTH	D0
	PRINT	")"
	PRINTLN
	bra	CloseAll
.expmem_err:
	PRINT_MSG	error_prefix
	PRINT	"Base+exp mem ("
	GETVAR_L	top_game_mem,D0
	PRINTH	D0
	PRINT	") > cdbuffer ("
	GETVAR_L	cdio_buffer_1,D0
	PRINTH	D0
	PRINT	")"
	PRINTLN
	bra	CloseAll

SupervisorMode:
	STORE_REGS	D0/D1/A0/A1/A4/A6
	move.l	_SysBase,A6
	JSRLIB	SuperState
	;SETVAR_L	D0,system_superstack
	RESTORE_REGS	D0/D1/A0/A1/A4/A6
	; now we're in supervisor mode
	rts

InitCIAs:
	; since forced CIA init to do exactly like whdload,
	; the $7F in debugkey triggered debug!!!
	; now $00 in debugkey is safe
	lea	$BFE001,A0
	move.b	#%11,(ciaddra,a0)
	move.b	#$21,(ciatahi,a0)
	move.b	#$21,(ciatbhi,a0)
	move.b	#0,(ciaddrb,a0)
	bsr	.init_a_cia
	lea	$BFD000,A0
	move.b	#%11000000,(ciaddra,a0)
	move.b	#$ff,(ciatahi,a0)
	move.b	#0,(ciaddrb,a0)
	move.b	#$ff,(ciatbhi,a0)
	bsr	.init_a_cia
	rts
	
.init_a_cia:
	move.b	#0,(ciapra,a0)
	move.b	#0,(ciaprb,a0)
	move.b	#$FF,(ciatalo,a0)
	move.b	#$FF,(ciatblo,a0)
	move.b	#$0,(ciasdr,a0)
	move.b	#$0,(ciaicr,a0)
	move.b	#$0,(ciacra,a0)
	move.b	#$0,(ciacrb,a0)
	rts

		
DegradeBandWidth:
	STORE_REGS
	SET_VAR_CONTEXT
	move.l	(_GfxBase),a6
	cmp.l	#39,(LIB_VERSION,a6)
	blo	.noaga
	btst	#GFXB_AA_ALICE,(gb_ChipRevBits0,a6)
	beq	.noaga
	GETVAR_W	whdflags,D0
	btst	#WHDLB_ReqAGA,D0
	beq.b	.noaga		; no need to degrade when AGA is required
	;move.b	(gb_MemType,a6),oldbandwidth
	move.b	#BANDWIDTH_1X,(gb_MemType,a6)	;auf ECS Wert setzen
	move.l	#SETCHIPREV_A,D0
	JSRLIB	SetChipRev
	;move.l	D0,oldchiprev

.noaga
	move.w	#50,d0		; todo: compute native screen freq
	
	lea	$DFF000,A5
	TSTVAR_L	pal_flag

	beq.b	.skp
	move.w	#$0020,beamcon0(A5)	; go PAL
	move.w	#50,d0
	SETVAR_L	#709379,eclock_freq	; PAL forced

	bra	.sknf
.skp
	TSTVAR_L	ntsc_flag
	beq	.sknf
	move.w	#$0000,beamcon0(A5)	; go NTSC
	move.w	#60,d0
	SETVAR_L	#715909,eclock_freq	; NTSC forced
.sknf
	MOVE.W	#$0,fmode(A5)		; disable AGA-fetch rate
	move.l	timeout_in_seconds,D1
	mulu	D0,D1
	SETVAR_L	D1,timeout_value
	
	RESTORE_REGS
	rts
	
; in: D0: filename
; out: D0: 0 if OK, -1 if error
ObjectExists:
	STORE_REGS	D2/A6
	moveq.l	#-1,D2

	move.l	D0,D1
	move.l	#ACCESS_READ,D2
	move.l	_DosBase,A6
	JSRLIB	Lock
	move.l	D0,D1		; D5=File Lock
	beq.b	.end

	JSRLIB	UnLock		; unlock subdirectory
	moveq.l	#0,d2
.end
	move.l	D2,D0
	RESTORE_REGS	D2/A6
	rts

; *** VBR operation
; < D0: optional param
; > D0: optional out
; < A0: routine to be called in supervisor mode

get_system_vbr:
	STORE_REGS	D1-D7/A0-A6
	lea	.get_vbr_sup(pc),A5			; supervisor function
	move.l	$4.W,A6
	move.b	AttnFlags+1(A6),D1
	btst	#AFB_68010,D1		; At least 68010
	beq	.error

	JSRLIB	Supervisor
.exit
	RESTORE_REGS	D1-D7/A0-A6
	rts
.error
	moveq.l	#0,D0
	bra	.exit
.get_vbr_sup:
	MC68010
	movec	VBR,D0
	MC68000
	RTE
	
; *** Gets the length (bytes) of a file on the hard drive
; in: D0: filename
; out: D0: length in bytes (-1 if not found!)

GetFileLength
	STORE_REGS	D1-A6
	moveq.l	#-1,D6

	move.l	D0,D1
	move.l	#ACCESS_READ,D2
	move.l	_DosBase,A6
	JSRLIB	Lock
	move.l	D0,D5		; D5=File Lock
	beq.b	.end

	
	bsr	AllocInfoBlock
	move.l	D0,D7

	move.l	D5,D1
	move.l	D7,D2	; infoblock
	bsr	examine

	move.l	D7,A0
	move.l	fib_Size(A0),D6	; file size

	move.l	D5,D1
	move.l	_DosBase,A6
	JSRLIB	UnLock		; unlock subdirectory
	move.l	D7,D0
	bsr	FreeInfoBlock
.end
	move.l	D6,D0
	RESTORE_REGS	D1-A6
	rts

; Loads all regular files below DATA= into fast memory.
LoadPreloadAllFiles:
	STORE_REGS
	SET_VAR_CONTEXT
	clr.l	preloadall_loaded_flag
	tst.l	preloadall_flag
	beq	.exit
	CLRVAR_L	preload_all_entries
	CLRVAR_L	preload_all_entries_end
	CLRVAR_L	preload_all_count
	CLRVAR_L	preload_all_data_start
	CLRVAR_L	preload_all_data_end
	LEAVAR	preload_current_dir,A0
	clr.b	(A0)
	tst.b	preload_file
	bne	.exit

	bsr	AllocPreloadAllQueue
	tst.l	D0
	beq	.exit

	moveq	#0,D6
	moveq	#0,D7
	bsr	ScanPreloadAllCount
	tst.l	D0
	bne	.exit
	tst.l	D6
	beq	.exit
	move.l	D6,preload_all_file_count
	move.l	D7,allocated_preload_all_data_size

	clr.l	preload_all_chip_top
	move.l	#PRELOAD_ALL_ENTRY_SIZE,D0
	mulu	D6,D0
	move.l	D0,allocated_preload_all_entries_size
	bsr	PreloadAllAlloc
	move.l	D0,allocated_preload_all_entries
	beq	.alloc_error

	move.l	allocated_preload_all_data_size(pc),D0
	bsr	PreloadAllAlloc
	move.l	D0,allocated_preload_all_data
	beq	.alloc_error

	bsr	ScanPreloadAllLoad
	move.l	preload_all_loaded_count(pc),D0
	beq.b	.no_loaded
	move.l	allocated_preload_all_entries(pc),D1
	SETVAR_L	D1,preload_all_entries
	move.l	allocated_preload_all_entries_size(pc),D2
	add.l	D2,D1
	SETVAR_L	D1,preload_all_entries_end
	move.l	allocated_preload_all_data(pc),D1
	SETVAR_L	D1,preload_all_data_start
	move.l	allocated_preload_all_data_size(pc),D2
	add.l	D2,D1
	SETVAR_L	D1,preload_all_data_end
	SETVAR_L	D0,preload_all_count
	move.l	#1,preloadall_loaded_flag
	bra.b	.exit
.no_loaded
	bsr	FreePreloadAllFiles
	bra.b	.exit
.alloc_error
	bsr	FreePreloadAllFiles
.exit
	bsr	FreePreloadAllQueue
	RESTORE_REGS
	rts

; 2.24: PRELOADALL on a stock CD32 (no fast memory). Fast memory first;
; else high chip memory, between the end of the game memory
; (read_buffer_address) and the CD buffer, as PRELOAD1-7 (the whole game in
; memory: no data read while playing, the CD audio is never cut)
; < D0: size (A4: variables) > D0: cleared memory, 0 if none
PreloadAllAlloc:
	STORE_REGS	D1-D2/A0-A1/A6
	move.l	D0,D2
	move.l	#MEMF_FAST|MEMF_CLEAR,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	tst.l	D0
	bne.b	.exit
	move.l	preload_all_chip_top(pc),D0
	bne.b	.top
	GETVAR_L	cdio_buffer_1,D0
.top
	sub.l	D2,D0
	and.l	#$FFFFFFF0,D0
	GETVAR_L	read_buffer_address,D1
	cmp.l	D1,D0
	bcs.b	.none
	move.l	D0,A1
	move.l	D2,D0
	move.l	_SysBase,A6
	JSRLIB	AllocAbs
	tst.l	D0
	beq.b	.exit
	lea	preload_all_chip_top(pc),A0
	move.l	D0,(A0)
	move.l	D0,A0			; clear it (as MEMF_CLEAR)
	move.l	D2,D1
	addq.l	#3,D1
	lsr.l	#2,D1
	bra.b	.clr_next
.clr
	clr.l	(A0)+
.clr_next
	subq.l	#1,D1
	bcc.b	.clr
	bra.b	.exit
.none
	moveq	#0,D0
.exit
	RESTORE_REGS	D1-D2/A0-A1/A6
	rts

AllocPreloadAllQueue:
	STORE_REGS	D1/A6
	move.l	#PRELOAD_ALL_MAX_DIRS*PRELOAD_NAME_SIZE,D0
	move.l	D0,preload_all_dir_queue_size
	move.l	#MEMF_PUBLIC|MEMF_CLEAR,D1	; boot-time scan only: a stock CD32 has no fast memory
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	move.l	D0,preload_all_dir_queue_ptr
	RESTORE_REGS	D1/A6
	rts

FreePreloadAllQueue:
	STORE_REGS	D0-D1/A1/A6
	move.l	preload_all_dir_queue_ptr(pc),D0
	beq.b	.exit
	move.l	D0,A1
	move.l	preload_all_dir_queue_size(pc),D0
	move.l	_SysBase,A6
	JSRLIB	FreeMem
	clr.l	preload_all_dir_queue_ptr
	clr.l	preload_all_dir_queue_size
.exit
	RESTORE_REGS	D0-D1/A1/A6
	rts

ScanPreloadAllCount:
	STORE_REGS	D1-D5/A1/A6
	bsr	InitPreloadAllQueue
.dir_loop
	move.l	preload_all_queue_read(pc),D0
	cmp.l	preload_all_queue_write(pc),D0
	bcc.b	.done
	bsr	CopyPreloadAllQueueEntryToScan
	addq.l	#1,preload_all_queue_read
	bsr	ScanPreloadAllCountDir
	tst.l	D0
	bne.b	.error
	bra.b	.dir_loop
.done
	moveq	#0,D0
	bra.b	.exit
.error
	moveq	#-1,D0
.exit
	RESTORE_REGS	D1-D5/A1/A6
	rts

ScanPreloadAllCountDir:
	STORE_REGS	D1-D5/A0-A6
	bsr	OpenPreloadAllDir
	tst.l	D0
	beq	.error
	move.l	D0,preload_all_dirlock
	bsr	AllocInfoBlock
	move.l	D0,preload_all_infoblock
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	Examine
	tst.l	D0
	beq.b	.error
.loop
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	ExNext
	tst.l	D0
	beq.b	.done
	move.l	preload_all_infoblock(pc),A1
	move.l	fib_DirEntryType(A1),D0
	bmi.b	.file
	beq.b	.loop
	bsr	QueuePreloadAllChildDir
	bra.b	.loop
.file
	lea	preload_all_entry_path(pc),A0
	bsr	BuildPreloadAllChildPath
	tst.l	D0
	bne.b	.loop
	addq.l	#1,D6
	move.l	fib_Size(A1),D0
	add.l	#$F,D0
	and.l	#$FFFFFFF0,D0
	add.l	D0,D7
	bra.b	.loop
.done
	moveq	#0,D0
	bsr	ClosePreloadAllScan
	bra.b	.exit
.error
	moveq	#-1,D0
	bsr	ClosePreloadAllScan
.exit
	RESTORE_REGS	D1-D5/A0-A6
	rts

ScanPreloadAllLoad:
	STORE_REGS	D1-D7/A0-A6
	clr.l	preload_all_loaded_count
	move.l	allocated_preload_all_entries(pc),preload_all_entry_cursor
	move.l	allocated_preload_all_data(pc),preload_all_data_cursor
	bsr	InitPreloadAllQueue
.dir_loop
	move.l	preload_all_queue_read(pc),D0
	cmp.l	preload_all_queue_write(pc),D0
	bcc.b	.done
	bsr	CopyPreloadAllQueueEntryToScan
	addq.l	#1,preload_all_queue_read
	bsr	ScanPreloadAllLoadDir
	tst.l	D0
	bne.b	.error
	bra.b	.dir_loop
.done
	moveq	#0,D0
	bra.b	.exit
.error
	moveq	#-1,D0
.exit
	RESTORE_REGS	D1-D7/A0-A6
	rts

ScanPreloadAllLoadDir:
	STORE_REGS	D1-D7/A0-A6
	bsr	OpenPreloadAllDir
	tst.l	D0
	beq	.error
	move.l	D0,preload_all_dirlock
	bsr	AllocInfoBlock
	move.l	D0,preload_all_infoblock
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	Examine
	tst.l	D0
	beq.b	.error
.loop
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	ExNext
	tst.l	D0
	beq	.done
	move.l	preload_all_infoblock(pc),A1
	move.l	fib_DirEntryType(A1),D0
	bmi.b	.file
	beq.b	.loop
	bsr	QueuePreloadAllChildDir
	bra.b	.loop
.file
	lea	preload_all_entry_path(pc),A0
	bsr	BuildPreloadAllChildPath
	tst.l	D0
	bne	.skip_file
	move.l	fib_Size(A1),D0
	move.l	D0,preload_all_current_size
	lea	preload_all_entry_path(pc),A0
	bsr	BuildPreloadAllFullPath
	tst.l	D0
	bne	.skip_file

	move.l	#tmpstring2,D1
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,preload_all_filehandle
	beq	.skip_file

	move.l	preload_all_filehandle(pc),D1
	move.l	preload_all_data_cursor(pc),D2
	move.l	preload_all_current_size(pc),D3
	move.l	_DosBase,A6
	JSRLIB	Read
	cmp.l	preload_all_current_size(pc),D0
	bne.b	.read_error

	move.l	preload_all_filehandle(pc),D1
	move.l	_DosBase,A6
	JSRLIB	Close
	clr.l	preload_all_filehandle

	move.l	preload_all_entry_cursor(pc),A0
	move.l	preload_all_data_cursor(pc),PRELOAD_ALL_ENTRY_ADDRESS(A0)
	move.l	preload_all_current_size(pc),PRELOAD_ALL_ENTRY_SIZEOF(A0)
	move.l	#preload_all_entry_path,D0
	lea	PRELOAD_ALL_ENTRY_NAME(A0),A1
	move.l	A1,D1
	bsr	StrcpyAsm

	move.l	preload_all_current_size(pc),D0
	add.l	#$F,D0
	and.l	#$FFFFFFF0,D0
	add.l	D0,preload_all_data_cursor
	move.l	preload_all_entry_cursor(pc),A0
	lea	PRELOAD_ALL_ENTRY_SIZE(A0),A0
	move.l	A0,preload_all_entry_cursor
	addq.l	#1,preload_all_loaded_count
	bra	.loop

.read_error
	move.l	preload_all_filehandle(pc),D1
	beq.b	.skip_file
	move.l	_DosBase,A6
	JSRLIB	Close
	clr.l	preload_all_filehandle
.skip_file
	bra	.loop
.done
	moveq	#0,D0
	bsr	ClosePreloadAllScan
	bra.b	.exit
.error
	moveq	#-1,D0
	bsr	ClosePreloadAllScan
.exit
	RESTORE_REGS	D1-D7/A0-A6
	rts

InitPreloadAllQueue:
	STORE_REGS	D0/A0
	clr.l	preload_all_queue_read
	move.l	#1,preload_all_queue_write
	clr.l	preload_all_queue_full_flag
	clr.l	preload_all_path_too_long_flag
	move.l	preload_all_dir_queue_ptr(pc),A0
	cmp.l	#0,A0		; (MOVEA does not set the flags)
	beq.b	.exit
	clr.b	(A0)
.exit
	RESTORE_REGS	D0/A0
	rts

CopyPreloadAllQueueEntryToScan:
	STORE_REGS	D0-D1/A0-A1
	lsl.l	#8,D0
	move.l	preload_all_dir_queue_ptr(pc),A0
	cmp.l	#0,A0		; (MOVEA does not set the flags)
	beq.b	.exit
	add.l	D0,A0
	move.l	A0,D0
	lea	preload_all_scan_path(pc),A1
	move.l	A1,D1
	bsr	StrcpyAsm
.exit
	RESTORE_REGS	D0-D1/A0-A1
	rts

QueuePreloadAllChildDir:
	STORE_REGS	D0-D1/A0-A1
	move.l	preload_all_queue_write(pc),D0
	cmp.l	#PRELOAD_ALL_MAX_DIRS,D0
	bcs.b	.has_room
	move.l	#1,preload_all_queue_full_flag
	bra.b	.exit
.has_room
	lsl.l	#8,D0
	move.l	preload_all_dir_queue_ptr(pc),A0
	cmp.l	#0,A0		; (MOVEA does not set the flags)
	beq.b	.exit
	add.l	D0,A0
	bsr	BuildPreloadAllChildPath
	tst.l	D0
	bne.b	.exit
	addq.l	#1,preload_all_queue_write
.exit
	RESTORE_REGS	D0-D1/A0-A1
	rts

BuildPreloadAllChildPath:
	STORE_REGS	D1-D4/A1-A2
	move.l	A0,A2
	lea	preload_all_scan_path(pc),A1
	move.l	A1,D0
	bsr	StrlenAsm
	move.l	D0,D2
	move.l	preload_all_infoblock(pc),A1
	lea	fib_FileName(A1),A1
	move.l	A1,D0
	bsr	StrlenAsm
	move.l	D0,D3
	beq.b	.too_long
	move.l	D2,D4
	add.l	D3,D4
	tst.l	D2
	beq.b	.no_slash
	addq.l	#1,D4
.no_slash
	cmp.l	#PRELOAD_NAME_SIZE,D4
	bcc.b	.too_long
	tst.l	D2
	bne.b	.with_parent
	move.l	preload_all_infoblock(pc),A1
	lea	fib_FileName(A1),A1
	move.l	A1,D0
	move.l	A2,D1
	bsr	StrcpyAsm
	moveq	#0,D0
	bra.b	.exit
.with_parent
	lea	preload_all_scan_path(pc),A1
	move.l	A1,D0
	move.l	A2,D1
	bsr	StrcpyAsm
	move.l	preload_all_infoblock(pc),A1
	lea	fib_FileName(A1),A1
	move.l	A1,D2
	move.l	A2,D1
	move.l	#PRELOAD_NAME_SIZE,D3
	bsr	AddPart
	moveq	#0,D0
	bra.b	.exit
.too_long
	move.l	#1,preload_all_path_too_long_flag
	moveq	#-1,D0
.exit
	RESTORE_REGS	D1-D4/A1-A2
	rts

BuildPreloadAllFullPath:
	STORE_REGS	D1-D3/A0-A1
	move.l	A0,D2
	LEAVAR	data_directory,A1
	move.l	A1,D0
	move.l	#tmpstring2,D1
	bsr	StrcpyAsm
	move.l	D2,D0
	bsr	StrlenAsm
	tst.l	D0
	beq.b	.done
	move.l	#PRELOAD_FULL_PATH_SIZE,D3
	bsr	AddPart
.done
	moveq	#0,D0
	RESTORE_REGS	D1-D3/A0-A1
	rts

OpenPreloadAllDir:
	STORE_REGS	D1/D2/A1/A6
	lea	preload_all_scan_path(pc),A0
	bsr	BuildPreloadAllFullPath
	move.l	#tmpstring2,D1
	move.l	#ACCESS_READ,D2
	move.l	_DosBase,A6
	JSRLIB	Lock
	RESTORE_REGS	D1/D2/A1/A6
	rts

ClosePreloadAllScan:
	STORE_REGS	D0-D2/A6
	move.l	preload_all_filehandle(pc),D1
	beq.b	.nofile
	move.l	_DosBase,A6
	JSRLIB	Close
	clr.l	preload_all_filehandle
.nofile
	move.l	preload_all_dirlock(pc),D1
	beq.b	.nolock
	move.l	_DosBase,A6
	JSRLIB	UnLock
	clr.l	preload_all_dirlock
.nolock
	move.l	preload_all_infoblock(pc),D0
	beq.b	.noinfo
	bsr	FreeInfoBlock
	clr.l	preload_all_infoblock
.noinfo
	RESTORE_REGS	D0-D2/A6
	rts

FreePreloadAllFiles:
	STORE_REGS
	SET_VAR_CONTEXT
	move.l	allocated_preload_all_data(pc),D0
	beq.b	.nodata
	move.l	D0,A1
	move.l	allocated_preload_all_data_size(pc),D0
	move.l	_SysBase,A6
	JSRLIB	FreeMem
.nodata
	move.l	allocated_preload_all_entries(pc),D0
	beq.b	.noentries
	move.l	D0,A1
	move.l	allocated_preload_all_entries_size(pc),D0
	move.l	_SysBase,A6
	JSRLIB	FreeMem
.noentries
	clr.l	allocated_preload_all_data
	clr.l	allocated_preload_all_data_size
	clr.l	allocated_preload_all_entries
	clr.l	allocated_preload_all_entries_size
	clr.l	preload_all_loaded_count
	CLRVAR_L	preload_all_entries
	CLRVAR_L	preload_all_entries_end
	CLRVAR_L	preload_all_count
	CLRVAR_L	preload_all_data_start
	CLRVAR_L	preload_all_data_end
	RESTORE_REGS
	rts

LoadLbaCacheAllFiles:
	STORE_REGS
	SET_VAR_CONTEXT
	tst.l	cachelbaall_flag
	beq	.exit
	tst.l	preloadall_flag
	bne	.exit
	tst.l	idehd_flag
	bne	.exit
	CLRVAR_L	lba_cache_entries
	CLRVAR_L	lba_cache_entries_end
	CLRVAR_L	lba_cache_count

	bsr	AllocPreloadAllQueue
	tst.l	D0
	beq	.notbuilt

	moveq	#0,D6
	moveq	#0,D7
	bsr	ScanPreloadAllCount
	tst.l	D0
	bne	.notbuilt
	tst.l	D6
	beq	.notbuilt
	move.l	D6,preload_all_file_count

	move.l	#LBA_CACHE_ENTRY_SIZE,D0
	mulu	D6,D0
	add.l	#$F,D0
	and.l	#$FFFFFFF0,D0
	move.l	D0,allocated_lba_cache_entries_size

	GETVAR_L	preload_cache_start,D1
	move.l	D1,allocated_lba_cache_previous_start
	GETVAR_L	preload_cache_end,D1
	move.l	D1,allocated_lba_cache_previous_end

	GETVAR_L	preload_cache_start,D1
	bne.b	.have_chip_top
	GETVAR_L	cdio_buffer_1,D1
.have_chip_top
	sub.l	D0,D1
	and.l	#$FFFFFFF0,D1
	GETVAR_L	read_buffer_address,D2
	cmp.l	D2,D1
	bcs	.alloc_error
	move.l	D1,A1
	move.l	allocated_lba_cache_entries_size(pc),D0
	move.l	_SysBase,A6
	JSRLIB	AllocAbs
	move.l	D0,allocated_lba_cache_entries
	beq	.alloc_error

	move.l	D0,D1
	SETVAR_L	D1,preload_cache_start
	GETVAR_L	preload_cache_end,D2
	bne.b	.protected_range_ok
	move.l	allocated_lba_cache_entries_size(pc),D2
	add.l	D1,D2
	SETVAR_L	D2,preload_cache_end
.protected_range_ok

	bsr	ScanLbaCacheAllLoad
	move.l	preload_all_loaded_count(pc),D0
	beq.b	.no_loaded
	move.l	allocated_lba_cache_entries(pc),D1
	SETVAR_L	D1,lba_cache_entries
	move.l	allocated_lba_cache_entries_size(pc),D2
	add.l	D2,D1
	SETVAR_L	D1,lba_cache_entries_end
	SETVAR_L	D0,lba_cache_count
	PRINT	"LBA cache: "
	PRINTH	D0
	PRINTLN	" files"
	bra.b	.exit
.no_loaded
	bsr	FreeLbaCacheAllFiles
	bra.b	.notbuilt
.alloc_error
	bsr	FreeLbaCacheAllFiles
	PRINTLN	"Warning: LBA cache not built (no memory)"
	bra.b	.exit
.notbuilt
	PRINTLN	"Warning: LBA cache not built"
.exit
	bsr	FreePreloadAllQueue
	RESTORE_REGS
	rts

ScanLbaCacheAllLoad:
	STORE_REGS	D1-D7/A0-A6
	clr.l	preload_all_loaded_count
	move.l	allocated_lba_cache_entries(pc),preload_all_entry_cursor
	bsr	InitPreloadAllQueue
.dir_loop
	move.l	preload_all_queue_read(pc),D0
	cmp.l	preload_all_queue_write(pc),D0
	bcc.b	.done
	bsr	CopyPreloadAllQueueEntryToScan
	addq.l	#1,preload_all_queue_read
	bsr	ScanLbaCacheAllLoadDir
	tst.l	D0
	bne.b	.error
	bra.b	.dir_loop
.done
	moveq	#0,D0
	bra.b	.exit
.error
	moveq	#-1,D0
.exit
	RESTORE_REGS	D1-D7/A0-A6
	rts

ScanLbaCacheAllLoadDir:
	STORE_REGS	D1-D7/A0-A6
	bsr	OpenPreloadAllDir
	tst.l	D0
	beq	.error
	move.l	D0,preload_all_dirlock
	bsr	AllocInfoBlock
	move.l	D0,preload_all_infoblock
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	Examine
	tst.l	D0
	beq.b	.error
.loop
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	ExNext
	tst.l	D0
	beq	.done
	move.l	preload_all_infoblock(pc),A1
	move.l	fib_DirEntryType(A1),D0
	bmi.b	.file
	beq.b	.loop
	bsr	QueuePreloadAllChildDir
	bra.b	.loop
.file
	lea	preload_all_entry_path(pc),A0
	bsr	BuildPreloadAllChildPath
	tst.l	D0
	bne	.loop
	move.l	fib_DiskKey(A1),D0
	beq	.loop
	move.l	preload_all_entry_cursor(pc),A0
	move.l	D0,LBA_CACHE_ENTRY_LBA(A0)
	move.l	fib_Size(A1),LBA_CACHE_ENTRY_SIZEOF(A0)
	move.l	#preload_all_entry_path,D0
	lea	LBA_CACHE_ENTRY_NAME(A0),A1
	move.l	A1,D1
	bsr	StrcpyAsm
	move.l	preload_all_entry_cursor(pc),A0
	lea	LBA_CACHE_ENTRY_SIZE(A0),A0
	move.l	A0,preload_all_entry_cursor
	addq.l	#1,preload_all_loaded_count
	bra	.loop
.done
	moveq	#0,D0
	bsr	ClosePreloadAllScan
	bra.b	.exit
.error
	moveq	#-1,D0
	bsr	ClosePreloadAllScan
.exit
	RESTORE_REGS	D1-D7/A0-A6
	rts

FreeLbaCacheAllFiles:
	STORE_REGS
	SET_VAR_CONTEXT
	move.l	allocated_lba_cache_entries(pc),D0
	beq.b	.noentries
	move.l	D0,A1
	move.l	allocated_lba_cache_entries_size(pc),D0
	move.l	_SysBase,A6
	JSRLIB	FreeMem
.noentries
	clr.l	allocated_lba_cache_entries
	clr.l	allocated_lba_cache_entries_size
	tst.l	allocated_multi_filecache
	beq.b	.clear_protected_range
	move.l	allocated_lba_cache_previous_start(pc),D0
	SETVAR_L	D0,preload_cache_start
	move.l	allocated_lba_cache_previous_end(pc),D0
	SETVAR_L	D0,preload_cache_end
	bra.b	.clear_saved_range
.clear_protected_range
	CLRVAR_L	preload_cache_start
	CLRVAR_L	preload_cache_end
.clear_saved_range
	clr.l	allocated_lba_cache_previous_start
	clr.l	allocated_lba_cache_previous_end
	clr.l	preload_all_loaded_count
	CLRVAR_L	lba_cache_entries
	CLRVAR_L	lba_cache_entries_end
	CLRVAR_L	lba_cache_count
	RESTORE_REGS
	rts

; Directory cache for resload_Examine/ExNext/ListFiles (see struct.i).
; Like WHDLoad with WHDLF_Examine, the data directory tree is collected
; while the OS is still there. Only built if the Slave may need it:
; WHDLF_Examine set, or a jsr/jmp to resload_ListFiles/Examine/ExNext
; found in its code. Stored right below the other protected high chip caches.
LoadDirCache:
	STORE_REGS
	SET_VAR_CONTEXT
	CLRVAR_L	dircache_start
	bsr	NeedDirCache
	tst.l	D0
	beq	.exit
	; scan queue, temporary: any memory
	move.l	#PRELOAD_ALL_MAX_DIRS*PRELOAD_NAME_SIZE,D0
	move.l	D0,preload_all_dir_queue_size
	move.l	#MEMF_PUBLIC|MEMF_CLEAR,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	move.l	D0,preload_all_dir_queue_ptr
	beq	.exit

	moveq	#0,D7			; pass 1: size
	moveq	#4,D6			; end marker
	bsr	ScanDirCache
	tst.l	D0
	beq.b	.scanok
	PRINTLN	"Directory cache: scan failed"
	bra	.free
.scanok
	addq.l	#3,D6
	and.w	#$FFFC,D6
	; the cache is built right after the Slave(s) in their buffer, so it
	; is copied with them into the resident block (nothing else there is
	; safe once the OS is frozen)
	GETVAR_L	slaves_size,D4
	addq.l	#3,D4
	and.w	#$FFFC,D4		; D4 = cache offset
	move.l	D4,D5
	add.l	D6,D5			; D5 = new buffer size
	move.l	D5,D0
	move.l	#MEMF_PUBLIC,D1
	move.l	_SysBase,A6
	JSRLIB	AllocMem
	tst.l	D0
	beq.b	.nomem
	move.l	D0,A1
	move.l	slave_start,A0
	GETVAR_L	slaves_size,D0
	bsr	CopyMem
	move.l	A1,-(A7)
	move.l	slave_start,A1
	move.l	slave_alloc_size(pc),D0
	move.l	_SysBase,A6
	JSRLIB	FreeMem
	move.l	(A7)+,A1
	move.l	A1,slave_start
	move.l	D5,slave_alloc_size
	SETVAR_L	D5,slaves_size
	move.l	D4,dircache_offset
	lea	(A1,D4.L),A3
	moveq	#1,D7			; pass 2: fill
	bsr	ScanDirCache
	clr.l	(A3)			; end marker
	PRINT	"Directory cache: "
	move.l	D6,D0
	PRINTH	D0
	PRINTLN	" bytes"
	bra.b	.free
.nomem
	PRINTLN	"Warning: no memory for the directory cache (Examine/ExNext/ListFiles)"
.free
	bsr	FreePreloadAllQueue
.exit
	RESTORE_REGS
	rts

; > D0 = true if the Slave may use Examine/ExNext/ListFiles
NeedDirCache:
	STORE_REGS	D1-D2/A0-A1
	move.l	slave_start,A1
	move.w	ws_Flags(A1),D1
	btst	#WHDLB_Examine,D1
	bne.b	.yes
	move.l	whd_slave_size,D2
	lsr.l	#1,D2
	subq.l	#2,D2
	bls.b	.no
	move.l	A1,A0
.scan
	move.w	(A0)+,D1
	and.w	#$FFB8,D1		; jsr/jmp (d16,An)
	cmp.w	#$4EA8,D1
	bne.b	.next
	move.w	(A0),D1
	cmp.w	#resload_ListFiles,D1
	beq.b	.yes
	cmp.w	#resload_Examine,D1
	beq.b	.yes
	cmp.w	#resload_ExNext,D1
	beq.b	.yes
.next
	subq.l	#1,D2
	bne.b	.scan
.no
	moveq	#0,D0
	bra.b	.exit
.yes
	moveq	#-1,D0
.exit
	RESTORE_REGS	D1-D2/A0-A1
	rts

; Slaves before v16 (kick1x.s) load their Kickstart at runtime:
;	move.l	#size,d0 / move.l (size,pc),d0
;	move.w	#crc,d1
;	lea	(name,pc),a0
;	jsr	(resload_LoadKick,An)
; > D0: name (0 if not found), D1: size, D5: CRC16
ScanLoadKick:
	STORE_REGS	D2-D4/A0-A2
	moveq	#0,D3			; name
	moveq	#0,D1			; size
	moveq	#-1,D4			; crc (negative: not found)
	move.l	slave_start,A1
	move.l	whd_slave_size,D2
	lsr.l	#1,D2
	subq.l	#2,D2
	bls.b	.notfound
	move.l	A1,A0
.scan
	move.w	(A0)+,D0
	and.w	#$FFF8,D0		; jsr (d16,An)
	cmp.w	#$4EA8,D0
	bne.b	.next
	cmp.w	#resload_LoadKick,(A0)
	beq.b	.found
.next
	subq.l	#1,D2
	bne.b	.scan
	bra.b	.notfound
.found
	lea	-2(A0),A2		; jsr opcode
	moveq	#11,D2			; look back up to 24 bytes
.back
	subq.l	#2,A2
	cmp.l	A1,A2
	bcs.b	.check
	move.w	(A2),D0
	cmp.w	#$41FA,D0		; lea (d16,pc),a0
	bne.b	.nolea
	tst.l	D3
	bne.b	.bnext
	move.w	2(A2),D0
	ext.l	D0
	lea	2(A2,D0.L),A0
	move.l	A0,D3
	bra.b	.bnext
.nolea
	cmp.w	#$323C,D0		; move.w #imm,d1
	bne.b	.nocrc
	tst.l	D4
	bpl.b	.bnext
	moveq	#0,D4
	move.w	2(A2),D4
	bra.b	.bnext
.nocrc
	tst.l	D1
	bne.b	.bnext
	cmp.w	#$203C,D0		; move.l #imm,d0
	bne.b	.nosizeimm
	move.l	2(A2),D1
	bra.b	.bnext
.nosizeimm
	cmp.w	#$203A,D0		; move.l (d16,pc),d0
	bne.b	.bnext
	move.w	2(A2),D0
	ext.l	D0
	lea	2(A2,D0.L),A0
	move.l	(A0),D1
.bnext
	dbf	D2,.back
.check
	tst.l	D3
	beq.b	.notfound
	tst.l	D1
	beq.b	.notfound
	tst.l	D4
	bmi.b	.notfound
	move.l	D3,D0
	move.l	D4,D5
	bra.b	.exit
.notfound
	moveq	#0,D0
.exit
	RESTORE_REGS	D2-D4/A0-A2
	rts

; D7 = 0: add the size needed to D6, else write the entries at A3 (updated)
; > D0 = 0 on success
ScanDirCache:
	STORE_REGS	D1-D5/D7/A0-A2/A4-A6
	bsr	InitPreloadAllQueue
.dir_loop
	move.l	preload_all_queue_read(pc),D0
	cmp.l	preload_all_queue_write(pc),D0
	bcc.b	.done
	bsr	CopyPreloadAllQueueEntryToScan
	addq.l	#1,preload_all_queue_read
	bsr	ScanDirCacheDir
	tst.l	D0
	bne.b	.error
	bra.b	.dir_loop
.done
	moveq	#0,D0
	bra.b	.exit
.error
	moveq	#-1,D0
.exit
	RESTORE_REGS	D1-D5/D7/A0-A2/A4-A6
	rts

ScanDirCacheDir:
	STORE_REGS	D1-D5/D7/A0-A2/A4-A6
	moveq	#DIRCACHE_DIR,D1
	moveq	#0,D2
	lea	preload_all_scan_path(pc),A0
	bsr	DirCacheEntry
	bsr	OpenPreloadAllDir
	tst.l	D0
	beq	.error
	move.l	D0,preload_all_dirlock
	bsr	AllocInfoBlock
	move.l	D0,preload_all_infoblock
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	Examine
	tst.l	D0
	beq.b	.error
.loop
	move.l	preload_all_dirlock(pc),D1
	move.l	preload_all_infoblock(pc),D2
	move.l	_DosBase,A6
	JSRLIB	ExNext
	tst.l	D0
	beq.b	.done
	move.l	preload_all_infoblock(pc),A1
	lea	fib_FileName(A1),A0
	move.l	fib_Size(A1),D2
	moveq	#DIRCACHE_FILE,D1
	move.l	fib_DirEntryType(A1),D0
	bmi.b	.entry
	beq.b	.loop
	moveq	#DIRCACHE_SUBDIR,D1
	moveq	#0,D2
	bsr	QueuePreloadAllChildDir
.entry
	bsr	DirCacheEntry
	bra.b	.loop
.done
	moveq	#0,D0
	bsr	ClosePreloadAllScan
	bra.b	.exit
.error
	moveq	#-1,D0
	bsr	ClosePreloadAllScan
.exit
	RESTORE_REGS	D1-D5/D7/A0-A2/A4-A6
	rts

; < D1 = type, D2 = size, A0 = name
; D7 = 0: D6 += entry size, else write the entry at A3 and advance A3
DirCacheEntry:
	STORE_REGS	D0/D3/A0-A1
	move.l	A0,D0
	bsr	StrlenAsm
	move.l	D0,D3
	addq.l	#2,D3			; '\0' + round up to even
	and.w	#$FFFE,D3
	addq.l	#DIRCACHE_NAME,D3
	tst.l	D7
	bne.b	.write
	add.l	D3,D6
	bra.b	.exit
.write
	move.w	D3,DIRCACHE_NEXT(A3)
	move.b	D1,DIRCACHE_TYPE(A3)
	clr.b	DIRCACHE_TYPE+1(A3)
	move.l	D2,DIRCACHE_SIZE(A3)
	lea	DIRCACHE_NAME(A3),A1
.copy
	move.b	(A0)+,(A1)+
	bne.b	.copy
	add.l	D3,A3
.exit
	RESTORE_REGS	D0/D3/A0-A1
	rts

dircache_offset:
	dc.l	0
slave_alloc_size:
	dc.l	0

; Loads PRELOAD1..PRELOAD7 files in high chip memory and exposes them to
; the relocated file hooks without enabling the rolling FILECACHE path.
LoadMultiPreloadFiles:
	STORE_REGS
	SET_VAR_CONTEXT
	bsr	MultiPreloadAny
	tst.l	D0
	beq	.exit
	tst.b	preload_file
	beq.b	.no_single_preload
	bra	.exit
.no_single_preload
	lea	multi_preload_files(pc),A2
	LEAVAR_D	preload_cache_addresses,D4
	LEAVAR_D	preload_cache_sizes,D5
	moveq	#0,D6
	moveq	#PRELOAD_MULTI_MAX-1,D7
.size_loop
	move.l	D4,A0
	clr.l	(A0)
	move.l	D5,A0
	clr.l	(A0)
	tst.b	(A2)
	beq	.size_next

	LEAVAR	data_directory,A1
	move.l	A1,D0
	move.l	#tmpstring2,D1
	bsr	StrcpyAsm
	move.l	A2,D2
	move.l	#200,D3
	bsr	AddPart

	move.l	#tmpstring2,D0
	bsr	GetFileLength
	tst.l	D0
	bmi	.file_error
	move.l	D5,A0
	move.l	D0,(A0)
	move.l	D0,D1
	add.l	#$F,D1
	and.l	#$FFFFFFF0,D1
	add.l	D1,D6
	bra	.size_next

.file_error
.size_next
	lea	PRELOAD_NAME_SIZE(A2),A2
	addq.l	#4,D4
	addq.l	#4,D5
	dbf	D7,.size_loop
	tst.l	D6
	beq	.exit

	GETVAR_L	cdio_buffer_1,D0
	sub.l	D6,D0
	and.l	#$FFFFFFF0,D0
	GETVAR_L	read_buffer_address,D1
	cmp.l	D1,D0
	bcc.b	.chip_space_ok
	bra	.exit
.chip_space_ok
	move.l	D6,allocated_multi_filesize
	move.l	D0,A1
	move.l	D6,D0
	move.l	_SysBase,A6
	JSRLIB	AllocAbs
	move.l	D0,allocated_multi_filecache
	SETVAR_L	D0,preload_cache_start
	beq	.alloc_error

	move.l	D0,D1
	add.l	allocated_multi_filesize(pc),D1
	add.l	#$F,D1
	and.l	#$FFFFFFF0,D1
	SETVAR_L	D1,preload_cache_end

	lea	multi_preload_files(pc),A2
	LEAVAR	preload_cache_files,A3
	LEAVAR_D	preload_cache_addresses,D4
	LEAVAR_D	preload_cache_sizes,D5
	move.l	allocated_multi_filecache(pc),D6
	moveq	#PRELOAD_MULTI_MAX-1,D7
.load_loop
	move.l	D5,A0
	move.l	(A0),D3
	beq	.load_next

	LEAVAR	data_directory,A1
	move.l	A1,D0
	move.l	#tmpstring2,D1
	bsr	StrcpyAsm
	move.l	A2,D2
	move.l	#200,D3
	bsr	AddPart

	move.l	#tmpstring2,D1
	move.l	#MODE_OLDFILE,D2
	move.l	_DosBase,A6
	JSRLIB	Open
	move.l	D0,multi_preload_filehandle
	beq	.open_error

	move.l	D5,A0
	move.l	(A0),D3
	move.l	multi_preload_filehandle(pc),D1
	move.l	D6,D2
	JSRLIB	Read
	cmp.l	D3,D0
	bne	.read_error

	move.l	multi_preload_filehandle(pc),D1
	JSRLIB	Close
	clr.l	multi_preload_filehandle

	move.l	A2,D0
	move.l	A3,D1
	bsr	StrcpyAsm
	move.l	D4,A0
	move.l	D6,(A0)
	move.l	D5,A0
	move.l	D3,(A0)

	bra	.advance

.read_error
	move.l	multi_preload_filehandle(pc),D1
	beq.b	.no_close_read
	JSRLIB	Close
	clr.l	multi_preload_filehandle
.no_close_read
.open_error
	move.l	D5,A0
	move.l	(A0),D3
	move.l	D4,A0
	clr.l	(A0)
	move.l	D5,A0
	clr.l	(A0)
.advance
	move.l	D3,D0
	add.l	#$F,D0
	and.l	#$FFFFFFF0,D0
	add.l	D0,D6
.load_next
	lea	PRELOAD_NAME_SIZE(A2),A2
	lea	PRELOAD_NAME_SIZE(A3),A3
	addq.l	#4,D4
	addq.l	#4,D5
	dbf	D7,.load_loop
	bra	.exit

.alloc_error
.exit
	RESTORE_REGS
	rts

MultiPreloadAny:
	movem.l	D7/A2,-(A7)
	lea	multi_preload_files(pc),A2
	moveq	#PRELOAD_MULTI_MAX-1,D7
.loop
	tst.b	(A2)
	bne.b	.yes
	lea	PRELOAD_NAME_SIZE(A2),A2
	dbf	D7,.loop
	moveq	#0,D0
	bra.b	.exit
.yes
	moveq	#1,D0
.exit
	movem.l	(A7)+,D7/A2
	rts

FreeMultiPreloadFiles:
	STORE_REGS
	SET_VAR_CONTEXT
	move.l	allocated_multi_filecache(pc),D0
	beq.b	.exit
	move.l	D0,A1
	move.l	allocated_multi_filesize(pc),D0
	beq.b	.clear
	move.l	_SysBase,A6
	JSRLIB	FreeMem
.clear
	clr.l	allocated_multi_filecache
	clr.l	allocated_multi_filesize
	CLRVAR_L	preload_cache_start
	CLRVAR_L	preload_cache_end
.exit
	RESTORE_REGS
	rts
DetectDebugger:
	bsr	get_system_vbr
	
	MOVE.L	D0,A0
	move.l	($7C,A0),A0	; NMI interrupt
	move.l	A0,D0

	CMP.L	#"HRT!",-4(A0)
	BNE.S	.nohrt

	MOVE.L	-8(A0),A0
	CMP.L	#"HRT!",4(A0)
	BNE.S	.nohrt	
	
	move.l	D0,debugger_nmi	; HRT entrypoint is here, not in global struct
							; because we need to access it without any registers set
	
	; locate resload + CDBUFFER below HRT
	; (HRT locates itself automatically around $1C0000 which leaves plenty of room to install resload
	; unless it is an AGA game or RN loader is used with diskfiles)
	
	SETVAR_L	A0,resload_top
.nohrt	
	rts
	
AllocInfoBlock:
	STORE_REGS	D1/D2/A0/A1/A6
	move.l	#DOS_FIB,D1
	moveq.l	#0,D2
	move.l	_DosBase,A6
	JSRLIB	AllocDosObject
	tst.l	D0
	beq	.error
	RESTORE_REGS	D1/D2/A0/A1/A6
	rts

.error:
	bra	CloseAll


FreeInfoBlock
	STORE_REGS
	tst.l	D0
	beq.b	.exit	; safety
	move.l	D0,D2
	move.l	#DOS_FIB,D1
	move.l	_DosBase,A6
	JSRLIB	FreeDosObject
.exit
	RESTORE_REGS
	rts


examine:
	STORE_REGS	D1-A6
	move.l	_DosBase,A6
	JSRLIB	Examine
	RESTORE_REGS	D1-A6
	rts
	

; *** open window/get console output handle

OpenOutput:
	STORE_REGS
	tst.l	ConHandle
	bne.b	.go			; already open

	move.l	_DosBase(pc),a6
	JSRLIB	Output
	move.l	D0,ConHandle
	bne	.go		; Output? Ok.

	move.l	_DosBase(pc),A6
	lea	ConName(pc),A0
	tst.b	(A0)		; Maybe we don't want to open a console
	beq	.nowin
	move.l	a0,D1
	move.l	#MODE_NEWFILE,D2
	JSRLIB	Open
.exit
	move.l	D0,ConHandle
.go
	RESTORE_REGS
	rts

.nowin
	moveq.l	#0,D0
	bra	.exit

ComputeAttnFlags:
	STORE_REGS
	move.l	_SysBase,A6
	moveq.l	#0,D0
	move.b	AttnFlags+1(A6),D0
	btst	#AFB_68040,D0
	beq.b	.noclr6888x

	; remove 6888x coprocessors declaration if 68040+ is set

	bclr	#AFB_68881,D0
	bclr	#AFB_68882,D0
.noclr6888x
	SET_VAR_CONTEXT
	SETVAR_L	D0,attnflags	; save attnflags in fastmem
	RESTORE_REGS
	rts
	

MakeRawTable:
	STORE_REGS
	SET_VAR_CONTEXT
	move.l	_SysBase,A6
	moveq	#0,D0
	lea	.kbname(pc),A1
	JSRLIB	OpenLibrary
	tst.l	D0
	beq	.exit
	move.l	D0,A6

	JSRLIB	AskKeyMapDefault
	move.l	D0,A2

	LEAVAR	raw_ascii_table,A5

	; create a fake event

	lea	(-22,A7),A7
	move.l	A7,A3
	
	moveq.l	#10,D0
.clrloop
	clr.w	(A3)+
	dbf	D0,.clrloop

	move.l	A7,A3

	move.b	#IECLASS_RAWKEY,(ie_Class,A3)

	clr.w	(ie_Qualifier,A3)
	bsr	.convloop

	move.w	#IEQUALIFIER_LSHIFT,(ie_Qualifier,A3)
	bsr	.convloop

	move.w	#IEQUALIFIER_LALT,(ie_Qualifier,A3)
	bsr	.convloop

	move.w	#IEQUALIFIER_LSHIFT|IEQUALIFIER_LALT,(ie_Qualifier,A3)
	bsr	.convloop

	lea	(22,A7),A7

	; close library

	move.l	A6,A1
	move.l	_SysBase,A6
	JSRLIB	CloseLibrary
	
.exit
	RESTORE_REGS
	RTS

; <A3: event
; <A5: buffer
; <A2: keymap

.convloop:
	moveq.l	#0,D2
	lea	-4(A7),A7
.loop
	move.l	A7,A1
	moveq.l	#4,D1
	move.l	A3,A0
	move.w	D2,(ie_Code,A0)
	JSRLIB	MapRawKey

	cmp.l	#1,D0
	beq.b	.onechar
	clr.l	(A7)
.onechar
	move.b	(A7),(A5)+	; only first char
	addq.l	#1,D2
	cmp.w	#$80,D2
	bne.b	.loop

	lea	4(A7),A7
	rts

.kbname:
	dc.b	"keymap.library",0
	even

	
		IFEQ	1
CheckHardwareReqs:
	btst	#WHDLB_NoError,D0
	beq.b	.nonfatal

	move.l	D0,-(A7)		; fixed a long time bug in whdload emulation in 2015 :)
	moveq.l	#-1,D0
	JSRGEN	SetRTFileError
	move.l	(A7)+,D0
.nonfatal
	SET_VAR_CONTEXT
	TSTVAR_L	forcewhd_flag		; ignore all checks for badly written slaves
	bne	.noagachk
	

.no020chk

	btst	#WHDLB_ReqAGA,D0
	beq	.noagachk
	
	bsr	CheckAGA
	tst.l	D0
	bne	WHDAgaError
.noagachk
	rts



	ENDC
	

; < A1: message to display (null terminated)
Display:
	STORE_REGS
	clr.l	d3

.aff_count:
	tst.b	(A1,D3)		
	beq.b	.aff_ok
	addq	#1,D3
	bra.b	.aff_count
.aff_ok
	move.l	A1,D2
	move.l	ConHandle(PC),D1
	beq	.1		; If no console, write nothing
	move.l	_DosBase(pc),a6
	JSRLIB	Write
.1
	RESTORE_REGS
	rts

linefeed:
	dc.b	10,13,0
error_prefix:
	dc.b	"** Error: ",0
	
readargs_error:
	dc.b	"ReadArgs error",0
version:
	dc.b	"$VER "
help:
	dc.b	"CD32LOAD version ",MAJOR_VERSION+'0',"."
	dc.b	MINOR_VERSION+'0',SUBMINOR_VERSION+'0',10,13,0
	
ConName:
	dc.b	"CON:20/20/350/200/CD32Load - JOTD 2016-2018/CLOSE",0
TaskName:
	dc.b	"CD32Load",0
dosname:
	dc.b	"dos.library",0
lowname:
	dc.b	"lowlevel.library",0
gfxname:
	dc.b	"graphics.library",0
cdx_name:
	dc.b	"CD0:",0
	even
slave_name:
	blk.b	255,0
data_str:
	blk.b	255,0
cd_slave_name:
	blk.b	255,0
nullname:
	dc.b	0
	blk.b	$4,0	; to hack the paths devname => CD0
current_dir
	blk.b	$100,0
	even


ProgArgs:
	blk.l	120,0
ProgArgsEnd:

TaskArgsPtr:
	dc.l	0
TaskArgsLength:
	dc.l	0
TaskPointer:
	dc.l	0
TaskLower:
	dc.l	0
OriginalStack:
	dc.l	0
ConHandle:
	dc.l	0

	
allocated_filecache:
	dc.l	0
allocated_filesize:
	dc.l	0
RtnMess:
	dc.l	0

rdargs_struct:
	dc.l	0

diskunit_number:
	dc.l	0
idehd_flag:
	dc.l	0
_SysBase:
	dc.l	0
_DosBase:
	dc.l	0
_GfxBase:
	dc.l	0
_LowlevelBase:
	dc.l	0
max_cdbuffer_address:
	dc.l	0
; offset of the buffer for the aux CD slave
cd_slave_offset:
	dc.l	0
whd_slave_header:
	ds.l	8
cd_slave_header:
	ds.l	8
cd_slave_size:
	dc.l	0
slave_start:
	dc.l	0
whd_slave_size:
	dc.l	0
swapjoy:
	dc.l	0
force_expmem:
	dc.l	0
force_chipmem:
	dc.l	0
fast_reloc_end
	dc.l	0
timeout_in_seconds:
	dc.l	0
pretend_flag
	dc.l	0
reloc_len:
	dc.l	0
resload_len:
	dc.l	0
active_reloc_start:
	dc.l	0
active_reloc_end:
	dc.l	0
active_whd_bootstrap:
	dc.l	0
loader_len
	dc.l	0
loader_start
	dc.l	0
dumpakiko_flag
	dc.l	0
force_flag:
	dc.l	0

force_optional_memory_flag
	dc.l	0
preloadall_flag:
	dc.l	0
preloadall_loaded_flag:
	dc.l	0
cachelbaall_flag:
	dc.l	0
preload_all_file_count:
	dc.l	0
preload_all_loaded_count:
	dc.l	0
preload_all_dirlock:
	dc.l	0
preload_all_infoblock:
	dc.l	0
preload_all_filehandle:
	dc.l	0
preload_all_current_size:
	dc.l	0
preload_all_entry_cursor:
	dc.l	0
preload_all_data_cursor:
	dc.l	0
preload_all_dir_queue_ptr:
	dc.l	0
preload_all_dir_queue_size:
	dc.l	0
preload_all_queue_read:
	dc.l	0
preload_all_queue_write:
	dc.l	0
preload_all_queue_full_flag:
	dc.l	0
preload_all_path_too_long_flag:
	dc.l	0
	cnop	0,4
infobuffer:
	blk.b	id_SIZEOF,0

kickstart_filename:
	dc.b	"DEVS:Kickstarts/Kick"
kickstart_suffix:
	blk.b	24,0
tmpstring2:
	blk.b	PRELOAD_FULL_PATH_SIZE,0
unhacked_data_directory:
	blk.b	200,0
preload_file:
	blk.b	32,0
multi_preload_files:
	blk.b	PRELOAD_MULTI_MAX*PRELOAD_NAME_SIZE,0
multi_preload_filehandle:
	dc.l	0
preload_all_scan_path:
	blk.b	PRELOAD_NAME_SIZE,0
preload_all_entry_path:
	blk.b	PRELOAD_NAME_SIZE,0
allocated_multi_filecache:
	dc.l	0
allocated_multi_filesize:
	dc.l	0
allocated_preload_all_entries:
	dc.l	0
allocated_preload_all_entries_size:
	dc.l	0
allocated_preload_all_data:
	dc.l	0
preload_all_chip_top:
	dc.l	0
allocated_preload_all_data_size:
	dc.l	0
allocated_lba_cache_entries:
	dc.l	0
allocated_lba_cache_entries_size:
	dc.l	0
allocated_lba_cache_previous_start:
	dc.l	0
allocated_lba_cache_previous_end:
	dc.l	0
cdio_asked_buf_str:
	blk.b	20,0
explicit_joypad_option:
	dc.b	0
	even
; labels
	
	include util.asm
