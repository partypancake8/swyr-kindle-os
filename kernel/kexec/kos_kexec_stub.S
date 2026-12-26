/* Runs from a page of its own, at its physical address, when the old kernel is over.
 * Turns the MMU and caches off, copies the new kernel into place, jumps to it the way
 * u-boot does: r0 = 0, r1 = machine number, r2 = address of the boot parameters.
 * Uses no stack and nothing outside its page and the page lists. */
	.arm
	.align	5
	.globl	kk_stub
kk_stub:
	adr	r12, kk_params
	ldmia	r12, {r0-r3}			@ list, machine, parameters, entry
	mrc	p15, 0, r4, c1, c0, 0
	bic	r4, r4, #0x1800			@ I, Z
	bic	r4, r4, #0x0007			@ MMU, alignment, D
	mcr	p15, 0, r4, c1, c0, 0
	isb
	mov	r5, #0
	mcr	p15, 0, r5, c8, c7, 0		@ no old translations
	mcr	p15, 0, r5, c7, c5, 0		@ no old instructions
	mcr	p15, 0, r5, c7, c5, 6		@ no old branch targets
	dsb
	isb
1:	ldmia	r0!, {r4, r5}			@ pairs: destination, source
	cmn	r4, #1				@ destination -1: source is the next list page
	moveq	r0, r5
	beq	1b
	orrs	r6, r4, r5			@ 0, 0: end
	beq	3f
	add	r6, r4, #4096
2:	ldmia	r5!, {r7-r10}
	stmia	r4!, {r7-r10}
	cmp	r4, r6
	bne	2b
	b	1b
3:	dsb
	mcr	p15, 0, r6, c7, c5, 0
	mcr	p15, 0, r6, c7, c5, 6
	dsb
	isb
	mov	r0, #0
	mov	pc, r3
	.align	2
	.globl	kk_params
kk_params:
	.space	16
	.globl	kk_stub_end
kk_stub_end:
