// Minimal ARMv6 crt1 entry stub matching iPhone OS 3.1.3 (argc, argv, envp, apple)
    .text
    .align 2
    .arm
    .globl _start
_start:
    ldr     r0, [sp]
    add     r1, sp, #4
    add     r4, r0, #1
    add     r2, r1, r4, lsl #2
    bic     sp, sp, #7
    mov     r3, r2
1:
    ldr     r4, [r3], #4
    cmp     r4, #0
    bne     1b
    bl      _main
    b       _exit
