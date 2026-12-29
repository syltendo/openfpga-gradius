/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

(c) LMN-san, OScherler, Raki 2020–2026.
// SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
// JTCORES project edits: 2026-11-08.

The authors do not endorse or participate in illegal distribution
of copyrighted material. This work can be used with legally
obtained ROM dumps of games or with homebrew software for
the arcade platform.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

//================================================================================
//  Nemesis Top-Level Module
//================================================================================

`default_nettype none

module jtnemsis_game(
	`include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

// Download map (byte offsets in the .rom file):
//   Nemesis: main 256kB @0, audio 16kB @0x40000, wave PROMs @0x44000
//            (total 0x44200) -- unchanged, existing .rom files valid.
//   JP Gradius: BIOS 64kB @0, maindata[0:192kB] @0x10000,
//            audio 8kB @0x40000, maindata[192kB:256kB] @0x42000,
//            wave PROMs @0x52000 (total 0x52200).
// JTFRAME_PROM_START moved to 0x52000 so the JP maindata tail can
// live in SDRAM bank 1 past the audio ROM; the Nemesis PROM bytes
// at 0x44000 now land in bank 1 too. Board detection and wave PROM
// loading (JP capture via prom_we, Nemesis copy back over the tail
// bus) live in jtnemsis_prom_dl: the memgen game interface has no
// ioctl_rom/ioctl_wr/ioctl_dout ports outside the debug-only
// JTFRAME_IOCTL_RD, so the raw download stream is not visible here.

// ---------------------------------------------------------------------------
// Interconnection Signals
// ---------------------------------------------------------------------------

wire        cen_9, pxl_cenb, clk6, cen_3p5, cen_1p7, audio_div_cen;
wire [  3:0] wav1_data, wav2_data;
wire [  7:0] wav1_vol_data, wav2_vol_data;
wire [ 7:0] wav1_addr, wav1_vol_addr, wav2_addr, wav2_vol_addr;
wire [ 7:0] wav1_wr_addr, wav2_wr_addr;
wire        wav1_we, wav2_we;
wire [ 3:0] wav_wr_data;
wire        jp_mode;
wire        dl_start;
wire [16:1] main_tail_addr;
wire        main_tail_cs;
wire [18:1] req_main_addr;
wire        req_main_cs;
wire [13:0] snd_sram_addr;
wire [ 7:0] snd_sram_din, snd_sram_q;
wire        snd_sram_we;

wire        hflip, vflip;
wire        paused;          // button pause (R) from jtnemsis_main
wire        snd_window;      // Konami success sound window (pause exception)
// Button pause mutes and gates the sound, except during the
// Konami Code success-sound window: the power-up activation
// sound must be heard immediately in pause to confirm the
// entry, while the game image stays frozen and dimmed.
wire        snd_mute = paused & ~snd_window;
wire [ 9:0] ay7e_raw, ay8e_raw;
wire [ 7:0] wav1_raw, wav2_raw;
// Button pause: sound clocks gated (music held) and outputs muted.
assign ay7e = snd_mute ? 10'd0 : ay7e_raw;
assign ay8e = snd_mute ? 10'd0 : ay8e_raw;
assign wav1 = snd_mute ?  8'd0 : wav1_raw;
assign wav2 = snd_mute ?  8'd0 : wav2_raw;
wire        inter_non, resolution_288_256;
wire        chacs_n, objram_n, vcs2, vcs1, vzcs;
wire        h1_n, h2, v256, vblank;

wire [15:1] video_addr;
wire [ 7:0] sound_db;
wire [15:0] video_din, video_dout;
wire        lds_n, uds_n, rw_n, sound_on_n, data_n;
wire        snd_halt_req, snd_busak_n;

wire [ 4:0] red5, green5, blue5;
wire        preLHBL, preLVBL;
wire [ 1:0] color_source;
reg  [ 1:0] color_source_rgb;
wire [ 7:0] st_main, st_sound, status_data;
wire        rc33_en, rc47_en;

assign dip_flip = 0;
assign main_cs    = req_main_cs & (~uds_n | ~lds_n);
assign main_addr  = req_main_addr;
assign status_data = debug_bus[7:6] == 2'd0 ? st_main  :
                     debug_bus[7:6] == 2'd1 ? st_sound : 8'd0;
assign debug_view  = status_data;
assign preLVBL     = ~vblank;
assign ay7e_rcen = { ~rc33_en & rc47_en,
                     rc33_en & ~rc47_en,
                     rc33_en & rc47_en };
assign ay8e_rcen = rc47_en;
assign wav1_rcen = rc47_en;
assign wav2_rcen = rc47_en;

`ifdef JTFRAME_STATUS
assign st_dout = status_data;
`endif

always @(posedge clk or posedge rst) begin
	if( rst ) color_source_rgb <= 2'd0;
	else if( pxl_cen ) color_source_rgb <= color_source;
end

// JP board reset sequencing: stretch the internal reset and clear
// the sound shared RAM in JP mode so a warm reset (DIP/setting
// change) boots like a cold launch, and hold the JP cold launch
// until PocketOS has written the first composed Core Settings
// word so the loading countdown runs once, with sound.
// See jtnemsis_jp_reset.v.
wire        rst_int;
wire        sram_clr;
wire [13:0] sram_clr_addr;

// ---------------------------------------------------------------------------
// Quality-of-life settings live on the STATUS word (interact
// 0xFB000000), not the DIP word, since 2026-12-29 (Syl: align
// with Salamander/Toaplan). PocketOS rewrites the interact
// registers on any Core Settings change and the shell pulses a
// reset whenever the DIP word changes (jtframe_pocket_cfg
// dipsw_rst, no bit exclusion); Start Stage/Loop are not even
// persistent, so their UI value falls back to 1/1 when the menu
// reopens and a DIP-carried QoL field rebooted the game even
// when only Weapon Assist or Hitbox was touched (Salamander
// hardware lesson, same day). The DIP word now carries only the
// authentic switches (Coinage, Difficulty, Lives, Bonus Life,
// Demo Sounds, Service Mode), with disjoint preset masks, so a
// PocketOS rewrite leaves it bit-identical. The QoL fields keep
// their exact bit positions, values, masks, option order and
// defaults -- only the interact address moves 0xFA -> 0xFB --
// and saved choices are option indices by id, so no Settings
// migration is needed. Uncovered DIP bits (17, 19-29) compose
// to 1, their old idle state.
// All QoL fields are active-low except Start Loop, and the
// status register powers on at zero, so every decode carries a
// status != 0 guard: pre-write reads Stage 1, Loop 1, 2P
// Shared, Weapon Assist Off, Hitbox Normal, Fast Off and
// Konami Code Off. The composed status word can never be zero
// (the Start Stage field is 111..001), so the guard releases
// permanently at the first PocketOS write, where the Konami
// Code default (On, bit 26 low) then applies.
wire        qol_written    = status != 32'd0;
wire [ 2:0] start_stage_sel = qol_written ? ~status[22:20] : 3'd0; // 0 = stage 1 .. 6 = stage 7
wire [ 1:0] start_loop_sel  = status[25:24]; // 0 = loop 1 (also pre-write)
wire        dual_2p         = qol_written & ~status[17]; // 2P Controls Dual
wire        fast_on         = qol_written & ~status[23]; // Fast Mode On
wire        konami_on       = qol_written & ~status[26]; // Konami Code On
wire        small_on        = qol_written & ~status[27]; // Hitbox Small
wire        inv_on          = qol_written & ~status[28]; // Hitbox Invincible
wire        turbo_shot_on   = qol_written & ~status[19]; // Weapon Assist Shot
wire        turbo_missile_on = qol_written & ~status[29]; // Weapon Assist Missile
// DIP3 byte bits the game reads for the 2P Controls cabinet
// switch (bit 17) and the old Weapon Assist Shot bit (19),
// preserved exactly as the game saw them on the DIP word.
wire [ 1:0] dip3_qol = { qol_written ? status[19] : 1'b1,
                         qol_written ? status[17] : 1'b1 };

// Start Stage, Start Loop and 2P Controls define how the next
// game starts, so changing them reboots to attract (Syl,
// 2026-12-29, like Salamander Stage/Loop/Player 1 is and
// Toaplan's truxton_reset watch); the selection stays in the
// status register and applies at the next manual coin/Start.
// Weapon Assist, Hitbox, Fast Mode and Konami Code are outside
// the watched field and apply live with no reboot. prev powers
// on at Stage 1 / Loop 1 / Shared, matching the defaults and
// the guarded pre-write decode, so the first PocketOS write at
// defaults never triggers, and an identical rewrite never
// retriggers. A saved 2P Dual does trigger once at cold
// launch, absorbed by the download/boot reset. Note: Stage/
// Loop are non-persistent, so reopening the menu after a
// Stage != 1 session rewrites 1/1 and changing another setting
// then reboots to attract once (same as Toaplan/Salamander).
// The reboot is stretched to ~10 ms here (the Nemesis boards
// have no stretch of their own) and fed to jtnemsis_jp_reset,
// which adds the JP stretch and shared-RAM clear and never
// swallows it as a settings-write pulse.
reg  [ 5:0] qol_watch_prev = 6'd0;
wire        qol_watch_changed =
    { dual_2p, start_loop_sel, start_stage_sel } != qol_watch_prev;
reg  [18:0] qol_rst_cnt = 19'd0;
reg         qol_rst     = 1'b0;
always @(posedge clk) begin
    qol_watch_prev <= { dual_2p, start_loop_sel, start_stage_sel };
    if( qol_watch_changed ) begin
        qol_rst_cnt <= 19'h7ffff;
        qol_rst     <= 1'b1;
    end else if( qol_rst ) begin
        if( qol_rst_cnt == 19'd0 )
            qol_rst <= 1'b0;
        else
            qol_rst_cnt <= qol_rst_cnt - 19'd1;
    end
end

jtnemsis_jp_reset u_jp_reset(
	.clk           ( clk           ),
	.rst           ( rst           ),
	.jp_mode       ( jp_mode       ),
	.dl_start      ( dl_start      ),
	.dipsw         ( dipsw         ),
	.rst_qol       ( qol_rst       ),
	.rst_int       ( rst_int       ),
	.sram_clr      ( sram_clr      ),
	.sram_clr_addr ( sram_clr_addr )
);

// Shared RAM Z80-side port, muxed to the clear engine while the
// JP reset is held (the Z80 is in reset then and cannot use it).
wire [13:0] main_sram_addr = sram_clr ? sram_clr_addr : snd_sram_addr;
wire [ 7:0] main_sram_din  = sram_clr ? 8'd0          : snd_sram_din;
wire        main_sram_we   = sram_clr ? 1'b1          : snd_sram_we;

// ---------------------------------------------------------------------------
// Clock enables. The generator derives 9.216MHz CPU, 6.144MHz pixel, and
// 3.579545MHz audio timing from the 49.152MHz base clock. The original
// schematic's nominal 48MHz description corresponds to 9MHz CPU timing.
// ---------------------------------------------------------------------------

jtnemsis_gx400_cen u_cen(
	.clk                 ( clk               ),
	.vsync60             ( 1'b0              ),
	.cpu_fast           ( fast_on           ), // Fast Mode, live on status word
	.cen_12              ( pxl2_cen          ),
	.cen_6               ( pxl_cen           ),
	.cen_6b              ( pxl_cenb          ),
	.clk6                ( clk6              ),
	.cen_9               ( cen_9             ),
	.cen_3p5             ( cen_3p5           ),
	.cen_1p7             ( cen_1p7           ),
	.audio_div_cen       ( audio_div_cen     )
);

// Board detection (jp_mode) and wave PROM loading from the download
jtnemsis_prom_dl u_prom_dl(
	.clk            ( clk            ),
	.rst            ( rst            ),
	.prog_we        ( prog_we        ),
	.prog_ba        ( prog_ba        ),
	.prog_addr      ( prog_addr      ),
	.prog_data      ( prog_data      ),
	.prom_we        ( prom_we        ),
	.ioctl_ram      ( ioctl_ram      ),
	.main_tail_addr ( main_tail_addr ),
	.main_tail_cs   ( main_tail_cs   ),
	.tail_addr      ( tail_addr      ),
	.tail_cs        ( tail_cs        ),
	.tail_data      ( tail_data      ),
	.tail_ok        ( tail_ok        ),
	.jp_mode        ( jp_mode        ),
	.dl_start       ( dl_start       ),
	.wav1_wr_addr   ( wav1_wr_addr   ),
	.wav1_we        ( wav1_we        ),
	.wav2_wr_addr   ( wav2_wr_addr   ),
	.wav2_we        ( wav2_we        ),
	.wav_wr_data    ( wav_wr_data    )
);

// ** 1K (256 x 4) NiCR PROM **
// ** [6301] @ 7A            **
jtnemsis_prom_mlab #( .AW(8), .DW(4) ) u_wav1_rom(
	.clk     ( clk             ),
	.cen     ( 1'b1            ),
	.rd_addr ( wav1_addr       ),
	.wr_addr ( wav1_wr_addr    ),
	.data    ( wav_wr_data     ),
	.we      ( wav1_we         ),
	.q       ( wav1_data       )
);

// ** 1K (256 x 4) NiCR PROM **
// ** [6301] @ 7B            **
jtnemsis_prom_mlab #( .AW(8), .DW(4) ) u_wav2_rom(
	.clk     ( clk             ),
	.cen     ( 1'b1            ),
	.rd_addr ( wav2_addr       ),
	.wr_addr ( wav2_wr_addr    ),
	.data    ( wav_wr_data     ),
	.we      ( wav2_we         ),
	.q       ( wav2_data       )
);

// Volume table: models the switched resistor ladders at the output of the 6301
// PROMs @ 7A, 7B. Not a PCB ROM -- a computed constant, so it is built in
// rather than carried by the MRA. Two readers -> two copies.

jtnemsis_prom_mlab #( .AW(8),
	.SIMHEX("prom_vol.hex"), .SYNHEX("prom_vol.hex")) u_wav1_vol_rom(
	.clk     ( clk                ),
	.cen     ( 1'b1               ),
	.rd_addr ( wav1_vol_addr      ),
	.wr_addr ( 8'd0               ),
	.data    ( 8'd0               ),
	.we      ( 1'b0               ),
	.q       ( wav1_vol_data      )
);

jtnemsis_prom_mlab #( .AW(8),
	.SIMHEX("prom_vol.hex"), .SYNHEX("prom_vol.hex")) u_wav2_vol_rom(
	.clk     ( clk                ),
	.cen     ( 1'b1               ),
	.rd_addr ( wav2_vol_addr      ),
	.wr_addr ( 8'd0               ),
	.data    ( 8'd0               ),
	.we      ( 1'b0               ),
	.q       ( wav2_vol_data      )
);

// ---------------------------------------------------------------------------
// Main board
// ---------------------------------------------------------------------------

jtnemsis_main u_main(
	.rst                 ( rst_int          ),
	.clk                 ( clk              ),
	.pxl_cen             ( pxl_cen          ),
	.cen_9               ( cen_9            ),
	.vblank              ( vblank           ),
	.v256                ( v256             ),
	.clk6                ( clk6             ),
	.h1_n                ( h1_n             ),
	.h2                  ( h2               ),

	.chacs_n             ( chacs_n          ),
	.rw_n                ( rw_n             ),
	.uds_n               ( uds_n            ),
	.lds_n               ( lds_n            ),
	.inter_non           ( inter_non        ),
	.resolution_288_256  ( resolution_288_256 ),
	.vflip               ( vflip            ),
	.hflip               ( hflip            ),
	.objram_n            ( objram_n         ),
	.vcs2                ( vcs2             ),
	.vcs1                ( vcs1             ),
	.vzcs                ( vzcs             ),

	.jp_mode             ( jp_mode          ),

	.main_addr           ( req_main_addr    ),
	.main_cs             ( req_main_cs      ),
	.main_data           ( main_data        ),
	.main_ok             ( main_ok          ),

	.tail_addr           ( main_tail_addr   ),
	.tail_cs             ( main_tail_cs     ),
	.tail_data           ( tail_data        ),
	.tail_ok             ( tail_ok          ),

	.sram2_addr          ( main_sram_addr   ),
	.sram2_din           ( main_sram_din    ),
	.sram2_we            ( main_sram_we     ),
	.sram2_q             ( snd_sram_q       ),
	.ioctl_addr          ( ioctl_addr[3:0]  ),
	`ifdef JTFRAME_IOCTL_RD
	.ioctl_din           ( ioctl_din        ),
	`endif

	.sound_on_n          ( sound_on_n       ),
	.data_n              ( data_n           ),
	.snd_halt_req        ( snd_halt_req     ),
	.snd_busak_n         ( snd_busak_n      ),
	.sound_db            ( sound_db         ),

	.video_addr          ( video_addr       ),
	.video_din           ( video_dout       ),
	.video_dout          ( video_din        ),
	.pal_cpu_addr        ( pal_cpu_addr     ),
	.pal_cpu_din         ( pal_cpu_din      ),
	.pal_cpu_we          ( pal_cpu_we       ),
	.pal_cpu_dout        ( pal_dout         ),
	.pal_video_dout      ( pal_video_dout   ),

	.red                 ( red5             ),
	.green               ( green5           ),
	.blue                ( blue5            ),

	.joystick1           ( joystick1        ),
	.joystick2           ( joystick2        ),
	.coin                ( coin[1:0]        ),
	.cab_1p              ( cab_1p[1:0]      ),
	.dipsw               ( dipsw[23:0]      ),
	.start_stage_sel     ( start_stage_sel   ), // 0 = stage 1 .. 6 = stage 7 (status word)
	.start_loop          ( start_loop_sel    ), // 0 = loop 1 (status word)
	.dip3_qol            ( dip3_qol          ), // DIP3 bits 19/17 as the game read them
	.fast_on             ( fast_on           ), // Fast Mode (status word, live)
	.konami_on           ( konami_on         ), // Konami Code (status word, live)
	.small_on            ( small_on          ), // Hitbox Small (status word, live)
	.inv_on              ( inv_on            ), // Hitbox Invincible (status word, live)
	.turbo_shot_on       ( turbo_shot_on     ), // Weapon Assist Shot (status word, live)
	.turbo_missile_on    ( turbo_missile_on  ), // Weapon Assist Missile (status word, live)
	.pause_btn           ( ~joystick1[8] | ~joystick2[8] ), // Pause on R (button 5), either pad
	.paused              ( paused              ),
	.snd_window          ( snd_window          ),
	.service             ( service          ),
	.dip_pause           ( dip_pause        ),
	.debug_bus           ( debug_bus        ),
	.st_dout             ( st_main          )
);

// ---------------------------------------------------------------------------
// Colour mixing
// ---------------------------------------------------------------------------

// Capture the source tag at the same pixel enable as main's palette RGB
// register. Colmix delays it one master clock alongside the measured LUT.
jtnemsis_colmix u_colmix(
	.rst      ( rst_int          ),
	.clk      ( clk              ),
	.pxl_cen  ( pxl_cen          ),
	.source   ( color_source_rgb ),
	.red5     ( red5             ),
	.green5   ( green5           ),
	.blue5    ( blue5            ),
	.preLHBL  ( preLHBL          ),
	.preLVBL  ( preLVBL          ),
	.LHBL     ( LHBL             ),
	.LVBL     ( LVBL             ),
	.red      ( red_raw          ),
	.green    ( green_raw        ),
	.blue     ( blue_raw         ),
	.gfx_en   ( gfx_en           )
);

// Button pause: frozen image slightly dimmed (75% per channel, exact
// 3/4 scaling, no colour shift) so pause reads at a glance; full
// brightness restored instantly on resume. In-game pause only --
// no PocketOS overlay here, and the Pocket menu pause background
// is untouched.
wire [7:0] red_raw, green_raw, blue_raw;
function [7:0] dim75;
    input [7:0] c;
    reg [9:0] t;
    begin
        t = {2'b00, c} + {1'b0, c, 1'b0};
        dim75 = t[9:2];
    end
endfunction
assign red   = paused ? dim75(red_raw)   : red_raw;
assign green = paused ? dim75(green_raw) : green_raw;
assign blue  = paused ? dim75(blue_raw)  : blue_raw;

// ---------------------------------------------------------------------------
// Video board
// ---------------------------------------------------------------------------

jtnemsis_gx400a_video u_video(
	.clk                  ( clk                  ),
	.rst                  ( rst_int              ),
	.pxl_cen              ( pxl_cen              ),
	.pxl_cenb             ( pxl_cenb             ),
	.clk6                 ( clk6                 ),
	.hflip                ( hflip                ),
	.vflip                ( vflip                ),
	.inter_non            ( inter_non            ),
	.resolution_288_256   ( resolution_288_256   ),
	.gfx_en               ( gfx_en               ),

	.HS                   ( HS                   ),
	.VS                   ( VS                   ),
	.preLHBL              ( preLHBL              ),
	.vblank               ( vblank               ),
	.pal_addr             ( pal_video_addr       ),
	.color_source         ( color_source         ),
	.h1_n                 ( h1_n                 ),
	.h2                   ( h2                   ),
	.v256                 ( v256                 ),

	.cpu_addr             ( video_addr           ),
	.cpu_din              ( video_din            ),
	.cpu_dout             ( video_dout           ),
	.uds_n                ( uds_n                ),
	.lds_n                ( lds_n                ),
	.rnw                  ( rw_n                 ),
	.chacs_n              ( chacs_n              ),
	.objram_n             ( objram_n             ),
	.vcs1                 ( vcs1                 ),
	.vcs2                 ( vcs2                 ),
	.vzcs                 ( vzcs                 ),

	.scroll_cpu_addr ( scroll_cpu_addr ),
	.scroll_cpu_din  ( scroll_cpu_din  ),
	.scroll_cpu_we   ( scroll_cpu_we   ),
	.scroll_cpu_dout ( scroll_dout     ),
	.scroll_gfx_addr ( scroll_gfx_addr ),
	.scroll_gfx_dout ( scroll_gfx_dout ),

	.obj_cpu_addr    ( obj_cpu_addr    ),
	.obj_cpu_din     ( obj_cpu_din     ),
	.obj_cpu_we      ( obj_cpu_we      ),
	.obj_cpu_dout    ( obj_dout        ),
	.obj_gfx_addr    ( obj_gfx_addr    ),
	.obj_gfx_dout    ( obj_gfx_dout    ),

	.vram1_cpu_addr  ( vram1_cpu_addr  ),
	.vram1_cpu_din   ( vram1_cpu_din   ),
	.vram1_cpu_we    ( vram1_cpu_we    ),
	.vram1_cpu_dout  ( vram1_dout      ),
	.vram_gfx_addr   ( vram_gfx_addr   ),
	.vram1_gfx_dout  ( vram1_gfx_dout  ),

	.vram2_cpu_addr  ( vram2_cpu_addr  ),
	.vram2_cpu_din   ( vram2_cpu_din   ),
	.vram2_cpu_we    ( vram2_cpu_we    ),
	.vram2_cpu_dout  ( vram2_dout      ),
	.vram2_gfx_addr  ( vram2_gfx_addr  ),
	.vram2_gfx_dout  ( vram2_gfx_dout  ),

	.char_cpu_addr   ( char_cpu_addr   ),
	.char_cpu_din    ( char_cpu_din    ),
	.char_cpu_we     ( char_cpu_we     ),
	.char_cpu_dout   ( char_dout       ),
	.char_gfx_addr   ( char_gfx_addr   ),
	.char_gfx_dout   ( char_gfx_dout   )
);

// ---------------------------------------------------------------------------
// The sound board exposes native unsigned sources to JTFRAME's audio mixer.
// ---------------------------------------------------------------------------

jtnemsis_sound u_sound(
	.clk              ( clk               ),
	.cpu_cen          ( sndcpu_cen & ~snd_mute ),
	.cen_3p5          ( cen_3p5 & ~snd_mute    ),
	.cen_1p7          ( cen_1p7 & ~snd_mute    ),
	.audio_div_cen    ( audio_div_cen & ~snd_mute ),

	.rst              ( rst_int           ),
	.main_db          ( sound_db          ),
	.data_n           ( data_n            ),
	.sound_on_n       ( sound_on_n        ),
	.busrq_n          ( ~(jp_mode & snd_halt_req) ),
	.busak_n          ( snd_busak_n       ),

	.jp_mode          ( jp_mode           ),
	.vblank           ( vblank            ),
	.sram_addr        ( snd_sram_addr     ),
	.sram_din         ( snd_sram_din      ),
	.sram_we          ( snd_sram_we       ),
	.sram_q           ( snd_sram_q        ),

	.z80_cs           ( audio_cs          ),
	.z80_addr         ( audio_addr        ),
	.z80_data         ( audio_data        ),

	.wav1_addr        ( wav1_addr         ),
	.wav1_vol_addr    ( wav1_vol_addr     ),
	.wav2_addr        ( wav2_addr         ),
	.wav2_vol_addr    ( wav2_vol_addr     ),
	.wav1_data        ( wav1_data         ),
	.wav1_vol_data    ( wav1_vol_data     ),
	.wav2_data        ( wav2_data         ),
	.wav2_vol_data    ( wav2_vol_data     ),

	.ay7e             ( ay7e_raw          ),
	.ay8e             ( ay8e_raw          ),
	.wav1             ( wav1_raw          ),
	.wav2             ( wav2_raw          ),
	.rc33_en          ( rc33_en           ),
	.rc47_en          ( rc47_en           ),
	.debug_bus        ( debug_bus         ),
	.st_dout          ( st_sound          )
);

endmodule
