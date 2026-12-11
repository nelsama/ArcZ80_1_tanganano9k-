; crt0 del menu: ROM de 8 KB en 0x0000, RAM de trabajo en 0x8800-0x8FEF
        .module crt0
        .globl  _main
        .area   _HEADER (ABS)
        .org    0x0000
reset:
        di
        ld      sp, #0x8FF0
        ; borra la RAM de trabajo (puede traer datos del juego anterior)
        ld      hl, #0x8800
        ld      de, #0x8801
        ld      bc, #0x07DF
        ld      (hl), #0
        ldir
        call    _main
halt_loop:
        jr      halt_loop
        .org    0x0038
        reti
        .org    0x0066
        retn
        .org    0x0100
        .area   _CODE
        .area   _HOME
        .area   _CONST
        .area   _INITIALIZER
        .area   _GSINIT
        .area   _GSFINAL
        .area   _DATA
        .area   _INITIALIZED
        .area   _BSEG
        .area   _BSS
        .area   _HEAP
