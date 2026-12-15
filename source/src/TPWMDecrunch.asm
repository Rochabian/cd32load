; TPWM decruncher (Turrican 3), as required by WHDLoad resload_Decrunch.
; Format: "TPWM", unpacked size, then groups of a flag byte (MSB first,
; 0 = literal byte, 1 = 2 bytes: count-3 in low nibble, distance 12 bits).
;
; < A0: packed data (any alignment), A1: destination (can overlap)
; > D0: unpacked size, -1 if corrupt
;
; The stream is decoded forwards, so decrunching in place would overwrite
; unread data. A first pass without output measures the stream length and
; how far the output overtakes the input; on overlap the stream is moved
; that far into the destination (memory after the destination possibly
; used is saved and restored).

TPWM_MAXSAVE = 256

	movem.l	d1-d7/a0-a6,-(a7)
	move.l	a7,a6			; A6: stack for the error exit
	lea	tpwm_saved(pc),a2
	clr.l	(a2)			; nothing to restore
	move.l	a1,a4			; A4 = output start
	move.b	4(a0),d4
	lsl.l	#8,d4
	move.b	5(a0),d4
	lsl.l	#8,d4
	move.b	6(a0),d4
	lsl.l	#8,d4
	move.b	7(a0),d4		; D4 = unpacked size
	moveq	#0,d0
	tst.l	d4
	beq	.exit
	lea	(a4,d4.l),a5		; A5 = output end
	lea	8(a0),a3		; A3 = stream start

	; first pass: D3 = stream length, D5 = max(last written - next unread)
	moveq	#-1,d6
	move.l	#$80000000,d5
	bsr	.decode
	move.l	a2,d3
	sub.l	a3,d3

	; overlapping source/destination?
	cmp.l	a2,a4
	bcc.b	.go
	cmp.l	a0,a5
	bls.b	.go
	; D5 = offset of the moved stream in the output (>= 0)
	add.l	a3,d5
	sub.l	a4,d5
	addq.l	#1,d5
	bpl.b	.d_ok
	moveq	#0,d5
.d_ok
	; bytes after the output end used by the moved stream
	move.l	d5,d0
	add.l	d3,d0
	sub.l	d4,d0
	ble.b	.nosave
	cmp.l	#TPWM_MAXSAVE,d0
	bhi	.corrupt
	lea	tpwm_saved(pc),a2
	move.l	d0,(a2)+		; size
	move.l	a5,(a2)+		; address
	move.l	a5,a1
	subq.w	#1,d0
.save
	move.b	(a1)+,(a2)+
	dbf	d0,.save
.nosave
	move.l	a3,a0
	lea	(a4,d5.l),a1
	move.l	d3,d0
	bsr	CopyMem			; overlap safe
	move.l	a1,a3
.go
	moveq	#0,d6
	bsr	.decode
	move.l	d4,d0
	bra.b	.exit

.corrupt
	move.l	a6,a7
	moveq	#-1,d0
.exit
	lea	tpwm_saved(pc),a2
	move.l	(a2)+,d1
	beq.b	.norestore
	move.l	(a2)+,a3
	subq.w	#1,d1
.rest
	move.b	(a2)+,(a3)+
	dbf	d1,.rest
.norestore
	movem.l	(a7)+,d1-d7/a0-a6
	rts

;--- decode stream A3 to A4-A5, D6 <> 0: measure only
; > A2: end of the stream
.decode
	move.l	a3,a2
	move.l	a4,a1
.group
	move.b	(a2)+,d0		; flags
	moveq	#7,d7
.item
	add.b	d0,d0
	bcs.b	.match
	tst.l	d6
	bne.b	.lit_dry
	move.b	(a2)+,(a1)+
	bra.b	.next
.lit_dry
	addq.l	#1,a2
	addq.l	#1,a1
	bra.b	.mark
.match
	moveq	#0,d1
	move.b	(a2)+,d1
	moveq	#0,d2
	move.b	d1,d2
	lsr.w	#4,d2
	lsl.w	#8,d2
	move.b	(a2)+,d2		; D2: distance
	and.w	#$f,d1
	addq.w	#3,d1			; D1: count
	move.l	a1,a0
	sub.l	d2,a0			; A0: copy source
	cmp.l	a4,a0
	bcs.b	.corrupt_sub
	cmp.l	a1,a0
	bcc.b	.corrupt_sub		; distance 0
	move.l	a5,d2
	sub.l	a1,d2			; bytes left
	cmp.l	d1,d2
	bcc.b	.count_ok
	move.w	d2,d1
.count_ok
	tst.l	d6
	bne.b	.match_dry
	subq.w	#1,d1
.copy
	move.b	(a0)+,(a1)+
	dbf	d1,.copy
	bra.b	.next
.match_dry
	add.l	d1,a1
.mark
	move.l	a1,d1
	subq.l	#1,d1
	sub.l	a2,d1
	cmp.l	d5,d1
	ble.b	.next
	move.l	d1,d5
.next
	cmp.l	a5,a1
	bcc.b	.done
	dbf	d7,.item
	bra.b	.group
.done
	rts

.corrupt_sub
	bra	.corrupt		; A6 restores the stack

	even
tpwm_saved	ds.l	2
		ds.b	TPWM_MAXSAVE
	even
