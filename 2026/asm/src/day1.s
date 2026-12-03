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
//   x21 = product of the IDs found so far
//   x22 = rounds left in the top-3 search
_main:
    // prologue
    // Stack frame, 64 bytes, from low to high address:
    //   sp+0   slot for the variadic argument of fscanf and printf (Apple puts these on the stack)
    //   sp+8   id: the int that fscanf writes
    //   sp+16  x29, x30 (frame pointer, return address)
    //   sp+32  x19, x20
    //   sp+48  x21, x22
    sub     sp, sp, #64
    stp     x29, x30, [sp, #16]
    add     x29, sp, #16
    stp     x19, x20, [sp, #32]
    stp     x21, x22, [sp, #48]

    // arguments: need exactly 1 argument, the path of the input
    cmp     w0, #2
    b.ne    error_usage

    // open: x19 = fopen(argv[1], "r")
    ldr     x0, [x1, #8]                    // argv[1]; each pointer is 8 bytes
    adrp    x1, mode_read@PAGE              // adrp + add = load the address of a label
    add     x1, x1, mode_read@PAGEOFF
    bl      _fopen
    cbz     x0, error_open                  // fopen gives NULL on failure
    mov     x19, x0

    adrp    x20, counts@PAGE
    add     x20, x20, counts@PAGEOFF

    // count: for each line, counts[id] += 1
read_loop:
    mov     x0, x19                         // arg 1: FILE*
    adrp    x1, format_id@PAGE              // arg 2: "%d"
    add     x1, x1, format_id@PAGEOFF
    add     x8, sp, #8                      // x8 = &id
    str     x8, [sp]                        // arg 3 (variadic): goes on the stack, not in x2
    bl      _fscanf                         // gives the count of values read, or -1 at end of file
    cmn     w0, #1                          // cmn = compare with -1
    b.eq    read_done
    cmp     w0, #1
    b.ne    error_id                        // 0 = the line is not a number

    ldr     w8, [sp, #8]                    // w8 = id
    cmp     w8, #ID_MAX
    b.hs    error_id                        // unsigned >=, so it also refuses a negative id
    ldr     w9, [x20, x8, lsl #2]           // w9 = counts[id]; lsl #2 = id * 4 bytes
    add     w9, w9, #1
    str     w9, [x20, x8, lsl #2]
    b       read_loop

read_done:
    mov     x0, x19
    bl      _fclose

    // top 3: 3 rounds. Each round scans all 1000 counts for the highest one,
    // multiplies the product by its ID, then sets that count to 0. The next round
    // then cannot pick the same ID again, so it finds the next highest.
    //
    // Example with this input (ID: count): 503: 7, 410: 6, 373: 6, others <= 5.
    //   round 1: best = 503 (7) → product = 1 * 503      = 503       → counts[503] = 0
    //   round 2: best = 373 (6) → product = 503 * 373    = 187619    → counts[373] = 0
    //   round 3: best = 410 (6) → product = 187619 * 410 = 76923790  → counts[410] = 0
    //   (373 comes before 410: same count, and the scan keeps the lower ID on a tie.)
    //
    // x21 and x22 are callee-saved, so they survive the printf call below.
    // x9–x12 are scratch: the scan calls no function, so nothing can change them.
    mov     x21, #1                         // product: starts at 1, the neutral value for *
    mov     x22, #TOP_COUNT                 // rounds left: 3, 2, 1
pick_loop:
    mov     x9, #0                          // best count so far in this round
    mov     x10, #0                         // id of the best count
    mov     x11, #0                         // id being checked: 0, 1, ..., 999
scan_loop:
    ldr     w12, [x20, x11, lsl #2]         // w12 = counts[x11]
    cmp     w12, w9
    b.ls    scan_next                       // not higher: keep the old best (a tie keeps the lower ID)
    mov     x9, x12                         // new best count (ldr w12 cleared the upper half of x12)
    mov     x10, x11                        // and its id
scan_next:
    add     x11, x11, #1
    cmp     x11, #ID_MAX
    b.lo    scan_loop                       // x11 < 1000: check the next id

    // After the scan: x10 = the id with the highest count, x9 = that count.
    cbz     x9, error_too_few               // best count 0: fewer than 3 different IDs
    str     wzr, [x20, x10, lsl #2]         // counts[best] = 0, so the next round finds the next ID
    mul     x21, x21, x10                   // product = product * id (64-bit, no overflow: 999^3 < 2^30)
    subs    x22, x22, #1                    // subs sets the flags, so b.ne can test for 0
    b.ne    pick_loop                       // rounds left: scan again

    // print: printf("%llu\n", product)
    adrp    x0, format_answer@PAGE
    add     x0, x0, format_answer@PAGEOFF
    str     x21, [sp]                       // variadic argument on the stack
    bl      _printf
    mov     w0, #0
    b       exit

    // errors: x0 = message, then write it to stderr and exit with 1
error_usage:
    adrp    x0, message_usage@PAGE
    add     x0, x0, message_usage@PAGEOFF
    b       fail
error_open:
    adrp    x0, message_open@PAGE
    add     x0, x0, message_open@PAGEOFF
    b       fail
error_id:
    adrp    x0, message_id@PAGE
    add     x0, x0, message_id@PAGEOFF
    b       fail
error_too_few:
    adrp    x0, message_too_few@PAGE
    add     x0, x0, message_too_few@PAGEOFF
fail:
    adrp    x1, ___stderrp@GOTPAGE          // stderr is in libc, so its address comes from the GOT
    ldr     x1, [x1, ___stderrp@GOTPAGEOFF] // x1 = &stderr
    ldr     x1, [x1]                        // x1 = stderr (a FILE*)
    bl      _fputs
    mov     w0, #1

    // epilogue
exit:
    ldp     x21, x22, [sp, #48]
    ldp     x19, x20, [sp, #32]
    ldp     x29, x30, [sp, #16]
    add     sp, sp, #64
    ret

    .section __TEXT,__cstring
mode_read:       .asciz "r"
format_id:       .asciz "%d"
format_answer:   .asciz "%llu\n"
message_usage:   .asciz "Usage: day1 <input-file>\n"
message_open:    .asciz "Cannot open the input file. Check the path.\n"
message_id:      .asciz "Each line must be a number from 0 to 999.\n"
message_too_few: .asciz "The input must have at least 3 different IDs.\n"

// counts[id] = how many lines have this id. 1000 ints of 4 bytes, set to 0 at start.
.zerofill __DATA,__bss,counts,ID_MAX*4,2
