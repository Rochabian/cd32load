;==========================================================================
; CrunchMania decruncher (CrM! CrM2 Crm! Crm2, Thomas Schwarz), as required
; by WHDLoad resload_Decrunch v17+. Algorithm after "ancient" by Teemu
; Suutari (BSD license): the stream is read backwards with an LSB-first bit
; reader, the output is written backwards; LZH mode uses canonical Huffman
; tables, "m" variants are delta-coded ("sampled").
;
; < A0: packed data (word aligned), A1: destination (can be equal to A0)
; > D0: unpacked size, 0 if not CrunchMania, -1 if the data is corrupt
; all other registers are preserved
;
; If destination and source overlap, the packed data is first moved 32 bytes
; below the destination, which are saved and restored at the end (like
; WHDLoad: "some memory before the decompressed data may be temporarly
; overwritten and at the end restored").
;==========================================================================

CRM_TAB_MAXD = 0
CRM_TAB_COUNT = 2		; 16 words, index = depth
CRM_TAB_FIRST = 34		; 16 words
CRM_TAB_BASE = 66		; 16 words
CRM_TAB_SYM = 98		; 512 words
CRM_TAB_SIZE = CRM_TAB_SYM+512*2
CRM_OVERLAP_SHIFT = 32

CRMDecrunch:
	movem.l	d1-d7/a0-a6,-(a7)
	move.l	a7,a6			; A6: stack for the error exit
	move.l	(a0),d0
	moveq	#0,d1			; bit 0: LZH, bit 1: sampled
	cmp.l	#'CrM!',d0
	beq.b	.known
	cmp.l	#'CrM2',d0
	beq.b	.lzh
	cmp.l	#'Crm!',d0
	beq.b	.sampled
	cmp.l	#'Crm2',d0
	bne	.notcrm
	bset	#1,d1
.lzh
	bset	#0,d1
	bra.b	.known
.sampled
	bset	#1,d1
.known
	lea	crm_flags(pc),a2
	move.b	d1,(a2)
	move.l	6(a0),d4		; unpacked size
	beq	.corrupt
	move.l	10(a0),d3		; packed size
	beq	.corrupt
	move.l	a1,a4			; A4 = output start
	lea	(a1,d4.l),a5		; A5 = output end

	; overlapping source/destination: move the packed data below
	lea	crm_saved(pc),a2
	clr.l	(a2)
	lea	14(a0,d3.l),a2		; end of the packed data
	cmp.l	a2,a1
	bcc.b	.nooverlap
	cmp.l	a0,a5
	bls.b	.nooverlap
	lea	-CRM_OVERLAP_SHIFT(a1),a2
	lea	crm_saved(pc),a3
	move.l	a2,(a3)+		; where to restore
	moveq	#CRM_OVERLAP_SHIFT/4-1,d0
.save
	move.l	(a2)+,(a3)+
	dbf	d0,.save
	lea	-CRM_OVERLAP_SHIFT(a1),a1
	moveq	#14,d0
	add.l	d3,d0
	bsr	CopyMem			; A0 -> A1, D0 bytes, overlap safe
	move.l	a1,a0
	move.l	a4,a1
.nooverlap

	; bit reader: 32 bit content + 16 bit shift at the end of the stream
	lea	14-6(a0,d3.l),a2	; A2: backwards read pointer
	lea	14(a0),a3		; A3: start of the stream
	moveq	#0,d6
	move.b	(a2),d6
	lsl.l	#8,d6
	move.b	1(a2),d6
	lsl.l	#8,d6
	move.b	2(a2),d6
	lsl.l	#8,d6
	move.b	3(a2),d6
	moveq	#0,d0
	move.b	4(a2),d0
	lsl.w	#8,d0
	move.b	5(a2),d0
	cmp.w	#16,d0
	bhi	.corrupt
	moveq	#16,d1
	sub.w	d0,d1
	lsr.l	d1,d6
	moveq	#16,d7
	add.w	d0,d7			; D7: bits available in D6

	move.l	a5,a1			; A1: backwards write pointer
	btst	#0,crm_flags(pc)
	bne	.lzh_block

	;--- standard mode
.std_loop
	cmp.l	a4,a1
	bls	.done
	bsr	.getbit
	beq.b	.std_match
	moveq	#8,d0
	bsr	.getbits
	move.b	d0,-(a1)
	bra.b	.std_loop
.std_match
	moveq	#0,d2			; length code: 0, 10, 110, 111
	bsr	.getbit
	beq.b	.std_li
	moveq	#1,d2
	bsr	.getbit
	beq.b	.std_li
	moveq	#2,d2
	bsr	.getbit
	beq.b	.std_li
	moveq	#3,d2
.std_li
	moveq	#0,d0
	move.b	.lbits(pc,d2.w),d0
	bsr	.getbits
	add.w	d2,d2
	add.w	.loffs(pc,d2.w),d0
	addq.l	#2,d0
	move.l	d0,d3			; D3: count
	cmp.w	#23,d3
	bne.b	.std_copy
	; run of literal bytes
	bsr	.getbit
	beq.b	.std_l14
	moveq	#5,d0
	bra.b	.std_lrun
.std_l14
	moveq	#14,d0
.std_lrun
	bsr	.getbits
	moveq	#15,d3
	add.l	d0,d3
	move.l	a1,d0
	sub.l	a4,d0
	cmp.l	d3,d0
	bcs	.corrupt
	subq.l	#1,d3
.std_lit
	moveq	#8,d0
	bsr	.getbits
	move.b	d0,-(a1)
	dbf	d3,.std_lit
	bra.b	.std_loop
.std_copy
	bcs.b	.std_dist		; count < 23
	subq.l	#1,d3
.std_dist				; distance code: 0 -> 5+..., 10 -> 0+..., 11 -> 544+...
	bsr	.getbit
	bne.b	.std_d1
	moveq	#9,d0
	bsr	.getbits
	add.l	#32,d0
	bra.b	.std_dgot
.std_d1
	bsr	.getbit
	bne.b	.std_d11
	moveq	#5,d0
	bsr	.getbits
	bra.b	.std_dgot
.std_d11
	moveq	#14,d0
	bsr	.getbits
	add.l	#544,d0
.std_dgot
	bsr	.copy
	bra	.std_loop

.lbits	dc.b	1,2,4,8
.loffs	dc.w	0,2,6,22

	;--- LZH mode
.lzh_block
	lea	crm_lentab(pc),a0
	moveq	#9,d4
	bsr	.readtable
	lea	crm_disttab(pc),a0
	moveq	#4,d4
	bsr	.readtable
	moveq	#16,d0
	bsr	.getbits
	move.l	d0,d5			; D5: items-1
.lzh_item
	lea	crm_lentab(pc),a0
	bsr	.decode
	btst	#8,d0
	beq.b	.lzh_match
	cmp.l	a4,a1
	bls	.corrupt
	move.b	d0,-(a1)
	bra.b	.lzh_next
.lzh_match
	addq.l	#3,d0
	move.l	d0,d3
	lea	crm_disttab(pc),a0
	bsr	.decode
	move.l	d0,d2
	bne.b	.lzh_dbits
	moveq	#1,d0
	bsr	.getbits
	addq.l	#1,d0
	bra.b	.lzh_dgot
.lzh_dbits
	bsr	.getbits
	bset	d2,d0
	addq.l	#1,d0
.lzh_dgot
	bsr	.copy
.lzh_next
	subq.l	#1,d5
	bcc.b	.lzh_item
	bsr	.getbit
	bne.b	.lzh_block
	cmp.l	a4,a1
	bne	.corrupt

.done
	btst	#1,crm_flags(pc)
	beq.b	.nodelta
	moveq	#0,d0
	move.l	a4,a0
.delta
	add.b	(a0),d0
	move.b	d0,(a0)+
	cmp.l	a5,a0
	bcs.b	.delta
.nodelta
	move.l	a5,d0
	sub.l	a4,d0			; unpacked size
	bra.b	.exit

.corrupt
	move.l	a6,a7
	moveq	#-1,d0
.exit
	; restore the memory below the destination if it was used
	lea	crm_saved(pc),a2
	move.l	(a2)+,d1
	beq.b	.norestore
	move.l	d1,a3
	moveq	#CRM_OVERLAP_SHIFT/4-1,d1
.restore
	move.l	(a2)+,(a3)+
	dbf	d1,.restore
.norestore
	movem.l	(a7)+,d1-d7/a0-a6
	rts
.notcrm
	moveq	#0,d0
	movem.l	(a7)+,d1-d7/a0-a6
	rts

;--- copy D3 bytes from distance D0 (backwards output)
.copy
	tst.l	d0
	beq	.corrupt_sub
	move.l	a1,d1
	sub.l	a4,d1
	cmp.l	d3,d1
	bcs	.corrupt_sub
	lea	(a1,d0.l),a0
	cmp.l	a5,a0
	bhi	.corrupt_sub
	subq.l	#1,d3
.copyl
	move.b	-1(a1,d0.l),-(a1)
	dbf	d3,.copyl
	rts

;--- one bit in D0, Z flag set if 0
.getbit
	tst.w	d7
	bne.b	.gb_have
	cmp.l	a3,a2
	bls	.corrupt_sub
	moveq	#0,d6
	move.b	-(a2),d6
	moveq	#8,d7
.gb_have
	subq.w	#1,d7
	moveq	#1,d0
	and.l	d6,d0
	lsr.l	#1,d6
	tst.l	d0
	rts

;--- D0 bits (1-16, LSB first) in D0, trashes D1
.getbits
	cmp.w	d0,d7
	bcc.b	.gbs_ok
.gbs_fill
	cmp.l	a3,a2
	bls	.corrupt_sub
	moveq	#0,d1
	move.b	-(a2),d1
	lsl.l	d7,d1
	or.l	d1,d6
	addq.w	#8,d7
	cmp.w	d0,d7
	bcs.b	.gbs_fill
.gbs_ok
	moveq	#1,d1
	lsl.l	d0,d1
	subq.l	#1,d1
	and.l	d6,d1
	lsr.l	d0,d6
	sub.w	d0,d7
	move.l	d1,d0
	rts

;--- read a canonical Huffman table at A0, D4 = value bits
.readtable
	movem.l	d2-d5,-(a7)
	moveq	#4,d0
	bsr	.getbits
	move.w	d0,CRM_TAB_MAXD(a0)
	beq	.corrupt_sub
	move.w	d0,d5			; D5: max depth
	moveq	#1,d2			; depth
.rt_counts
	move.w	d2,d0
	cmp.w	d4,d0
	bls.b	.rt_c1
	move.w	d4,d0
.rt_c1
	bsr	.getbits
	move.w	d2,d1
	add.w	d1,d1
	move.w	d0,CRM_TAB_COUNT(a0,d1.w)
	addq.w	#1,d2
	cmp.w	d5,d2
	bls.b	.rt_counts
	moveq	#0,d3			; code
	moveq	#0,d2			; symbol index
	moveq	#1,d1			; depth
.rt_depth
	move.w	d5,d0
	sub.w	d1,d0			; maxd-depth
	move.l	d3,-(a7)
	lsr.l	d0,d3
	move.w	d1,-(a7)
	add.w	d1,d1
	move.w	d3,CRM_TAB_FIRST(a0,d1.w)
	move.w	d2,CRM_TAB_BASE(a0,d1.w)
	move.w	CRM_TAB_COUNT(a0,d1.w),d1	; symbols at this depth
	move.w	(a7)+,d0		; depth (restored below)
	move.l	(a7)+,d3
	move.w	d0,-(a7)
	bra.b	.rt_symn
.rt_sym
	cmp.w	#512,d2
	bcc	.corrupt_sub
	move.w	d1,-(a7)
	move.w	d4,d0
	bsr	.getbits
	move.w	d2,d1
	add.w	d1,d1
	move.w	d0,CRM_TAB_SYM(a0,d1.w)
	addq.w	#1,d2
	move.w	2(a7),d1		; depth
	move.w	d5,d0
	sub.w	d1,d0
	moveq	#1,d1
	lsl.l	d0,d1
	add.l	d1,d3			; code += 1<<(maxd-depth)
	move.w	(a7)+,d1
.rt_symn
	dbf	d1,.rt_sym
	move.w	(a7)+,d1		; depth
	addq.w	#1,d1
	cmp.w	d5,d1
	bls.b	.rt_depth
	movem.l	(a7)+,d2-d5
	rts

;--- decode a symbol with the table at A0, > D0
.decode
	movem.l	d1-d3,-(a7)
	moveq	#0,d1			; accumulated code
	moveq	#1,d2			; depth
.dc_loop
	bsr	.getbit
	add.l	d1,d1
	or.l	d0,d1
	move.w	d2,d3
	add.w	d3,d3
	move.l	d1,d0
	sub.w	CRM_TAB_FIRST(a0,d3.w),d0
	bcs.b	.dc_next
	cmp.w	CRM_TAB_COUNT(a0,d3.w),d0
	bcs.b	.dc_found
.dc_next
	addq.w	#1,d2
	cmp.w	CRM_TAB_MAXD(a0),d2
	bls.b	.dc_loop
	bra	.corrupt_sub
.dc_found
	add.w	CRM_TAB_BASE(a0,d3.w),d0
	add.w	d0,d0
	move.w	CRM_TAB_SYM(a0,d0.w),d0
	and.l	#$ffff,d0
	movem.l	(a7)+,d1-d3
	rts

.corrupt_sub
	bra	.corrupt		; A6 restores the stack

	even
crm_flags	dc.w	0
crm_saved	ds.l	1+CRM_OVERLAP_SHIFT/4
crm_lentab	ds.b	CRM_TAB_SIZE
crm_disttab	ds.b	CRM_TAB_SIZE
	even
