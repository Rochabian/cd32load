cd32load - patch notes
======================

Newest first. Tested on real CD32s along the way, with and without a
TF330, on our own CD32 conversions.


2.24
----
PRELOADALL finally works on a stock CD32.

Until now PRELOADALL only looked for fast memory, so on a CD32 without
an accelerator it did nothing at all and the game went on reading the
disc. Now, when there is no fast memory, the game files go into the
free chip memory above the game (where PRELOAD1-7 already go).

When everything fits, the game never touches the disc again after it
has started: no pause while a level loads, and the CD music is never
cut by a data read. When it doesn't fit, nothing changes, the game
reads from the CD like before.

Small games made of separate files gain the most. Games on big disk
images (Disk.1, Disk.2...) usually won't fit in 2 MB of chip memory.
With PRELOADALL there are no data reads in game, so you don't need
the CDDA resume mode (D1=2) or CACHELBAALL.

Checked on a real CD32 with Hybris (whole game in chip memory), Alien
Breed: Tower Assault and Alien 3.


2.11 to 2.23
------------
Most of this came from putting videos inside games (Apidya, SWIV,
Alien Breed TA) and from games that ran too slowly on a stock CD32.

New
- Stream reading for CD-slaves ('STRM' through _reserved, D1 = 1 on,
  0 off): the drive keeps going between two reads, so a file read
  piece by piece (an in-game video) doesn't seek again every time.
  The position in the file is remembered, and the drive restarts by
  itself after a pause.
- 'STRM' 2: reads that never wait for the drive. 'SGOT' tells what
  has arrived so far, 'DRVS' the state of the drive (stopped, seeking,
  streaming). A video player can keep decoding while the drive works.
- 'FAST': a fast memory block kept at startup for a video player
  (4 MB when 8 MB are free in one piece, else 1 MB). D2 returns the
  CPU flags, so a CD-slave can pick a faster video on a 68030.
- The CD LED lights up while a CD audio track plays.
- Startup message "LBA cache: n files" (or "not built").

Fixes
- resload_SetCPU now behaves like WHDLoad and turns the instruction
  cache on when the slave asks for it. Before, it could only turn it
  off, and some games crawled on a stock CD32 (Apidya: sprites
  vanishing at the top of the screen). Without CPUCACHE the caches
  are still off at boot, for games with self-modifying code.
- CACHELBAALL did nothing on a stock CD32: its startup buffer wanted
  fast memory. Same problem with the directory cache. Both fixed.
- Startup no longer hangs when a boot picture (PicBoot...) is still on
  screen. The wait is limited to 2 seconds.
- CDDA resume (D1=2): if the saved position was at the very end of
  the track, it retried forever in silence. The track now restarts
  from the beginning.
- Stream mode: a read right after the drive restarted could go past
  the end of the asked block.

Known issue
- PRELOAD and CACHELBAALL together crash ("Crazy memory copy") the
  first time the preloaded file is read. Use one or the other.


2.1
---
Brought up to WHDLoad 20.0 (build 7051). It passes the official
WHDLoad QA suite (139/139), our own test slave (26/26) and LoadKick.

New
- resload_ReadJoyPort: CD32 pads and joysticks, ports 0 to 3. Apidya
  v2.06 crashed without it.
- resload_VSNPrintF (complete), resload_Delta (WDelta file patches).
- resload_ListFiles, Examine and ExNext, through a directory cache
  built at startup.
- resload_Control with the v20 tags.
- resload_Patch / PatchSeg: every v20 command, PL_A included.
- resload_LoadKick at runtime, for old slaves with Kickstart
  emulation.
- CrunchMania and old RNC1 decrunching; TPWM and IMP fixed, in place
  too.
- SaveFile and DeleteFile return a clean "write-protected" error
  instead of crashing.
- New tooltypes: MEMCONFIG, ADDCHIPMEM, ADDEXPMEM, ADAPTIVEDELAY=OFF.

Fixes
- The adaptive delay overwrote the read size: files were read wrong.
- Slave relocations were never applied (only fully PC-relative slaves
  worked).
- The CD buffer could overlap cd32load itself with big slaves.
- A phantom interrupt after every CD read.
- Keyboard table (KEYTRANS) too small and never filled.
- Division by zero and privileged instruction exceptions handled
  properly.
- Abort shows the slave's message and knows the recent error codes.
- The IMP, TPWM and old RNC1 decrunchers wrote past their
  destination.


2.0
---
Our own branch of cd32load, made with Rochabian while converting
Leander, Xenon 2, Gods and friends.

- One engine instead of two: PRELOADALL used to be a second full copy
  of the loader. The binary lost about a third of its size.
- CD audio through Akiko's DMA.
- CDDA resume (_cdplay with D1=2): a track cut by a data read goes on
  where it stopped instead of starting over.
- New CD-slave commands through the _reserved slot: 'CNFP' (is the
  track really playing yet?), 'MUTE' and 'UNMT'.
- CACHELBAALL: every file's position on the disc is found once at
  startup, so even the first access to a file is quick.
- Lots of small fixes found on real games.

Rochabian tested it on a real CD32, normal mode and PRELOADALL, before
release.

Mister_Grave & Rochabian
