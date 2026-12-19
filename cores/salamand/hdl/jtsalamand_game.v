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
wire [31:0] dipsw_eff = dipsw == 32'hffff_ffff ? 32'h0017_42ff : dipsw;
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
reg  [31:0] dipsw_prev = 32'h0017_42ff;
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
// dipsw[30:27]=Sound Test track select (0=Off, see below).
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
assign in0 = { dipsw_eff[18], dipsw_eff[17], dipsw_eff[16], ~cab_1p[1], ~cab_1p[0], ~service,
               ~coin[1], ~coin[0] };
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
	.red      ( red              ),
	.green    ( green            ),
	.blue     ( blue             ),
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
// Sound Test (Core Settings, interact id 24, dipsw bits [30:27],
// ACTIVE-HIGH, 0 = Off = stock). Selecting a track injects its
// BGM command into the sound board once the attract mode is up
// (~8.5 s after reset: 1 s after the program's own sound init
// at ~7.5 s, detected on the game link), and again ~5 s after
// each game over. Injection never
// happens while a game runs (ingame shadow from jtsala_main), and
// starting a game retakes the music with the game's own stage BGM
// command, so gameplay is untouched. Changing the selection in
// Core Settings resets the core to attract like any other setting
// (shell reset; the bits are excluded from dip_changed above so
// no extra stretch), and Off restores stock attract silence/demo
// sounds. Track codes were mapped in 68000 simulation by logging
// every write to the sound latch ($0C0001) across attract, all
// six stages, bosses, ending and game over, on Salamander (D),
// Life Force (US) and Life Force (Japan): Salamander/Life Force
// US share one code set, Life Force Japan (btn3) another, with
// its own stage 2/4/5 themes (Thunderbolt / Slash Fighter /
// Combat). Peace Again (ending) is only mapped on the
// Salamander code set; on Life Force Japan that selection plays
// Crystal Forever instead. Jingles play once; stage/boss themes
// loop in the sound driver as in game.
// ---------------------------------------------------------------------------
wire [3:0] sound_test = dipsw_eff[30:27];
reg  [7:0] st_code;
always @* begin
    if( btn3 ) begin // Life Force (Japan)
        case( sound_test )
            4'd1: st_code = 8'h07; // Power of Anger
            4'd2: st_code = 8'h09; // Thunderbolt
            4'd3: st_code = 8'h17; // Planet Ratis
            4'd4: st_code = 8'h1f; // Slash Fighter
            4'd5: st_code = 8'h0c; // Combat
            4'd6: st_code = 8'h1d; // Destroy Them All
            4'd7: st_code = 8'h16; // Poison of Snake (boss)
            4'd8: st_code = 8'h18; // Peace Again unmapped -> Crystal Forever
            4'd9: st_code = 8'h18; // Crystal Forever (game over)
            default: st_code = 8'h00;
        endcase
    end else begin // Salamander / Life Force (US)
        case( sound_test )
            4'd1: st_code = 8'h46; // Power of Anger
            4'd2: st_code = 8'h49; // Fly High
            4'd3: st_code = 8'h56; // Planet Ratis
            4'd4: st_code = 8'h43; // Starfield
            4'd5: st_code = 8'h42; // Burn the Wind
            4'd6: st_code = 8'h5c; // Destroy Them All
            4'd7: st_code = 8'h55; // Poison of Snake (boss)
            4'd8: st_code = 8'h47; // Peace Again (ending)
            4'd9: st_code = 8'h57; // Crystal Forever (game over)
            default: st_code = 8'h00;
        endcase
    end
end

reg        vblank_d;
reg        sndint_d;
reg [10:0] st_frames;      // vblank count since reset / game over
reg        st_done;        // injected for this attract spell
reg        st_init_ff;     // program sent FF (sound init) this boot
reg        st_init_done;   // program then sent 00: sound board ready
reg        st_boot_done;   // first attract spell of this boot is over
reg [17:0] st_pulse;       // injection pulse phase counter (~5 ms)
reg        st_active;
// Inject as early as safely possible. The program's own sound
// init (FF, FF, 00) lands at frame ~451 (~7.5 s) on all five
// versions; injecting before it would be stopped by that 00.
// Detect the sequence on the game link and inject 60 frames
// (~1 s) after it, so the track starts at ~8.5 s instead of
// waiting out a fixed 660-frame (~11 s) margin. The 660-frame
// path remains as a fallback if the sequence is ever missed.
// After a game over, wait 300 frames (~5 s) so the game-over
// jingle is not cut short, instead of the old ~11 s.
wire       st_want = (sound_test != 4'd0) & ~ingame & ~st_done &
                     ( (!st_boot_done & st_init_done &
                        st_frames >= 11'd60) |
                       (st_boot_done & st_frames >= 11'd300) |
                       (st_frames >= 11'd660) );
always @(posedge clk) begin
    vblank_d <= vblank;
    sndint_d <= sndint_game;
    if( rst_int ) begin
        st_frames    <= 11'd0;
        st_done      <= 1'b0;
        st_init_ff   <= 1'b0;
        st_init_done <= 1'b0;
        st_boot_done <= 1'b0;
        st_pulse     <= 18'd0;
        st_active    <= 1'b0;
    end else begin
        // Sound-init sequence detection on the game's own link:
        // a sndint rise carrying FF, then a later rise carrying 00.
        if( sndint_game & ~sndint_d & ~st_init_done ) begin
            if( sndcode_game == 8'hff )
                st_init_ff <= 1'b1;
            else if( sndcode_game == 8'h00 && st_init_ff ) begin
                st_init_done <= 1'b1;
                st_frames    <= 11'd0;
            end
        end
        if( ingame ) begin
            st_frames    <= 11'd0;
            st_done      <= 1'b0;
            st_boot_done <= 1'b1;
        end else if( vblank & ~vblank_d & st_frames != 11'h7ff &&
                     !(sndint_game & ~sndint_d & ~st_init_done &&
                       sndcode_game == 8'h00 && st_init_ff) ) begin
            st_frames <= st_frames + 11'd1;
        end
        if( st_want & ~st_active ) begin
            st_active <= 1'b1;
            st_pulse  <= 18'd0;
        end else if( st_active ) begin
            st_pulse <= st_pulse + 18'd1;
            if( st_pulse == 18'd262143 ) begin
                st_active    <= 1'b0;
                st_done      <= 1'b1;
                st_boot_done <= 1'b1;
            end
        end
    end
end
// Three phases: sndint low, then code + sndint high (the sound
// board edge-detects the rise), then low again. The game pulses
// sndint for a few NOPs; ~1.7 ms per phase is comfortably inside
// what the Z80 IRQ handler accepts, and the mux only overrides
// the link for the ~5 ms of the pulse.
wire       st_phase_hi = st_active & (st_pulse[17:16] == 2'd1);
wire [7:0] sndcode = st_active ? st_code : sndcode_game;
wire       sndint  = st_active ? st_phase_hi : sndint_game;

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
