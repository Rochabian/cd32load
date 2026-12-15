;==========================================================================
; Old format RNC1 decruncher (Rob Northen, used by Moonstone, Heimdall,
; Rodland...), as required by WHDLoad resload_Decrunch. Algorithm after
; "ancient" by Teemu Suutari (BSD license): the stream is read backwards
; with an MSB-first bit reader, literal bytes are read directly from the
; stream, the output is written backwards.
;
; The old and the new RNC1 format share the id "RNC\1": RNC1OldCheck uses
; the heuristic of ancient (stream start bits, then the CRC of the new format).
;
; If destination and source overlap, a first pass without output measures
; how far the output would overtake the unread packed data. The packed data
; is then moved that much below the destination; that memory is saved and
; restored at the end (like WHDLoad: "some memory before the decompressed
; data may be temporarly overwritten and at the end restored").
;==========================================================================

RNCO_MAXSHIFT = 256

; < A0: packed data ("RNC\1")
; > D0: 0 (Z set) new format, 1 old format
RNC1OldCheck:
	movem.l	d1-d3/a0-a1,-(a7)
	lea	8(a0),a1
	bsr	rnco_getlong
	move.l	d0,d2			; packed size
	; the old stream starts (at its end) with literal(s): bit 7 set
	move.b	11(a0,d2.l),d1
	bpl.b	.new
	; new stream: 2 filler bits always 0, literal table never empty
	move.b	18(a0),d1
	moveq	#3,d3
	and.b	d1,d3
	bne.b	.old
	and.b	#$7c,d1
	beq.b	.old
	; last resort: CRC of the new format
	move.b	14(a0),d1
	lsl.w	#8,d1
	move.b	15(a0),d1
	lea	18(a0),a0
	move.l	d2,d0
	bsr	CRC16
	cmp.w	d0,d1
	beq.b	.new
.old
	moveq	#1,d0
	bra.b	.exit
.new
	moveq	#0,d0
.exit
	movem.l	(a7)+,d1-d3/a0-a1
	tst.l	d0
	rts

; < A1: pointer (any alignment) > D0: long, A1 += 4
rnco_getlong:
	move.b	(a1)+,d0
	lsl.l	#8,d0
	move.b	(a1)+,d0
	lsl.l	#8,d0
	move.b	(a1)+,d0
	lsl.l	#8,d0
	move.b	(a1)+,d0
	rts

; < A0: packed data (any alignment), A1: destination (can overlap)
; > D0: unpacked size, -1 if the data is corrupt
; all other registers are preserved
RNC1OldDecrunch:
	movem.l	d1-d7/a0-a6,-(a7)
	move.l	a7,a6			; A6: stack for the error exit
	lea	rnco_saved(pc),a2
	clr.l	(a2)			; nothing to restore
	move.l	a1,a4			; A4 = output start
	lea	4(a0),a1
	bsr	rnco_getlong
	move.l	d0,d4			; D4 = unpacked size
	beq	.corrupt
	bsr	rnco_getlong
	move.l	d0,d3			; D3 = packed size
	beq	.corrupt
	lea	(a4,d4.l),a5		; A5 = output end

	; overlapping source/destination?
	lea	12(a0,d3.l),a2		; end of the packed data
	cmp.l	a2,a4
	bcc.b	.go
	cmp.l	a0,a5
	bls.b	.go

	; first pass: D5 = max(read pointer - write pointer)
	lea	rnco_dry(pc),a2
	st	(a2)
	move.l	#$80000000,d5
	bsr	.decode
	lea	rnco_dry(pc),a2
	sf	(a2)
	; shift = max(unread packed offset - written output offset)
	add.l	a4,d5
	sub.l	a0,d5
	; the moved packed data must not exceed the end of the output
	moveq	#12,d0
	add.l	d3,d0
	sub.l	d4,d0
	cmp.l	d0,d5
	bge.b	.s1
	move.l	d0,d5
.s1
	tst.l	d5
	bpl.b	.s2
	moveq	#0,d5
.s2
	cmp.l	#RNCO_MAXSHIFT,d5
	bhi	.corrupt
	move.l	a4,d0
	sub.l	d5,d0
	bcs	.corrupt		; would go below address 0
	move.l	d0,a1			; A1 = new place of the packed data
	; save the memory below the output
	lea	rnco_saved(pc),a2
	move.l	d5,(a2)+		; size
	move.l	a1,(a2)+		; address
	move.l	a1,a3
	move.l	d5,d0
	bra.b	.saven
.save
	move.b	(a3)+,(a2)+
.saven
	dbf	d0,.save
	; move the packed data
	moveq	#12,d0
	add.l	d3,d0
	bsr	CopyMem			; A0 -> A1, D0 bytes, overlap safe
	move.l	a1,a0
.go
	bsr	.decode
	move.l	d4,d0			; unpacked size
	bra.b	.exit

.corrupt
	move.l	a6,a7
	moveq	#-1,d0
.exit
	lea	rnco_dry(pc),a2
	sf	(a2)
	; restore the memory below the output if it was used
	lea	rnco_saved(pc),a2
	move.l	(a2)+,d1
	beq.b	.norestore
	move.l	(a2)+,a3
	bra.b	.restn
.rest
	move.b	(a2)+,(a3)+
.restn
	dbf	d1,.rest
.norestore
	movem.l	(a7)+,d1-d7/a0-a6
	rts

;--- decode (or measure when rnco_dry is set)
; < A0: packed data, D3: packed size, A4/A5: output start/end
.decode
	movem.l	d3/a0,-(a7)
	lea	12(a0),a3		; A3: start of the stream
	lea	(a3,d3.l),a2		; A2: backwards read pointer
	move.l	a5,a1			; A1: backwards write pointer
	cmp.l	a3,a2
	bls	.corrupt
	; the first byte holds an anchor bit: lowest set bit among bits 0-6
	moveq	#0,d6
	move.b	-(a2),d6
	moveq	#0,d7
	moveq	#0,d0
.anchor
	btst	d0,d6
	bne.b	.anchor_found
	addq.w	#1,d0
	cmp.w	#7,d0
	bcs.b	.anchor
	bra.b	.loop			; no anchor: start with an empty buffer
.anchor_found
	addq.w	#1,d0
	lsr.w	d0,d6
	moveq	#8,d7
	sub.w	d0,d7			; D7: bits left in D6

.loop
	; literal count, cascade of 1,1,2,2,3,10 bits
	moveq	#0,d2
.lit_casc
	lea	.litbits(pc),a0
	moveq	#0,d0
	move.b	(a0,d2.w),d0
	bsr	.getbits
	cmp.w	#5,d2
	beq.b	.lit_got
	moveq	#0,d1
	move.b	.litmax-.litbits(a0,d2.w),d1
	cmp.l	d1,d0
	bne.b	.lit_got
	addq.w	#1,d2
	bra.b	.lit_casc
.lit_got
	moveq	#0,d1
	move.b	.litoff-.litbits(a0,d2.w),d1
	add.l	d1,d0			; D0: literal count
	beq.b	.lit_done
	move.l	a1,d1
	sub.l	a4,d1
	cmp.l	d0,d1
	bcs	.corrupt
	move.l	a2,d1
	sub.l	a3,d1
	cmp.l	d0,d1
	bcs	.corrupt
	move.b	rnco_dry(pc),d1
	beq.b	.lit_write
	sub.l	d0,a2
	sub.l	d0,a1
	bsr	.mark
	bra.b	.lit_done
.lit_write
	subq.w	#1,d0
.lit_copy
	move.b	-(a2),-(a1)
	dbf	d0,.lit_copy
.lit_done
	cmp.l	a4,a1
	beq	.decode_done		; the only way to end

	; length: code 0,10,110,1110,1111 then 0,0,1,2,10 bits
	moveq	#0,d2
.len_h
	bsr	.getbit
	beq.b	.len_got
	addq.w	#1,d2
	cmp.w	#4,d2
	bcs.b	.len_h
.len_got
	lea	.lenbits(pc),a0
	moveq	#0,d0
	move.b	(a0,d2.w),d0
	bsr	.getbits
	moveq	#0,d1
	move.b	.lenoff-.lenbits(a0,d2.w),d1
	add.l	d1,d0
	addq.l	#2,d0
	move.l	d0,d2			; D2: count
	cmp.w	#2,d0
	bne.b	.dist_long
	; count 2: 0 + 6 bits, 1 + 9 bits + 64
	bsr	.getbit
	bne.b	.d9
	moveq	#6,d0
	bsr	.getbits
	bra.b	.dist_got
.d9
	moveq	#9,d0
	bsr	.getbits
	add.l	#64,d0
	bra.b	.dist_got
.dist_long
	; distance: code 0 -> 32+8 bits, 10 -> 5 bits, 11 -> 288+12 bits
	bsr	.getbit
	bne.b	.dh1
	moveq	#8,d0
	bsr	.getbits
	add.l	#32,d0
	bra.b	.dist_got
.dh1
	bsr	.getbit
	bne.b	.dh2
	moveq	#5,d0
	bsr	.getbits
	bra.b	.dist_got
.dh2
	moveq	#12,d0
	bsr	.getbits
	add.l	#288,d0
.dist_got
	; copy distance: distance+count-1, or 1 if distance is 0
	tst.l	d0
	beq.b	.rle
	add.l	d2,d0
	subq.l	#1,d0
	bra.b	.dgo
.rle
	moveq	#1,d0
.dgo
	move.l	a1,d1
	sub.l	a4,d1
	cmp.l	d2,d1
	bcs	.corrupt
	lea	(a1,d0.l),a0
	cmp.l	a5,a0
	bhi	.corrupt
	move.b	rnco_dry(pc),d1
	beq.b	.copy
	sub.l	d2,a1
	bsr	.mark
	bra	.loop
.copy
	subq.w	#1,d2
.copyl
	move.b	-1(a1,d0.l),-(a1)
	dbf	d2,.copyl
	bra	.loop

.decode_done
	movem.l	(a7)+,d3/a0
	rts

;--- first pass: D5 = max(D5, A2-A1)
.mark
	move.l	a2,d1
	sub.l	a1,d1
	cmp.l	d5,d1
	ble.b	.mark_x
	move.l	d1,d5
.mark_x
	rts

;--- one bit, Z flag set if 0, D0 preserved
.getbit
	tst.w	d7
	bne.b	.gb_have
	cmp.l	a3,a2
	bls	.corrupt
	moveq	#0,d6
	move.b	-(a2),d6
	moveq	#8,d7
.gb_have
	subq.w	#1,d7
	btst	d7,d6
	rts

;--- D0 bits (0-12, MSB first) in D0
.getbits
	move.l	d2,-(a7)
	move.w	d0,d2
	moveq	#0,d0
	bra.b	.gbs_n
.gbs_l
	add.l	d0,d0
	bsr	.getbit
	beq.b	.gbs_n
	addq.l	#1,d0
.gbs_n
	dbf	d2,.gbs_l
	move.l	(a7)+,d2
	rts

.litbits	dc.b	1,1,2,2,3,10
.litmax		dc.b	1,1,3,3,7,0
.litoff		dc.b	0,1,2,5,8,15
.lenbits	dc.b	0,0,1,2,10
.lenoff		dc.b	0,1,2,4,8
	even
rnco_dry	dc.w	0
rnco_saved	ds.l	2
		ds.b	RNCO_MAXSHIFT
	even
