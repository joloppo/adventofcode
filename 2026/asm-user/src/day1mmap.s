// Day 1, part 1: multiply the 3 most frequent IDs of the input.
// Target: macOS on Apple Silicon (arm64, Mach-O). libc does the file I/O and printing.

.equ ID_MAX, 1000                   // IDs have 3 digits, so each ID is in 0..999.
.equ TOP_COUNT, 3                   // How many IDs go into the product.

    .section __TEXT,__text
    .globl _main
    .p2align 2

// int main(int argc, char **argv)
//   in:  w0 = argc, x1 = argv
//   out: w0 = exit code (0 = success, 1 = error)
//
// Registers that keep a value across calls (callee-saved, so libc does not change them):
//   x19 = FILE* of the input
//   x20 = address of `counts`
//   x21 = free for you (for example: the product)
//   x22 = free for you (for example: rounds left)
_main:
    // prologue
    // Stack frame, 112 bytes, from low to high address:
    //   sp+0   slot for the variadic argument of fscanf and printf (Apple puts these on the stack)
    //   sp+8   free 8 bytes, for example the int that fscanf writes
    //   sp+16  x29, x30 (frame pointer, return address)
    //   sp+32  x19, x20
    //   sp+48  x21, x22
    //   sp+64  x23, x24
    //   sp+80  x25, x26
    //   sp+96  x27, x28 (x28 is unused; saved to keep the pairs)
    sub     sp, sp, #112
    stp     x29, x30, [sp, #16]
    add     x29, sp, #16
    stp     x19, x20, [sp, #32]
    stp     x21, x22, [sp, #48]
    stp     x23, x24, [sp, #64]
    stp     x25, x26, [sp, #80]
    stp     x27, x28, [sp, #96]

    // arguments: need exactly 1 argument, the path of the input
    cmp     w0, #2
    b.ne    error_usage

    // open the file
    ldr     x0, [x1, #8]                    // argv[1]; each pointer is 8 bytes
    mov     w1, #0                          // 0_RDONLY
    bl      _open                           // _open expects x0 -> pointer, w1 -> mode

    cmn     w0, #1                          // compare with -1
    b.eq    error_open                      // -1 -> cannot open
    mov     w19, w0                         // w19 = file descriptor.
    // your program            kernel (table for your process)          disk
    // w19 = 3   ──────────►   [0] stdin
    //                     [1] stdout
    //                     [2] stderr
    //                     [3] → open file: position, read-only ──► tmp/input_large.txt

    // fstat stuff
    mov     w0, w19
    adrp    x1, stat_buffer@PAGE
    add     x1, x1, stat_buffer@PAGEOFF
    bl      _fstat
    cbnz    w0, error_open  // compare-branch-not-zero. 





    // load countst address
    adrp    x20, counts@PAGE                // step 1: which page?  puts page into upper 52 bits and sets lower 12 bits  to 0
    add     x20, x20, counts@PAGEOFF        // step 2: where on that page? adds 0-4095 number (page max size) - so effectively the lower 12 bits
    // so 2 instructions -> exact address for counts

    
    // run through array once recording max values
    // max values, value -> occurence // min -> max
    mov     w21, #0
    mov     w22, #0

    mov     w23, #0
    mov     w24, #0

    mov     w25, #0
    mov     w26, #0

// fallthrough entrance from _main
lineloop:
    // for each line - parse the number
    // read stuff
    // part 0 - file stream
    mov     x0, x19                         // moves file stream to x0, ready for fscanf
                                            // have to do this every loop because x0 gets overwritten by _fscanf
    // part 1 - load fmt argument address
    adrp    x1, fmt_id@PAGE
    add     x1, x1, fmt_id@PAGEOFF
    // part 2 - the pointer where to write the result of the parsed int
    add     x8, sp, #8 // set x8 to stackpointer+8
    str     x8, [sp]   // write this address to the memory where stack pointer currently points to
    bl      _fscanf    // fscanf will put the result at sp+8 

    cmn     w0, #1 // is fscanf result -1 -> file end
    b.eq    afterloop  // if file end -> goto afterloop

    ldr     w8, [sp, #8]   // 
    ldr     w9, [x20, x8, lsl #2]  // load value at counts with offset - 
                                   // lsl #2 multiplies x8 by 4 - 
                                   // this is because each int is 4 bytes long (full w register)
                                   // and addresses count bytes. so need to x4.
    add     w9, w9, #1 // increment count
    str     w9, [x20, x8, lsl #2]

    cmp     w9, w22
    b.lt    lineloop  // not new max, :continue

    // if biggest, update biggest count & continue
    cmp     w8, w25
    csel    w26, w9, w26, eq
    b.eq    lineloop

    // if middle, set middle = small, then small is set anyway, then bubble
    cmp     w8, w23
    csel    w24, w22, w24, eq
    csel    w23, w21, w23, eq


    // Replace
    mov     w21, w8
    mov     w22, w9

    cmp     w22, w24
    b.lt    lineloop

    // bubble

    // bubble v 21 <-> 23
    mov     w27, w21
    mov     w21, w23
    mov     w23, w27
    // bubble o 22 <-> 24
    mov     w27, w22
    mov     w22, w24
    mov     w24, w27

    cmp     w9, w26
    b.lt    lineloop

    // bubble v 23 <-> 25
    mov     w27, w23
    mov     w23, w25
    mov     w25, w27
    // bubble o 24 <-> 26
    mov     w27, w24
    mov     w24, w26
    mov     w26, w27

    b       lineloop


afterloop:
    mul     w21, w21, w23
    mul     w21, w21, w25
    mov     w8, w21

    // fprint
    // ldr     w8, [sp, #8]
    str     w8, [sp]
    adrp    x0, fmt_debug@PAGE
    add     x0, x0, fmt_debug@PAGEOFF
    bl      _printf

    // end
    mov     w0, #0      // exit code 0
    b       exit

    // errors: x0 = message, then write it to stderr and exit with 1
error_usage:
    adrp    x0, message_usage@PAGE
    add     x0, x0, message_usage@PAGEOFF
    b       fail
error_open:
    adrp    x0, message_open@PAGE
    add     x0, x0, message_open@PAGEOFF
fail:
    adrp    x1, ___stderrp@GOTPAGE          // stderr is in libc, so its address comes from the GOT
    ldr     x1, [x1, ___stderrp@GOTPAGEOFF] // x1 = &stderr
    ldr     x1, [x1]                        // x1 = stderr (a FILE*)
    bl      _fputs
    mov     w0, #1

    // epilogue
exit:
    ldp     x27, x28, [sp, #96]
    ldp     x25, x26, [sp, #80]
    ldp     x23, x24, [sp, #64]
    ldp     x21, x22, [sp, #48]
    ldp     x19, x20, [sp, #32]
    ldp     x29, x30, [sp, #16]
    add     sp, sp, #112
    ret

    .section __TEXT,__cstring
mode_read:       .asciz "r"
message_usage:   .asciz "Usage: day1 <input-file>\n"
message_open:    .asciz "Cannot open the input file. Check the path.\n"
fmt_id:          .asciz "%d"
fmt_debug:       .asciz "%d\n"


// counts[id] = how many lines have this id. 1000 ints of 4 bytes, set to 0 at start.
.zerofill __DATA,__bss,counts,ID_MAX*4,2  /// 2 = alignment. 2 => 2^2 = 4. 4-byte ints.
.zerofill __DATA,__bss,stat_buffer,144,3  /// 3 = alignment. 3 => 2^3 = 8. 8 byte fields.
