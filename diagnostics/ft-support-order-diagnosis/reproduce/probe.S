.text
.global fixed_loop
.type fixed_loop, %function
fixed_loop:
    mov x1,x0
    mov x0,#0
1:
    add x0,x0,#1
    subs x1,x1,#1
    b.ne 1b
    ret
.size fixed_loop,.-fixed_loop
.section .note.GNU-stack,"",%progbits
