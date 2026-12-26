@ The gate: the first 512 bytes of the main kernel slot, together with the 64 byte header that slot.py puts before it.
@ u-boot has read all 14 MB of the slot to 0x70800000, copied these bytes to 0x72000000 and jumped here as if to a kernel:
@ r0 = 0, r1 = machine number, r2 = tag list; caches and translation off, interrupts off. No stack is used, r0 to r2 are
@ handed on untouched. Which kernel is started when, and what every mark means: GATE.txt.
	.arch armv7-a
	.syntax unified
	.arm
	.equ SLOT,   0x70800000
	.equ AFIRST, SLOT + 0x4A0000	@ copy of the first 512 bytes of Amazon's kernel, which this gate replaces
	.equ CHOICE, SLOT + 0x4F0000	@ one word. "ours": our kernel is the default. Anything else: Amazon's
	.equ OURS,   SLOT + 0x500000	@ our uImage, whole
	.equ DEST,   0x70008000		@ where both kernels are loaded and entered
	.equ WINDOW, 0x7F0000		@ room from there to SLOT, a little less
	.equ LPGR,   0x53FA401C		@ the mark: a register of the clock chip, powered as long as there is a battery
	.equ CLPCR,  0x53FD4054
	.equ WDOG,   0x53F98000
	.equ ONCE,   0x06200168		@ + NEXT: TRYING, + 2 NEXT: FAILED, + 3 NEXT: DAMAGED. Bits 31 to 28 are the chip's own
	.equ NEXT,   0x00040000		@ start-up program's and must stay 0. Why these words: GATE.txt, THE WORDS
	@ AMAZON_SIZE and AMAZON_CRC come from the header of Amazon's kernel, see build.sh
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
	mov r7, #0			@ 1: our kernel is damaged, 2: Amazon's is
	ldr r6, [r4]
	cmp r6, r5
	beq ours
	add r3, r5, #NEXT
	cmp r6, r3
	addeq r6, r5, #2*NEXT		@ TRYING and here again: that start did not prove good
	streq r6, [r4]
	beq amazon
	add r3, r5, #2*NEXT
	cmp r6, r3			@ FAILED stays until a running system takes it away
	beq amazon
	ldr r3, =CHOICE
	ldr r3, [r3]
	ldr r6, =0x7372756F		@ "ours"
	cmp r3, r6
	beq ours

amazon:	ldr r11, =DEST
	ldr r9, =AFIRST + 64
	add r10, r9, #448
	bl copy
	ldr r9, =SLOT + 512
	ldr r10, =SLOT + 64 + AMAZON_SIZE
	bl copy
	ldr r12, =AMAZON_CRC
	ldr r10, =DEST + AMAZON_SIZE
	bl check
	beq go
	orr r7, r7, #2
	tst r7, #1
	bne none			@ else our kernel is all there is

ours:	ldr r9, =OURS
	ldr r10, [r9, #12]		@ the size in its header
	rev r10, r10
	sub r3, r10, #1
	cmp r3, #WINDOW
	bhs hurt
	tst r10, #3
	bne hurt
	add r9, r9, #64
	add r10, r10, r9
	ldr r11, =DEST
	bl copy
	ldr r9, =OURS
	ldr r12, [r9, #24]		@ the checksum in its header
	rev r12, r12
	ldr r3, =OURS + 64 - DEST
	sub r10, r10, r3
	bl check
	bne hurt
	add r6, r5, #NEXT		@ TRYING, and it must be there before our kernel is
	str r6, [r4]
	mov r9, #0x10000		@ the clock chip takes a moment to show it
1:	ldr r3, [r4]
	cmp r3, r6
	beq 2f
	subs r9, r9, #1
	bne 1b
	tst r7, #2			@ it does not hold: never ours, but for want of another
	beq amazon
2:	bl dog
go:	dsb
	mov r3, #0
	mcr p15, 0, r3, c7, c5, 0	@ instruction cache emptied and off, as u-boot left it
	mrc p15, 0, r3, c1, c0, 0
	bic r3, r3, #0x1000
	mcr p15, 0, r3, c1, c0, 0
	dsb
	isb
	ldr pc, =DEST

hurt:	add r6, r5, #3*NEXT		@ DAMAGED
	str r6, [r4]
	orr r7, r7, #1
	tst r7, #2
	beq amazon
none:	bl dog				@ no whole kernel: the chip reads the slot again after 90 s, the processor rests until then
	ldr r4, =CLPCR
	ldr r3, [r4]
	bic r3, r3, #3			@ at rest only the processor stops, not the clocks: the watchdog must run
	str r3, [r4]
3:	dsb
	wfi
	b 3b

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
