        /* Replacement paravirt Sony driver stubs
         *
         * This is the Basilisk "sony_driver" from the binary code in rom_patches.cpp,
         * except instead of using custom opcodes this driver stores magic values
         * to a magic address.
         *
         * The original code:   Basilisk II (C) Christian Bauer
         * Extensions:          Copyright 2024 Matt Evans
         *
         * GPLv2
         */

#define SONY_REF_NUM            -5
#define SONY_STATUS_SIZE        30

        .org 0
        .globl _start
_start:
        .globl header
header:
        .word 0x6f00            /* flags (dNeedTime|dNeedLock|dStatEnable|dCtlEnable|dWritEnable|dReadEnable) */
        .word 6                 /* ticks between actions (~0.1 sec, enables accRun) */
        .word 0                 /* desk accessory event mask */
        .word 0                 /* menu ID */
        .word open
        .word prime
        .word control
        .word status
        .word close
name:
        .byte 5
        .ascii ".Sony"

open:
        /* Open() — allocate status blocks and register up to 2 drives */

        /* --- Drive 0 --- */
        /* Allocate drive 0 status block (SONY_STATUS_SIZE bytes): */
        movem.l %a0-%a1, -(%sp)
        moveq   #SONY_STATUS_SIZE, %d0
        .word   0xa71e                          /* NewPtrSysClear; a0 = ptr */
        move.l  %a0, %a2                        /* a2 = status0 */
        movem.l (%sp)+, %a0-%a1
        tst.l   %a2
        beq     2f                              /* alloc failed */

        move.l  (faulting_address), %a3
        move.b  #0, (%a3)                       /* PV fault: SonyOpenDrive(drive=0) */

        /* AddDrive for internal drive 1: */
        movem.l %a0-%a1, -(%sp)
        move.l  #(0x00010000 + (0xffff & SONY_REF_NUM)), %d0
        move.l  %a2, %a0
        add.l   #6, %a0
        .word   0xa04e                          /* AddDrive(drive=1, refNum=-5) */
        movem.l (%sp)+, %a0-%a1

        /* --- Drive 1 --- */
        /* Allocate drive 1 status block: */
        movem.l %a0-%a1, -(%sp)
        moveq   #SONY_STATUS_SIZE, %d0
        .word   0xa71e                          /* NewPtrSysClear; a0 = ptr */
        move.l  %a0, %a2                        /* a2 = status1 */
        movem.l (%sp)+, %a0-%a1
        tst.l   %a2
        beq     1f                              /* alloc failed — skip drive 1 */

        move.l  (faulting_address), %a3
        move.b  #4, (%a3)                       /* PV fault: SonyOpenDrive(drive=1); d0 = result */
        tst.w   %d0                             /* non-zero = no disc for drive 1 */
        bne.b   1f                              /* skip AddDrive if no disc */

        /* AddDrive for external drive 2: */
        movem.l %a0-%a1, -(%sp)
        move.l  #(0x00020000 + (0xffff & SONY_REF_NUM)), %d0
        move.l  %a2, %a0
        add.l   #6, %a0
        .word   0xa04e                          /* AddDrive(drive=2, refNum=-5) */
        movem.l (%sp)+, %a0-%a1

1:      clr.l   %d0                             /* noErr */
        rts
2:      moveq   #-23, %d0                       /* memFullErr */
        rts

prime:
        /* Prime() */
        move.l  (faulting_address), %a2
        move.b  #1, (%a2)                       /* Prime: op 1 */
        bra.b   IOReturn

control:
        /* Control() — intercept accRun before generic dispatch */
        cmp.w   #65, 0x1a(%a0)                  /* csCode == accRun? */
        beq.b   control_accrun
        move.l  (faulting_address), %a2
        move.b  #2, (%a2)                       /* Control: op 2 */
        cmp.w   #1, 0x1a(%a0)
        bne.b   IOReturn
        rts

control_accrun:
        /* Post diskEvt for each drive awaiting mount.
         * PV op 5 returns the next Mac drive number (1-based) needing
         * PostEvent, or 0 when all done.  _PostEvent(diskEvt=7, driveNum)
         * signals the Finder to mount the inserted disc.
         * Registers D0-D2 / A0-A1 may be trashed by _PostEvent;
         * A0 (IOParam) is preserved by Mac toolbox convention. */
1:      move.l  (faulting_address), %a2
        move.b  #5, (%a2)                       /* PV op 5 → D0 = driveNum or 0 */
        tst.w   %d0
        beq.b   2f                              /* 0 = no more pending */
        move.l  %d0, %d1                        /* d1.l = driveNum (diskEvt message) */
        move.w  #7, %d0                         /* d0.w = diskEvt */
        .word   0xa02f                          /* _PostEvent */
        bra.b   1b
2:      moveq   #0, %d0                         /* noErr */
        bra     IOReturn

status:
        /* Status() */
        move.l  (faulting_address), %a2
        move.b  #3, (%a2)                       /* Status: op 3 */
        /* Fall through */

IOReturn:
        /* IOReturn */
        move.w  6(%a0),%d1                      /* IO trap? */
        btst    #9,%d1                          /* Test queue bit */
        beq.b   1f
        tst.w   %d0                             /* Not queued; test async result */
        ble.b   2f
        clr.w   %d0                             /* In progress */
2:      move.w  %d0, 0x10(%a0)                  /* ImmedRTS */
        rts
1:      tst.w   %d0                             /* Queued */
        ble.b   3f
        clr.w   %d0
        rts
3:      move.l  0x8fc,-(%sp)                    /* IODone vector */
        rts

close:
        /* Close() */
        moveq   #-24, %d0                       /* closErr */
        rts

        .balign 4
faulting_address:
        .long   0
