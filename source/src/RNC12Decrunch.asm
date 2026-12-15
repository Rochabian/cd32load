; *** Decrunches a RNC type 1/2 file (Rob Northen Cruncher, header: RNC\01, RNC\02)
; *** Ripped from SSBOOT/HOOK (Cannon Fodder2, SWOS)

; in: A0: crunched buffer start
; in: A1: destination (may be the same !!)

; This type of cruncher is very heavily used in lots of games
; from EOA, Team 17 (when not using ATN!), Renegade, Akklaim, and lots of others.
; ex: Mortal Kombat

	movem.l	D0/D1/A0,-(sp)
	bsr	get_longword
	cmp.l	#$524E4302,D0
	movem.l	(sp)+,D0/D1/A0
	beq	RNC2Dec
	movem.l	D0/D1/A0,-(sp)
	bsr	get_longword
	cmp.l	#$524E4301,D0
	movem.l	(sp)+,D0/D1/A0
	beq.b	RNC1Dec_select

	rts			; exit

RNC1Dec_select:
	; old and new RNC1 share the same id (see RNCOldDecrunch.asm)
	bsr	RNC1OldCheck
	beq.b	RNC1Dec			; new format
	bra	RNC1OldDecrunch		; D0: size, -1 if corrupt

RNC1Dec:
	MOVEM.L        D0-D7/A0-A6,-(SP)

	RELOC_STACK

	LEA            -$180(SP),SP
	MOVEA.L        SP,A2
	BSR            get_longword	; RNC\01 signature
	MOVEQ          #$0,D1
	CMPI.L         #$524E4301,D0	; RNC\01 tag.
	BNE            L706
	BSR            get_longword
	MOVE.L         D0,$180(SP)	; decrunched length
	LEA            $A(A0),A3	; skip CRC
	MOVEA.L        A1,A5
	LEA            $0(A5,D0.L),A6
	BSR            get_longword
	LEA            $0(A3,D0.L),A4
	CLR.W          -(SP)
	CMPA.L         A4,A5
	BCC.S          L67C
	MOVEQ          #$0,D0
	MOVE.B         -$2(A3),D0
	LEA            $0(A6,D0.L),A0
	CMPA.L         A4,A0
	BLS.S          L67C
	ADDQ.W         #$2,SP
	MOVE.L         A4,D0
	BTST           #$0,D0
	BEQ.S          L64C
	ADDQ.W         #$1,A4
	ADDQ.W         #$1,A0
L64C
	MOVE.L         A0,D0
	BTST           #$0,D0
	BEQ.S          L656
	ADDQ.W         #$1,A0
L656    
	MOVEQ          #$0,D0
L658    
	CMPA.L         A0,A6
	BEQ.S          L664
	MOVE.B         -(A0),D1
	MOVE.W         D1,-(SP)
	ADDQ.B         #$1,D0
	BRA.S          L658
L664    
	MOVE.W         D0,-(SP)
	ADDA.L         D0,A0
L668    
	LEA            -$20(A4),A4
	MOVEM.L        (A4),D0-D7
	MOVEM.L        D0-D7,-(A0)
	CMPA.L         A3,A4
	BHI.S          L668
	SUBA.L         A4,A3
	ADDA.L         A0,A3
L67C    
	MOVEQ          #$0,D7
	MOVE.B         $1(A3),D6
	ROL.W          #$8,D6
	MOVE.B         (A3),D6
	MOVEQ          #$2,D0
	MOVEQ          #$2,D1
	BSR            L74A
L68E    
	MOVEA.L        A2,A0
	BSR            L77A
	LEA            $80(A2),A0
	BSR            L77A
	LEA            $100(A2),A0
	BSR            L77A
	MOVEQ          #-$1,D0
	MOVEQ          #$10,D1
	BSR            L74A
	MOVE.W         D0,D4
	SUBQ.W         #$1,D4
	BRA.S          L6CE
L6B2    
	LEA            $80(A2),A0
	MOVEQ          #$0,D0
	BSR.S          L714
	NEG.L          D0
	LEA            -$1(A5,D0.L),A1
	LEA            $100(A2),A0
	BSR.S          L714
	MOVE.B         (A1)+,(A5)+
L6C8    
	MOVE.B         (A1)+,(A5)+
	DBRA           D0,L6C8
L6CE    
	MOVEA.L        A2,A0
	BSR.S          L714
	SUBQ.W         #$1,D0
	BMI.S          L6F0
L6D6    
	MOVE.B         (A3)+,(A5)+
	DBRA           D0,L6D6
	MOVE.B         $1(A3),D0
	ROL.W          #$8,D0
	MOVE.B         (A3),D0
	LSL.L          D7,D0
	MOVEQ          #$1,D1
	LSL.W          D7,D1
	SUBQ.W         #$1,D1
	AND.L          D1,D6
	OR.L           D0,D6
L6F0    
	DBRA           D4,L6B2
	CMPA.L         A6,A5
	BCS.S          L68E
	MOVE.W         (SP)+,D0
	BEQ.S          L704
L6FC    
	MOVE.W         (SP)+,D1
	MOVE.B         D1,(A5)+
	SUBQ.B         #$1,D0
	BNE.S          L6FC
L704    
	BRA.S          L70A
L706    
	MOVE.L         D1,$180(SP)
L70A    
	UNRELOC_STACK
	MOVEM.L        (SP)+,D0-D7/A0-A6
	RTS

L714
	MOVE.W         (A0)+,D0
	AND.W          D6,D0
	SUB.W          (A0)+,D0
	BNE.S          L714
	MOVE.B         $3C(A0),D1
	SUB.B          D1,D7
	BGE.S          L726
	BSR.S          L756
L726
	LSR.L          D1,D6
	MOVE.B         $3D(A0),D0
	CMPI.B         #$2,D0
	BLT.S          L748
	SUBQ.B         #$1,D0
	MOVE.B         D0,D1
	MOVE.B         D0,D2
	MOVE.W         $3E(A0),D0
	AND.W          D6,D0
	SUB.B          D1,D7
	BGE.S          L744
	BSR.S          L756
L744
	LSR.L          D1,D6
	BSET           D2,D0
L748
	RTS

L74A
	AND.W          D6,D0
	SUB.B          D1,D7
	BGE.S          L752
	BSR.S          L756
L752
	LSR.L          D1,D6
	RTS

L756
	ADD.B          D1,D7
	LSR.L          D7,D6
	SWAP           D6
	ADDQ.W         #$4,A3
	MOVE.B         -(A3),D6
	ROL.W          #$8,D6
	MOVE.B         -(A3),D6
	SWAP           D6
	SUB.B          D7,D1
	MOVEQ          #$10,D7
	SUB.B          D1,D7
	RTS

;get_longword
;	MOVEQ          #$3,D1
;L770
;	LSL.L          #$8,D0
;	MOVE.B         (A0)+,D0
;	DBRA           D1,L770
;	RTS

L77A
	MOVEQ          #$1F,D0
	MOVEQ          #$5,D1
	BSR            L74A
	SUBQ.W         #$1,D0
	BMI.S          L800
	MOVE.W         D0,D2
	MOVE.W         D0,D3
	LEA            -$10(SP),SP
	MOVEA.L        SP,A1
L78E
	MOVEQ          #$F,D0
	MOVEQ          #$4,D1
	BSR.S          L74A
	MOVE.B         D0,(A1)+
	DBRA           D2,L78E
	MOVEQ          #$1,D0
	ROR.L          #$1,D0
	MOVEQ          #$1,D1
	MOVEQ          #$0,D2
	MOVEM.L        D5-D7,-(SP)
L7A6
	MOVE.W         D3,D4
	LEA            $C(SP),A1
L7AC
	CMP.B          (A1)+,D1
	BNE.S          L7EA
	MOVEQ          #$1,D5
	LSL.W          D1,D5
	SUBQ.W         #$1,D5
	MOVE.W         D5,(A0)+
	MOVE.L         D2,D5
	SWAP           D5
	MOVE.W         D1,D7
	SUBQ.W         #$1,D7
L7C0
	ROXL.W         #$1,D5
	ROXR.W         #$1,D6
	DBRA           D7,L7C0
	MOVEQ          #$10,D5
	SUB.B          D1,D5
	LSR.W          D5,D6
	MOVE.W         D6,(A0)+
	MOVE.B         D1,$3C(A0)
	MOVE.B         D3,D5
	SUB.B          D4,D5
	MOVE.B         D5,$3D(A0)
	MOVEQ          #$1,D6
	SUBQ.B         #$1,D5
	LSL.W          D5,D6
	SUBQ.W         #$1,D6
	MOVE.W         D6,$3E(A0)
	ADD.L          D0,D2
L7EA
	DBRA           D4,L7AC
	LSR.L          #$1,D0
	ADDQ.B         #$1,D1
	CMPI.B         #$11,D1
	BNE.S          L7A6
	MOVEM.L        (SP)+,D5-D7
	LEA            $10(SP),SP
L800
	RTS

RNC2Dec:
	MOVEM.L	D0-D7/A0-A6,-(A7)
	BSR	get_longword		
	MOVEQ	#0,D1			
	CMPI.L	#$524E4302,D0
	BNE	RNC2_0035		
	BSR	get_longword		
	MOVE.L	D0,(A7)			
	LEA	10(A0),A3		
	MOVEA.L	A1,A5			
	LEA	0(A5,D0.L),A6		
	BSR	get_longword		
	LEA	0(A3,D0.L),A4		
	CLR	-(A7)			
	CMPA.L	A4,A5			
	BCC.S	RNC2_0005		
	MOVEQ	#0,D0			
	MOVE.B	-2(A3),D0		
	LEA	0(A6,D0.L),A0		
	CMPA.L	A4,A0			
	BLS.S	RNC2_0005		
	ADDQ	#2,A7			
	MOVE.L	A4,D0			
	BTST	#0,D0			
	BEQ.S	RNC2_0000		
	ADDQ	#1,A4			
	ADDQ	#1,A0			
RNC2_0000:
	MOVE.L	A0,D0			
	BTST	#0,D0			
	BEQ.S	RNC2_0001		
	ADDQ	#1,A0			
RNC2_0001:
	MOVEQ	#0,D0			
RNC2_0002:
	CMPA.L	A0,A6			
	BEQ.S	RNC2_0003		
	MOVE.B	-(A0),D1		
	MOVE	D1,-(A7)		
	ADDQ.B	#1,D0			
	BRA.S	RNC2_0002		
RNC2_0003:
	MOVE	D0,-(A7)		
	ADDA.L	D0,A0			
RNC2_0004:
	LEA	-32(A4),A4		
	MOVEM.L	(A4),D0-D7		
	MOVEM.L	D0-D7,-(A0)		
	CMPA.L	A3,A4			
	BHI.S	RNC2_0004		
	SUBA.L	A4,A3			
	ADDA.L	A0,A3			
RNC2_0005:
	MOVEQ	#-128,D7		
	ADD.B	D7,D7			
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	ADD.B	D7,D7			
	BRA	RNC2_0023		
RNC2_0006:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0010		
RNC2_0007:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0013		
RNC2_0008:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0014		
RNC2_0009:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0015		
RNC2_000A:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0017		
RNC2_000B:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0018		
RNC2_000C:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0019		
RNC2_000D:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_001B		
RNC2_000E:
	MOVEQ	#3,D5			
RNC2_000F:
	ADD.B	D7,D7			
	BEQ.S	RNC2_0006		
RNC2_0010:
	ADDX	D6,D6			
	DBF	D5,RNC2_000F		
	ADDQ	#2,D6			
RNC2_0011:
	MOVE.B	(A3)+,(A5)+		
	MOVE.B	(A3)+,(A5)+		
	MOVE.B	(A3)+,(A5)+		
	MOVE.B	(A3)+,(A5)+		
	DBF	D6,RNC2_0011		
	BRA.S	RNC2_0023		
RNC2_0012:
	ADD.B	D7,D7			
	BEQ.S	RNC2_0007		
RNC2_0013:
	ADDX	D5,D5			
	ADD.B	D7,D7			
	BEQ.S	RNC2_0008		
RNC2_0014:
	BCC.S	RNC2_0016		
	SUBQ	#1,D5			
	ADD.B	D7,D7			
	BEQ.S	RNC2_0009		
RNC2_0015:
	ADDX	D5,D5			
	CMPI.B	#$09,D5			
	BEQ.S	RNC2_000E		
RNC2_0016:
	ADD.B	D7,D7			
	BEQ.S	RNC2_000A		
RNC2_0017:
	BCC.S	RNC2_001D		
	ADD.B	D7,D7			
	BEQ.S	RNC2_000B		
RNC2_0018:
	ADDX	D6,D6			
	ADD.B	D7,D7			
	BEQ.S	RNC2_000C		
RNC2_0019:
	BCS.S	RNC2_0029		
	TST	D6			
	BNE.S	RNC2_001C		
	ADDQ	#1,D6			
RNC2_001A:
	ADD.B	D7,D7			
	BEQ.S	RNC2_000D		
RNC2_001B:
	ADDX	D6,D6			
RNC2_001C:
	ROL	#8,D6			
RNC2_001D:
	MOVE.B	(A3)+,D6		
	MOVEA.L	A5,A0			
	SUBA	D6,A0			
	SUBQ	#1,A0			
	LSR	#1,D5			
	BCC.S	RNC2_001E		
	MOVE.B	(A0)+,(A5)+		
RNC2_001E:
	SUBQ	#1,D5			
	TST	D6			
	BNE.S	RNC2_0020		
	MOVE.B	(A0),D6			
RNC2_001F:
	MOVE.B	D6,(A5)+		
	MOVE.B	D6,(A5)+		
	DBF	D5,RNC2_001F		
	BRA.S	RNC2_0023		
RNC2_0020:
	MOVE.B	(A0)+,(A5)+		
	MOVE.B	(A0)+,(A5)+		
	DBF	D5,RNC2_0020		
	BRA.S	RNC2_0023		
RNC2_0021:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BCS.S	RNC2_0025		
RNC2_0022:
	MOVE.B	(A3)+,(A5)+		
RNC2_0023:
	ADD.B	D7,D7			
	BCS.S	RNC2_0024		
	MOVE.B	(A3)+,(A5)+		
	ADD.B	D7,D7			
	BCC.S	RNC2_0022		
RNC2_0024:
	BEQ.S	RNC2_0021		
RNC2_0025:
	MOVEQ	#2,D5			
	MOVEQ	#0,D6			
	ADD.B	D7,D7			
	BEQ.S	RNC2_002C		
RNC2_0026:
	BCC	RNC2_0012		
	ADD.B	D7,D7			
	BEQ.S	RNC2_002D		
RNC2_0027:
	BCC.S	RNC2_001D		
	ADDQ	#1,D5			
	ADD.B	D7,D7			
	BEQ.S	RNC2_002E		
RNC2_0028:
	BCC.S	RNC2_0016		
	MOVE.B	(A3)+,D5		
	BEQ.S	RNC2_0031		
	ADDQ	#8,D5			
	BRA.S	RNC2_0016		
RNC2_0029:
	ADD.B	D7,D7			
	BEQ.S	RNC2_002F		
RNC2_002A:
	ADDX	D6,D6			
	ORI	#$0004,D6		
	ADD.B	D7,D7			
	BEQ.S	RNC2_0030		
RNC2_002B:
	BCS.S	RNC2_001C		
	BRA.S	RNC2_001A		
RNC2_002C:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0026		
RNC2_002D:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0027		
RNC2_002E:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_0028		
RNC2_002F:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_002A		
RNC2_0030:
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
	BRA.S	RNC2_002B		
RNC2_0031:
	ADD.B	D7,D7			
	BNE.S	RNC2_0032		
	MOVE.B	(A3)+,D7		
	ADDX.B	D7,D7			
RNC2_0032:
	BCS.S	RNC2_0023		
	MOVE	(A7)+,D0		
	BEQ.S	RNC2_0034		
RNC2_0033:
	MOVE	(A7)+,D1		
	MOVE.B	D1,(A5)+		
	SUBQ.B	#1,D0			
	BNE.S	RNC2_0033		
RNC2_0034:
	BRA.S	RNC2_0036		
RNC2_0035:
	MOVE.L	D1,(A7)			
RNC2_0036:
	MOVEM.L	(A7)+,D0-D7/A0-A6
	RTS				
get_longword:
	MOVEQ	#3,D1			
RNC2_0038:
	LSL.L	#8,D0			
	MOVE.B	(A0)+,D0		
	DBF	D1,RNC2_0038		
	RTS				

