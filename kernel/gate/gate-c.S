@ The gate of STAGE C: two kernels of ours in the slot, places A and B, and no kernel of Amazon's that anything rests on. The first 512
@ bytes of the main kernel slot, together with the 64 byte header that slot-c.py puts before it. Entered and left like gate.S, which stays as it is:
@ r0 = 0, r1 = machine number, r2 = tag list, handed on untouched; no stack; caches, translation and interrupts off.
@ The rule, every state and why: GATE.txt, STAGE C. In short: the word says which place is the default. A start that nobody called good
@ is followed by the other place, always, both ways. So a kernel that hangs is never started twice in a row while the other one is whole.
@ The lines marked RULE are taken out one by one by test/gate-c.sh, and its table must then fail.
	.arch armv7-a
	.syntax unified
	.arm
	.equ SLOT,   0x70800000
	.equ A,      SLOT + 0x1000	@ a whole uImage
	.equ CHOICE, SLOT + 0x6F0000	@ one word. "bbbb": place B is the default. Anything else, a torn word too: place A
	.equ B,      SLOT + 0x700000	@ a whole uImage
	.equ DEST,   0x70008000		@ where a kernel is loaded and entered
	.equ WINDOW, 0x7F0000		@ room from there to SLOT, a little less
	.equ LPGR,   0x53FA401C		@ the mark, see gate.S
	.equ CLPCR,  0x53FD4054
	.equ WDOG,   0x53F98000
	.equ ONCE,   0x06200168		@ Linux asks for one start of the other place
	.equ NEXT,   0x00040000		@ ONCE + NEXT: TRYING, the default was started. + 2 NEXT: FAILED, the other one was started
	.equ KEPT,   0x00C40000		@ ONCE + KEPT: the other one was started and is good, stay with it. No bit 31 to 28: GATE.txt, THE WORDS
	@ r7: bit 0 the place wanted (0 the default, 1 the other), bit 1 the default is damaged, bit 2 the other is, bit 3 the register
	@ does not hold, bit 4 the wish stands also when the mark cannot be written
	.global _start
_start:	adr r3, start + 1		@ the rest in the short instructions, to fit into one sector
	bx r3
	.thumb
	.thumb_func
start:	mrc p15, 0, r3, c1, c0, 0
	orr r3, r3, #0x1000		@ instruction cache on: half a second instead of several
	mcr p15, 0, r3, c1, c0, 0
	isb
	ldr r4, =LPGR
	ldr r5, =ONCE
	mov r7, #0			@ no mark, or a word nobody knows: the default
	ldr r6, [r4]
	subs r6, r6, r5
	moveq r7, #1			@ RULE once: the other
	cmp r6, #NEXT
	moveq r7, #0x11			@ RULE trying: the default was started and nobody called it good: the other
	cmp r6, #2*NEXT
	moveq r7, #0x10			@ RULE failed: the other was started and nobody called it good: the default again
	cmp r6, #KEPT
	moveq r7, #0x11			@ RULE kept: the other is good and stays

pick:	and r8, r7, #1
	movs r3, #2
	lsls r3, r3, r8			@ the bit that says that this place is damaged
	tst r7, r3
	beq place
	eor r7, r7, #1			@ RULE damaged: the other place
	and r3, r7, #6
	cmp r3, #6
	beq none
	and r8, r7, #1
place:	ldr r3, =CHOICE
	ldr r3, [r3]
	ldr r6, =0x62626262		@ "bbbb"
	cmp r3, r6
	eoreq r8, r8, #1		@ RULE word: which place is the default
	ldr r12, =A
	cmp r8, #0
	ldrne r12, =B

	ldr r10, [r12, #12]		@ the size in its header
	rev r10, r10
	sub r3, r10, #1
	cmp r3, #WINDOW
	bhs hurt			@ RULE size: what does not fit. An odd one fails by its sum
	add r9, r12, #64
	mov r5, r12
	add r10, r10, r9
	ldr r11, =DEST
	bl copy
	ldr r12, [r5, #24]		@ the checksum in its header
	rev r12, r12
	ldr r3, =64 - DEST
	add r3, r3, r5
	sub r10, r10, r3
	bl check
	bne hurt			@ RULE sum

	tst r7, #8			@ the mark cannot be written, this is what is left
	bne go
	ldr r6, =ONCE + NEXT		@ TRYING
	tst r7, #1
	addne r6, r6, #NEXT		@ RULE mark: FAILED
	str r6, [r4]			@ it must be there before the kernel is
	mov r9, #0x10000		@ the clock chip takes a moment to show it
1:	ldr r3, [r4]
	cmp r3, r6
	beq go
	subs r9, r9, #1
	bne 1b
	orr r7, r7, #8
	tst r7, #0x10
	bne go				@ RULE stands: a wish that came from a failed start, or from a good one, stands
	eor r7, r7, #1			@ RULE holds: never a first start of a kernel that could not be left again: the other
	b pick

hurt:	and r8, r7, #1
	movs r3, #2
	lsls r3, r3, r8
	orr r7, r7, r3
	b pick

none:	bl dog				@ no whole kernel: the chip reads the slot again after 90 s, the processor rests until then
	ldr r4, =CLPCR
	ldr r3, [r4]
	bic r3, r3, #3			@ at rest only the processor stops, not the clocks: the watchdog must run
	str r3, [r4]
3:	dsb
	wfi
	b 3b

go:
	bl dog				@ RULE dog: every kernel, the older one too
	dsb
	mov r3, #0
	mcr p15, 0, r3, c7, c5, 0	@ instruction cache emptied and off, as u-boot left it
	mrc p15, 0, r3, c1, c0, 0
	bic r3, r3, #0x1000
	mcr p15, 0, r3, c1, c0, 0
	dsb
	isb
	ldr pc, =DEST

copy:	ldmia r9!, {r3, r6, r8, r12}	@ from r9 up to r10 to r11, up to 12 bytes more
	stmia r11!, {r3, r6, r8, r12}
	cmp r9, r10
	blo copy
	bx lr

check:	ldr r9, =DEST			@ CRC32 of what lies from DEST to r10, equal: the one in r12
	ldr r6, =0xEDB88320
	mvn r8, #0
4:	ldr r3, [r9], #4
	eor r8, r8, r3
	mov r3, #32
5:	lsrs r8, r8, #1
	eorcs r8, r8, r6
	subs r3, r3, #1
	bne 5b
	cmp r9, r10
	blo 4b
	mvn r8, r8
	cmp r8, r12
	bx lr

dog:	ldr r4, =WDOG			@ 90 s. As Amazon's driver does it, but with bit 3 (WDT) clear: that bit would also pull the pin to the
	movw r3, #0xB573		@ power chip, which means OFF until the kernel has told it otherwise. The driver sets it later
	strh r3, [r4]
	adds r3, r3, #4
	strh r3, [r4]
	movw r3, #0x5555
	strh r3, [r4, #2]
	mvns r3, r3			@ 0xAAAA
	strh r3, [r4, #2]
	bx lr
	.ltorg
