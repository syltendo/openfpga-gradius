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

module jtsalamand_game(
	`include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

// ---------------------------------------------------------------------------
// Interconnection Signals
// ---------------------------------------------------------------------------

wire        cen_9, pxl_cenb, clk6, cen_3p5, cen_1p7, audio_div_cen;
wire [18:1] req_main_addr;
wire        req_main_cs;

wire        hflip, vflip;
wire        inter_non, resolution_288_256;
wire        chacs_n, objram_n, vcs2, vcs1, vzcs;
wire        h1_n, h2, v256, vblank;

wire [15:1] video_addr;
wire [ 7:0] sndcode_game;
wire        sndint_game;
wire        ingame;
wire [15:0] video_din, video_dout;
wire        lds_n, uds_n, rw_n;

wire [ 4:0] red5, green5, blue5;
wire [ 7:0] red_mix, green_mix, blue_mix;
wire        preLHBL, preLVBL;
wire [ 1:0] color_source;
reg  [ 1:0] color_source_rgb;
wire [ 7:0] st_main, st_sound, status_data;

assign dip_flip = 0;
assign main_cs    = req_main_cs & (~uds_n | ~lds_n);
assign main_addr  = req_main_addr;
assign status_data = debug_bus[7:6] == 2'd0 ? st_main  :
                     debug_bus[7:6] == 2'd1 ? st_sound : 8'd0;
assign debug_view  = status_data;
assign preLVBL     = ~vblank;

`ifdef JTFRAME_STATUS
assign st_dout = status_data;
`endif

// Effective DIP word. The program samples the DIPs exactly once, in
// its boot init (jsr $978 reads DSW0/DSW1/IN0/IN1 and stores inverted
// copies; service flag, flip flag, demo-sounds flag and coinage all
// come from that single sample). On hardware every Core Settings DIP
// appeared dead -- Service Mode, Flip Screen, Demo Sounds (attract
// silent) and Free Play alike -- which is what a DIP word arriving
// after that sample, or never arriving, produces. The shell DIP
// register resets to all-ones and only changes when PocketOS writes
// the interact MMR, so:
//  - all-ones means PocketOS has not written yet: present the MAME
//    defaults (DSW0=FF 1 coin/1 credit, DSW1=42 demo sounds on,
//    SW3=17 flip off/service normal/upright/2-button) instead of a
//    word that reads as demo off + 3-button layout;
//  - any later change of the effective word pulses the warm-reset
//    stretch below, so the program re-samples at init no matter when
//    PocketOS writes. A write during reset needs no extra pulse: the
//    sample happens after reset falls.
// Diagnostic forcing removed 2026-12-17: the fault was downstream in
// jtsala_main's cpu_din mux (active-high read strobes in a case(1'b0)
// mux), not in the PocketOS DIP write path.
// Sentinel word bit 31 is 1: Sound Test mode is ACTIVE-LOW on
// dipsw[31] (see st_mode below), so the pre-write word must read
// as normal play, not as a Sound Test entry.
wire [31:0] dipsw_eff = dipsw == 32'hffff_ffff ? 32'h8017_42ff : dipsw;
// Fast setting (Core Settings, interact id 21): spare DIP bit 21,
// ACTIVE-HIGH -- 1 = On (CPU at 1.5x, see jtsala_gx400_cen),
// 0 = Off (stock timing). Active-high so every existing default
// word (32'h001742ff above and the preset Default words) already
// means Off; no preset word changes needed. Bit 21 is not exposed
// to the game (IN0/IN1/IN2 below never carry it), so no masking
// is needed. Toggling it changes dipsw_eff, which pulses the
// warm-reset stretch below like any other DIP change.
wire        fast_cpu = dipsw_eff[21];
// Start Stage (interact id 22, bits [24:22]) and Start Loop
// (interact id 23, bits [26:25]), both ACTIVE-HIGH with
// 0 = stage 1 / loop 1, so every existing default word already
// means stock. The substitution itself lives in jtsala_main
// (armed by a new game start, applied to the init clears of the
// stage/loop bytes); neither field is exposed to the game as an
// input. Bits [31:27] remain unused.
wire  [2:0] start_stage = dipsw_eff[24:22]; // 0 = stage 1 .. 5 = stage 6
wire  [1:0] start_loop  = dipsw_eff[26:25]; // 0 = loop 1 .. 3 = loop 4
reg  [31:0] dipsw_prev = 32'h8017_42ff;
// Start Stage/Loop bits are excluded from dip_changed: the
// selection is only read at the next game start, so it must not
// add a warm-reset stretch of its own. Note the Pocket shell
// still pulses its own brief reset on ANY dipsw word change
// (jtframe_pocket_cfg dipsw_rst, ORed into rst in
// jtframe_pocket_base), so changing the selection in Core
// Settings does restart the core to attract like any other
// setting -- the new selection then applies at the next
// coin/start. The exclusion keeps that to the shell's brief
// pulse instead of the ~10 ms stretch below.
wire        dip_changed = ((dipsw_eff ^ dipsw_prev) & ~32'h7fc0_0000) != 32'd0;

always @(posedge clk) dipsw_prev <= dipsw_eff;

// Warm-reset stretching, same lesson as the Gradius JP board: a DIP
// change in Core Settings only pulses the shell reset briefly, and the
// game samples the SW3 bits (flip screen, service mode) at boot. On
// hardware, toggling Service Mode or Flip Screen appeared to do
// nothing, i.e. the short pulse did not reliably reboot the boards
// into the new DIP state. Stretch the internal reset to ~10 ms after
// the shell reset falls so main, video colour path and sound all
// restart together, as on a cold launch. clk is 49.152 MHz, so
// 2^19 cycles is ~10.7 ms.
reg [18:0] rst_stretch_cnt = 19'd0;
reg        rst_stretch     = 1'b0;
wire       rst_int         = rst | rst_stretch;

always @(posedge clk) begin
	if( rst || (dip_changed && !rst_int) ) begin
		rst_stretch_cnt <= 19'h7ffff;
		rst_stretch     <= 1'b1;
	end else if( rst_stretch ) begin
		if( rst_stretch_cnt == 19'd0 )
			rst_stretch <= 1'b0;
		else
			rst_stretch_cnt <= rst_stretch_cnt - 19'd1;
	end
end

always @(posedge clk or posedge rst_int) begin
	if( rst_int ) color_source_rgb <= 2'd0;
	else if( pxl_cen ) color_source_rgb <= color_source;
end

// ---------------------------------------------------------------------------
// Clock enables. The generator derives 9.216MHz CPU, 6.144MHz pixel, and
// 3.579545MHz audio timing from the 49.152MHz base clock. The original
// schematic's nominal 48MHz description corresponds to 9MHz CPU timing.
// ---------------------------------------------------------------------------

jtsala_gx400_cen u_cen(
	.clk                 ( clk               ),
	.vsync60             ( 1'b0              ),
	.cpu_fast            ( fast_cpu          ), // Fast On: CPU 1.5x
	.cen_12              ( pxl2_cen          ),
	.cen_6               ( pxl_cen           ),
	.cen_6b              ( pxl_cenb          ),
	.clk6                ( clk6              ),
	.cen_9               ( cen_9             ),
	.cen_3p5             ( cen_3p5           ),
	.cen_1p7             ( cen_1p7           ),
	.audio_div_cen       ( audio_div_cen     )
);

// ---------------------------------------------------------------------------
// Player/system inputs, assembled as active-high bytes in the MAME layout
// (INPUT_PORTS(salamand) in doc/nemesis.cpp: every coin/start/service/
// joystick/button bit is IP_ACTIVE_HIGH). jtframe cabinet and joystick
// signals are active low (idle high), so each one is inverted here --
// passing them raw reads as every input pressed at once, and the service
// bit held high at idle boots straight into the IO TEST screen.
// jtframe joystick bits: [0]=right, [1]=left, [2]=down, [3]=up,
// [4]=Shot (Pocket B), [5]=Missile (Pocket A), [6]=Shot+Missile
// (Pocket X, both buttons at once, as in the Gradius core),
// [7]=Power-up (Pocket Y, Life Force (Japan) only). DIPSW3[4]
// (dipsw[20]) selects the button layout: 1 = 2-button (Salamander:
// Shot, Missile; Y unassigned), 0 = 3-button (Life Force (Japan):
// Power-up on Y, Shot, Missile; X still fires both). The bit
// defaults to 1, so Salamander plays correctly out of the box; the
// Life Force (Japan) preset clears it. No Turbo option: the base
// fire rate is already fast.
// DIP word layout (byte per switch bank, as exposed in Core Settings):
// dipsw[7:0]=DSW0 (SW1 coinage), dipsw[15:8]=DSW1 (SW2), dipsw[16]=flip
// screen (IN0[5], 1=off), dipsw[17]=unused (IN0[6], 1), dipsw[18]=service
// mode (IN0[7], 1=normal, 0=test), dipsw[19]=cabinet (IN1[7],
// 0=upright), dipsw[20]=button layout above, dipsw[21]=Fast
// setting (1=On, CPU 1.5x; not a game input, see fast_cpu above),
// dipsw[24:22]=Start Stage (0=stage 1 .. 5=stage 6),
// dipsw[26:25]=Start Loop (0=loop 1 .. 3=loop 4); the last two
// are consumed by jtsala_main's init substitution, not inputs.
// dipsw[30:27]=Sound Test starting track (dedicated entries only),
// dipsw[31]=Sound Test entry mode, ACTIVE-LOW (preset-set, see below).
// ---------------------------------------------------------------------------

wire [7:0] in0, in1, in2;
wire       btn3    = ~dipsw_eff[20]; // DIPSW3[4]: 0 = 3-button layout (Life Force JP)

// Coin/start exactly as the working Nemesis core wires them (active-low
// shell lines inverted into the active-high IN0 byte): coin[0]/coin[1]
// are Pocket Select on pads 1/2, cab_1p[0]/[1] are Pocket Start. Coin
// lives on Select ONLY (Syl's choice, 2026-12-17): no face button
// coins, X is Shot+Missile and Y is Power-up (Life Force JP) or
// unassigned. Coin and Start are also named remappable commands in
// input.json (Coin id 4 on pad_btn_select, Start id 5 on
// pad_btn_start).
// Program coin logic (disassembly $2F40/$317E, 2026-12-17): with the
// Coin Slot(s) DIP set to 1 ($801E6=1) the left (blue) credit display
// is hidden and coin slot 1 feeds the right (pink) counter -- that is
// the game's own 1-slot behaviour, not a wiring swap. The MAME
// default is 2 slots; keep settings there for separate P1/P2 credits.
// Coinage "Disabled" (DSW0 low nibble 0) sets flag $80049, which makes
// the coin routine return immediately, and the start routine ($2C58)
// still requires credit > 0 with no free-play bypass: the game truly
// offers no Free Play, so the option keeps its MAME name "Disabled".
// Dedicated Sound Test entries: coin/start are blocked and a
// black track-list screen replaces the attract demo (overlay
// below); D-pad/B drive the Sound Test instead.
// Mode is ACTIVE-LOW on dipsw[31] -- 0 = Sound Test entry,
// 1 = normal play. This polarity is load-bearing: PocketOS
// composes the DIP word from the interact variables starting
// from all-ones, so a bit no variable covers stays 1 (the same
// mechanism that kept Life Force Japan in the 2-button layout
// until Controls became a real variable). Normal entries carry
// no Sound Test Mode variable, so bit 31 stays 1 there and the
// game plays normally; only the two Sound Test entry presets
// drive it to 0. With the original active-high polarity the
// uncovered bit read as Sound Test mode in EVERY entry and
// coin/start were blocked in normal play (hardware 2026-12-19).
wire st_mode = ~dipsw_eff[31];
assign in0 = { dipsw_eff[18], dipsw_eff[17], dipsw_eff[16],
               ~cab_1p[1] & ~st_mode, ~cab_1p[0] & ~st_mode, ~service,
               ~coin[1] & ~st_mode, ~coin[0] & ~st_mode };
// IN1/IN2 button bits: 2-button layout bit4=Shot, bit5=Missile;
// 3-button (Life Force JP) bit4=Power-up, bit5=Shot, bit6=Missile.
// Pocket X (joystick[6]) asserts Shot and Missile together in both.
assign in1 = { dipsw_eff[19],
               btn3 ? (~joystick1[5] | ~joystick1[6]) : 1'b0,
               btn3 ? (~joystick1[4] | ~joystick1[6]) : (~joystick1[5] | ~joystick1[6]),
               btn3 ? ~joystick1[7] : (~joystick1[4] | ~joystick1[6]),
               ~joystick1[2], ~joystick1[3], ~joystick1[0], ~joystick1[1] };
assign in2 = { 1'b0,
               btn3 ? (~joystick2[5] | ~joystick2[6]) : 1'b0,
               btn3 ? (~joystick2[4] | ~joystick2[6]) : (~joystick2[5] | ~joystick2[6]),
               btn3 ? ~joystick2[7] : (~joystick2[4] | ~joystick2[6]),
               ~joystick2[2], ~joystick2[3], ~joystick2[0], ~joystick2[1] };

// ---------------------------------------------------------------------------
// Main board
// ---------------------------------------------------------------------------

jtsala_main u_main(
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

	.main_addr           ( req_main_addr    ),
	.main_cs             ( req_main_cs      ),
	.main_data           ( main_data        ),
	.main_ok             ( main_ok          ),
	.ioctl_addr          ( ioctl_addr[3:0]  ),
	`ifdef JTFRAME_IOCTL_RD
	.ioctl_din           ( ioctl_din        ),
	`endif

	.sndcode             ( sndcode_game     ),
	.sndint              ( sndint_game      ),
	.ingame              ( ingame           ),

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

	.in0                 ( in0              ),
	.in1                 ( in1              ),
	.in2                 ( in2              ),
	.dipsw               ( dipsw_eff[23:0]   ),
	.start_stage         ( start_stage       ),
	.start_loop          ( start_loop        ),
	.dip_pause           ( dip_pause        ),
	.debug_bus           ( debug_bus        ),
	.st_dout             ( st_main          )
);

// ---------------------------------------------------------------------------
// Colour mixing
// ---------------------------------------------------------------------------

// Capture the source tag at the same pixel enable as main's palette RGB
// register. Colmix delays it one master clock alongside the measured LUT.
jtsala_colmix u_colmix(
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
	.red      ( red_mix          ),
	.green    ( green_mix        ),
	.blue     ( blue_mix         ),
	.gfx_en   ( gfx_en           )
);

// ---------------------------------------------------------------------------
// Video board
// ---------------------------------------------------------------------------

jtsala_gx400a_video u_video(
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
// Sound Test: dedicated menu entries only (active-low dipsw[31]
// mode bit, set by their presets; dipsw[30:27] is the starting
// track). There is no Core Settings track select on normal
// entries. All injection/navigation logic lives in
// jtsala_soundtest; the entries show a black track-list screen
// (jtsala_soundtest_overlay) instead of the attract demo.
// ---------------------------------------------------------------------------
wire [3:0] st_track;
wire       st_playing;
wire       st_ready;
wire [7:0] sndcode;
wire       sndint;

jtsala_soundtest u_soundtest(
	.clk          ( clk            ),
	.rst          ( rst_int        ),
	.vblank       ( vblank         ),
	.mode         ( st_mode        ),
	.japan        ( btn3           ),
	.dip_track    ( dipsw_eff[30:27] ),
	.sndcode_game ( sndcode_game   ),
	.sndint_game  ( sndint_game    ),
	.btn_right    ( ~joystick1[0]  ),
	.btn_left     ( ~joystick1[1]  ),
	.btn_down     ( ~joystick1[2]  ),
	.btn_up       ( ~joystick1[3]  ),
	.btn_b        ( ~joystick1[4]  ),
	.joyana_l     ( joyana_l1      ),
	.joyana_r     ( joyana_r1      ),
	.sndcode      ( sndcode        ),
	.sndint       ( sndint         ),
	.track        ( st_track       ),
	.playing      ( st_playing     )
);

jtsala_soundtest_overlay u_soundtest_overlay(
	.clk      ( clk        ),
	.rst      ( rst_int    ),
	.pxl_cen  ( pxl_cen    ),
	.enable   ( st_mode    ),
	.track    ( st_track   ),
	.japan    ( btn3       ),
	.playing  ( st_playing ),
	.ready    ( st_ready    ),
	.LHBL     ( LHBL       ),
	.LVBL     ( LVBL       ),
	.red_in   ( red_mix    ),
	.green_in ( green_mix  ),
	.blue_in  ( blue_mix   ),
	.red      ( red        ),
	.green    ( green      ),
	.blue     ( blue       )
);

// ---------------------------------------------------------------------------
// Salamander sound board (Z80 + YM2151 + K007232 + VLM5030). Its main-side
// interface is the level pair sndcode[7:0] / sndint driven by u_main above
// -- see the contract note in jtsala_main.v. The board reads its ROM, the
// VLM5030 voice ROM and the K007232 sample ROM through the mem.yaml SDRAM
// buses and exposes the ym / pcm / vlm channels to the framework mixer.
// ---------------------------------------------------------------------------

jtsala_sound u_sound(
	.clk              ( clk               ),
	.rst              ( rst_int           ),
	.cen_3p5          ( cen_3p5           ),
	.cen_1p7          ( cen_1p7           ),
	.cpu_cen          ( sndcpu_cen        ),

	.sndcode          ( sndcode           ),
	.sndint           ( sndint            ),

	.audio_cs         ( audio_cs          ),
	.audio_addr       ( audio_addr        ),
	.audio_data       ( audio_data        ),

	.vlm_cs           ( vlm_cs            ),
	.vlm_addr         ( vlm_addr          ),
	.vlm_data         ( vlm_data          ),
	.vlm_ok           ( vlm_ok            ),

	.k007232_cs       ( k007232_cs        ),
	.k007232_addr     ( k007232_addr      ),
	.k007232_data     ( k007232_data      ),
	.k007232_ok       ( k007232_ok        ),

	.ym_l             ( ym_l              ),
	.ym_r             ( ym_r              ),
	.pcm_l            ( pcm_l             ),
	.pcm_r            ( pcm_r             ),
	.vlm              ( vlm               ),

	.debug_bus        ( debug_bus         ),
	.st_dout          ( st_sound          )
);

endmodule
