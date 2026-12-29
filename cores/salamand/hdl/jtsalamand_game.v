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
wire [ 7:0] sndcode;
wire        sndint;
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
wire [31:0] dipsw_eff = dipsw == 32'hffff_ffff ? 32'hf817_42ff : dipsw;
// All quality-of-life settings live on the STATUS word
// (interact 0xFB000000) since 2026-12-29: PocketOS rewrites the
// interact registers on a Core Settings change, and any change
// of the DIP word pulses the shell reset (jtframe_pocket_cfg
// dipsw_rst), so a QoL setting carried by the DIP word -- Start
// Stage/Loop are not even persistent, their UI value resets to
// 1/1 when the menu reopens -- rebooted the game even when only
// Weapon Assist or Hitbox, already on the status word, was
// touched (Syl hardware report). The DIP word now carries only
// the authentic switches, with disjoint preset masks, so a
// PocketOS rewrite of every element is idempotent and never
// changes it. Saved choices are option indices by id, so moving
// addresses and cleaning masks needs no Settings migration.
// Fast Mode (interact id 21, status[21]), ACTIVE-HIGH:
// 1 = On (CPU at 1.75x, see jtsala_gx400_cen), 0 = Off (stock
// timing, also the pre-write status=0 state). Live: the clock
// generator follows it at once, no reboot.
wire        fast_cpu = status[21];
// Start Stage (interact id 22, status[24:22]) and Start Loop
// (interact id 23, status[26:25]), both ACTIVE-HIGH with
// 0 = stage 1 / loop 1 (also the pre-write status=0 state).
// Non-persistent, read at the next game start. Changing them
// REBOOTS to attract, like a DIP change (Syl, 2026-12-29:
// live Stage/Loop appeared to do nothing; reboot attract is
// the accepted semantics, same as Toaplan's truxton_reset
// stage watch). The edge detector is with the warm-reset
// stretch below; the status register keeps the selection
// across the internal reset, and the original title/attract
// flow with manual coin/Start is unchanged. Weapon Assist,
// Hitbox, Fast Mode and Konami Code stay live with no
// reboot; Player 1 is reboots too (below). The substitution
// itself lives in
// jtsala_main (armed by a new game start, applied to the init
// clears of the stage/loop bytes).
wire  [2:0] start_stage = status[24:22]; // 0 = stage 1 .. 5 = stage 6
wire  [1:0] start_loop  = status[26:25]; // 0 = loop 1 .. 3 = loop 4
// Player 1 is (interact id 24, status[27]), ACTIVE-LOW: 1 = Vic
// Viper (stock: pad 1 drives player 1), 0 = Lord British (pads
// swapped below, so pad 1 coins/starts/drives player 2 and the
// game itself gives it the red ship, the right-side HUD and, on
// Life Force (Japan), the Lord British power-up bar order).
// The status != 0 guard keeps the pre-write state (shell
// register at zero) on Vic Viper, never swapped by accident.
// Changing Player 1 is REBOOTS to attract too (Syl,
// 2026-12-29: not live), via the same watch as Start
// Stage/Loop below, on the decoded ship_swap so the first
// PocketOS write at the Vic Viper default never triggers.
// Hitbox (interact id 26, status[18] + status[19]), both
// ACTIVE-HIGH, three choices reusing the Small Hitbox id so
// saved values migrate by index (Off -> Normal, On -> Small):
// Normal = bits 19/18 = 0/0 (stock ship half-size 4/5),
// Small = 0/1 (1/1, read substitution in jtsala_main),
// Invincible = 1/0 (ship flag bit 6 read clear in
// jtsala_main, the program's own respawn protection, so
// enemies, bullets, large objects/boss and terrain cannot
// kill either ship; capsule and Force Field untouched).
// On the STATUS word since 2026-12-29 (Syl: live like
// Weapon Assist, no reboot). First encoding reused the old
// DIP positions 31/29 active-low; Syl hardware report same
// day: Weapon Assist live worked, Hitbox did not. Two
// suspects, both fixed here and in jtsala_main: the high
// active-low bits (31 is the sign bit of the interact
// value/mask arithmetic) and write-only substitution, which
// only took effect when the program next wrote the ship
// size/flag (spawn/respawn), so a mid-life change looked
// dead. Now low active-high bits like Toaplan's live Hitbox
// (pre-write status=0 reads Normal with no guard needed)
// and read-side substitution, so a change applies to the
// current life at once and back to Normal just as fast.
// Saved choice is an option index by id: no migration.
// The substitution window in jtsala_main (hitbox_armed, new
// game to game over) is unchanged: attract/demo stays stock.
// status[30]=Konami Code (interact id 27, Life Force (JP,
// power meter) preset only), ACTIVE-LOW: 1=Off, 0=On, with the
// status != 0 guard so the pre-write state means Off; the other
// versions have no such element and PocketOS composes their
// status word from all-ones, so bit 30 leaks 1 = Off there.
wire        invincible  = status[19];
wire        small_hitbox = status[18] & ~status[19];
wire        ship_swap   = (status != 32'd0) & ~status[27];
reg  [31:0] dipsw_prev = 32'hf817_42ff;
// The DIP word carries only authentic switches now (Coinage,
// Difficulty, Lives, Bonus Life/Max Credits, Demo Sounds and
// the Service Mode field with flip/cabinet/layout), so a real
// DIP change still stretches the reset below. The old QoL bit
// positions (31, 30, 29, 28, 27, 26:22, 21, 17) are uncovered
// on the DIP word and leak 1; they are excluded so they can
// never stretch a reset on their own. The shell's own dipsw_rst
// has no such exclusion, which is exactly why no QoL setting
// may live on the DIP word: PocketOS rewriting the interact
// registers must leave the DIP word bit-identical.
wire        dip_changed = ((dipsw_eff ^ dipsw_prev) & ~32'hffe2_0000) != 32'd0;

always @(posedge clk) dipsw_prev <= dipsw_eff;

// Start Stage/Loop + Player 1 is reboot watch (see the
// setting comments above): any change of the status
// stage/loop field or of the decoded ship_swap pulses the
// same stretched reset as a DIP change, so the game reboots
// to attract and the selection applies at the next manual
// coin/Start. prev powers on at Stage 1 / Loop 1 / Vic
// Viper, matching the defaults and the pre-write status=0
// state, so the first PocketOS status write at defaults
// never triggers. prev tracks every cycle, including during
// the stretch, so one change reboots exactly once. Other
// QoL fields are outside the watched bits: Weapon Assist,
// Hitbox, Fast Mode and Konami Code changes never reboot.
reg  [5:0] stage_loop_prev = 6'd0;
wire       stage_loop_changed =
    { ship_swap, start_loop, start_stage } != stage_loop_prev;

always @(posedge clk)
    stage_loop_prev <= { ship_swap, start_loop, start_stage };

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
	if( rst || ((dip_changed || stage_loop_changed) && !rst_int) ) begin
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
	.cpu_fast            ( fast_cpu          ), // Fast On: CPU 1.75x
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
// [7]=Power-up (Pocket Y, Life Force (Japan) only).
// DIPSW3[4]
// (dipsw[20]) selects the button layout: 1 = 2-button (Salamander:
// Shot, Missile; Y unassigned), 0 = 3-button (Life Force (Japan):
// Power-up on Y, Shot, Missile; X still fires both). The bit
// defaults to 1, so Salamander plays correctly out of the box; the
// Life Force (Japan) preset clears it.
// DIP word layout (authentic switches only; every QoL setting
// is on the status word, see above): dipsw[7:0]=DSW0 (SW1
// coinage), dipsw[15:8]=DSW1 (SW2), and the Service Mode field
// dipsw[20:16] carrying button layout [20], cabinet [19]
// (IN1[7], 0=upright), service mode [18] (IN0[7]),
// unused [17] (IN0[6] forced to 1 game-side) and flip screen
// [16] (IN0[5], 1=off, forced normal since Flip Screen was
// removed). Preset masks for these fields are disjoint, so a
// PocketOS rewrite of all interact elements leaves the DIP
// word bit-identical and never pulses the shell reset.
// ---------------------------------------------------------------------------

wire [7:0] in0, in1, in2;
wire       btn3    = ~dipsw_eff[20]; // DIPSW3[4]: 0 = 3-button layout (Life Force JP)

// Button pause on R (button 5, JTFRAME_BUTTONS=5), every version,
// either pad: same IRQ-gate freeze as the Pocket menu pause but
// the frozen image stays visible (no black gate), sound clocks
// gated and outputs muted, second press resumes. Only toggles in
// game with the Pocket menu closed; opening the menu while
// button-paused stacks both pauses, closing it returns to the
// button pause; game over clears it. in_game comes from main
// (the $80047 flag writes).
wire        in_game;
wire        pause_btn = ~joystick1[8] | ~joystick2[8];
reg         pause_btn_d;
reg         paused_r;
always @(posedge clk) begin
    if( rst_int ) begin
        pause_btn_d <= 1'b0;
        paused_r    <= 1'b0;
    end else begin
        pause_btn_d <= pause_btn;
        if( !in_game )
            paused_r <= 1'b0;
        else if( pause_btn & ~pause_btn_d & dip_pause )
            paused_r <= ~paused_r;
    end
end
wire        game_run = dip_pause & ~paused_r;
wire        snd_window;      // Konami success sound window (pause exception)
// Button pause mutes and gates the sound, except during the
// Konami Code success-sound window: the power-up activation
// sound must be heard immediately in pause to confirm the
// entry, while the game image stays frozen and dimmed.
wire        snd_mute = paused_r & ~snd_window;
wire signed [15:0] ym_l_raw, ym_r_raw;
wire signed [10:0] pcm_l_raw, pcm_r_raw;
wire signed [ 9:0] vlm_raw;
assign ym_l  = snd_mute ? 16'sd0 : ym_l_raw;
assign ym_r  = snd_mute ? 16'sd0 : ym_r_raw;
assign pcm_l = snd_mute ? 11'sd0 : pcm_l_raw;
assign pcm_r = snd_mute ? 11'sd0 : pcm_r_raw;
assign vlm   = snd_mute ? 10'sd0 : vlm_raw;

// Konami Code, Life Force (Japan) only (btn3 layout + setting):
// detector/grant FSM in jtsala_konami, state tracking and the
// borrowed RAM port in jtsala_main. The press window is suspended
// while button-paused so the code can be entered calmly; the
// grant sequence then runs on resume, confirmed immediately in
// pause by the game's own power-up activation sound, injected
// on the sound link by jtsala_konami_snd below (in normal play
// the program plays that sound itself for every granted item,
// so nothing is injected there).
wire        konami_on = btn3 & (status != 32'd0) & ~status[30];
wire        rearm_a, rearm_b;
wire [ 7:0] owned_a, owned_b, opt_count;
wire        inj_grant, inj_active, inj_we;
wire [13:0] inj_addr;
wire [ 7:0] inj_data;
wire        konami_power_a, konami_power_b;
wire        konami_snd_req, konami_suppress_55;
wire [ 7:0] main_sndcode;
wire        main_sndint;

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
// Coinage encoding 0 (DSW0 low nibble 0, MAME "Disabled") sets flag
// $80049, which makes the coin routine return immediately, and the
// start routine ($2C58) still requires credit > 0 with no free-play
// bypass: the game truly offers no Free Play. The encoding is not
// offered in the Pocket menu (removed 2026-12-29, Syl: it only
// strands the player in attract); Coinage starts at 1 Coin/1 Credit.
// Player 1 is = Lord British swaps the two pads whole: joystick,
// coin (Select) and start, so a solo pad 1 coins the right slot,
// starts player 2 and flies Lord British; docked coop simply
// exchanges ships. Service stays unswapped (cabinet switch).
wire [7:0] joy_a = ship_swap ? joystick2 : joystick1;
wire [7:0] joy_b = ship_swap ? joystick1 : joystick2;
wire       coin_a  = ship_swap ? coin[1]   : coin[0];
wire       coin_b  = ship_swap ? coin[0]   : coin[1];
wire       start_a = ship_swap ? cab_1p[1] : cab_1p[0];
wire       start_b = ship_swap ? cab_1p[0] : cab_1p[1];
assign in0 = { dipsw_eff[18], 1'b1, dipsw_eff[16], ~start_b, ~start_a, ~service,
               ~coin_b, ~coin_a };
// Weapon Assist (Core Settings id 25, aligned with Gradius):
// Off / Turbo Shot / Turbo Missile / Both, encoded as two
// active-low gates on the STATUS word (interact address
// 0xFB000000) -- status[28]=0 pulses Shot, status[17]=0
// pulses Missile, the same bit positions the setting used
// on the DIP word until 2026-12-29 (Syl: change it live, no
// reboot). The shell only pulses dipsw_rst on a DIP-word
// write (jtframe_pocket_cfg), never on a status write, so
// toggling Weapon Assist in Core Settings now applies at
// once, mid-game, like Toaplan's live settings. The preset
// values and mask are unchanged, only the address moved, so
// the saved choice (option index under id 25) needs no
// migration. PocketOS composes the status word from
// all-ones, so the uncovered bits leak 1 and a written word
// is never zero; the shell register itself resets to zero,
// hence the status != 0 guard: before PocketOS writes, both
// gates read Off instead of Both. The old DIP positions
// 28/17 are uncovered now and leak 1, which is the stock
// IN0[6] value (forced to 1 in in0 above anyway) and reads
// as nothing game-side. A function in turbo is pulsed one video
// frame in five (60.606 / 5 = 12.12 Hz) instead of being held
// steady; the other function stays steady, including through
// the X combo. Both is the former Turbo Shot+Missile On:
// Shot and Missile pulse together, synchronised. The Life
// Force (Japan) Power-up button is never pulsed. One shared
// pulse generator per logical player, started only by a
// function actually in turbo, so holding the steady function
// never shifts the pulse phase. The generators sit after the
// Player 1 is pad swap, so each logical player's own pad is
// pulsed, solo or coop. The Konami Code detector reads the
// raw pads (joy_a/joy_b below), before these gates, so the
// pulses cannot disturb its sequence.
//
// Syl hardware report 2026-12-21: Turbo On + X also activated
// the Life Force (Japan) power-up. The program only spends the
// meter on an IN1 bit4 rising edge, and static wiring never
// drives bit4 from X in the 3-button layout, so the Power-up
// line itself must have been asserting alongside the combo
// (shared physical button via PocketOS remap, or ghosting).
// Guard (jtsala_power_guard, one per logical player, after the
// pad swap): the Power-up rising edge is qualified. Y pressed
// before X, or after X has been held two frames, activates at
// once -- so a voluntary Y works without releasing X. Y
// asserting together with X is the parasitic signature and is
// blocked until Y is released and re-pressed. The guard stays
// active whenever either Weapon Assist turbo is on (protecting
// Y during X in every mode); Weapon Assist Off passes Power-up
// through unchanged.
// Turbo only during real gameplay (in_play, main state 7 /
// substate 4 from jtsala_main): attract, title, demo, ranking
// and the game-over sequence (continue countdown, name entry)
// read Shot/Missile steady, so entering a name at Game Over
// is one press per letter again (Syl, 2026-12-29).
wire        in_play;
wire turbo_shot_en    = in_play & (status != 32'd0) & ~status[28];
wire turbo_missile_en = in_play & (status != 32'd0) & ~status[17];
wire turbo_en         = turbo_shot_en | turbo_missile_en;
wire raw_shot_a    = ~joy_a[4] | ~joy_a[6];
wire raw_shot_b    = ~joy_b[4] | ~joy_b[6];
wire raw_missile_a = ~joy_a[5] | ~joy_a[6];
wire raw_missile_b = ~joy_b[5] | ~joy_b[6];

reg  vblank_z;
wire frame_tick = vblank & ~vblank_z;
always @(posedge clk) vblank_z <= rst_int ? 1'b0 : vblank;

wire turbo_a, turbo_b;
jtsala_turbo u_turbo_a(
    .clk        ( clk          ),
    .rst        ( rst_int      ),
    .frame_tick ( frame_tick   ),
    .held       ( (turbo_shot_en & raw_shot_a) |
                  (turbo_missile_en & raw_missile_a) ),
    .active     ( turbo_a )
);
jtsala_turbo u_turbo_b(
    .clk        ( clk          ),
    .rst        ( rst_int      ),
    .frame_tick ( frame_tick   ),
    .held       ( (turbo_shot_en & raw_shot_b) |
                  (turbo_missile_en & raw_missile_b) ),
    .active     ( turbo_b )
);
wire shot_a    = turbo_shot_en    ? raw_shot_a    & turbo_a : raw_shot_a;
wire shot_b    = turbo_shot_en    ? raw_shot_b    & turbo_b : raw_shot_b;
wire missile_a = turbo_missile_en ? raw_missile_a & turbo_a : raw_missile_a;
wire missile_b = turbo_missile_en ? raw_missile_b & turbo_b : raw_missile_b;
wire power_a, power_b;
jtsala_power_guard u_power_a(
    .clk        ( clk        ),
    .rst        ( rst_int    ),
    .frame_tick ( frame_tick ),
    .turbo_en   ( turbo_en   ),
    .combo      ( ~joy_a[6]  ),
    .power_in   ( ~joy_a[7]  ),
    .power_out  ( power_a    )
);
jtsala_power_guard u_power_b(
    .clk        ( clk        ),
    .rst        ( rst_int    ),
    .frame_tick ( frame_tick ),
    .turbo_en   ( turbo_en   ),
    .combo      ( ~joy_b[6]  ),
    .power_in   ( ~joy_b[7]  ),
    .power_out  ( power_b    )
);

// IN1/IN2 button bits: 2-button layout bit4=Shot, bit5=Missile;
// 3-button (Life Force JP) bit4=Power-up, bit5=Shot, bit6=Missile.
// Pocket X (joystick[6]) asserts Shot and Missile together in both.
assign in1 = { dipsw_eff[19],
               btn3 ? missile_a : 1'b0,
               btn3 ? shot_a : missile_a,
               btn3 ? (power_a | konami_power_a) : shot_a,
               ~joy_a[2], ~joy_a[3], ~joy_a[0], ~joy_a[1] };
assign in2 = { 1'b0,
               btn3 ? missile_b : 1'b0,
               btn3 ? shot_b : missile_b,
               btn3 ? (power_b | konami_power_b) : shot_b,
               ~joy_b[2], ~joy_b[3], ~joy_b[0], ~joy_b[1] };

// No stage-select bypass (Syl, 2026-12-27: remove the fabricated
// bypass everywhere, keep Start Stage): changing Start Stage/Loop
// reboots to the original title/attract, coin and Start are manual,
// the chosen stage applies at game start.

jtsala_konami u_konami(
	.rst        ( rst_int    ),
	.clk        ( clk        ),
	.pxl_cen    ( pxl_cen    ),
	.frame_tick ( frame_tick ),
	.enable     ( konami_on & in_game & dip_pause &
	              dipsw_eff[18] & service ),
	.hold_timer ( paused_r   ),
	.rearm_a    ( rearm_a    ),
	.rearm_b    ( rearm_b    ),
	.joy_a      ( joy_a      ),
	.joy_b      ( joy_b      ),
	.owned_a    ( owned_a    ),
	.owned_b    ( owned_b    ),
	.opt_count  ( opt_count  ),
	.grant      ( inj_grant  ),
	.inj_active ( inj_active ),
	.inj_addr   ( inj_addr   ),
	.inj_data   ( inj_data   ),
	.inj_we     ( inj_we     ),
	.power_a    ( konami_power_a ),
	.power_b    ( konami_power_b ),
	.triggered  (            ),
	.snd_req    ( konami_snd_req    ),
	.suppress_55( konami_suppress_55 )
);

// Success sound on the main->sound link: transparent unless a
// pause confirmation is injected or the resumed grant's own
// activation bytes are being filtered (see jtsala_konami.v).
jtsala_konami_snd u_konami_snd(
	.rst         ( rst_int            ),
	.clk         ( clk                ),
	.req         ( konami_snd_req     ),
	.menu_closed ( dip_pause          ),
	.frame_tick  ( frame_tick         ),
	.suppress_55 ( konami_suppress_55 ),
	.sndcode_in  ( main_sndcode       ),
	.sndint_in   ( main_sndint        ),
	.sndcode_out ( sndcode            ),
	.sndint_out  ( sndint             ),
	.snd_window  ( snd_window         )
);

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

	.sndcode             ( main_sndcode     ),
	.sndint              ( main_sndint      ),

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
	.small_hitbox        ( small_hitbox      ),
	.invincible          ( invincible        ),
	.dip_pause           ( game_run         ),
	.in_game             ( in_game          ),
	.in_play             ( in_play          ),
	.rearm_a             ( rearm_a          ),
	.rearm_b             ( rearm_b          ),
	.owned_a             ( owned_a          ),
	.owned_b             ( owned_b          ),
	.opt_count           ( opt_count        ),
	.inj_grant           ( inj_grant        ),
	.inj_active          ( inj_active       ),
	.inj_addr            ( inj_addr         ),
	.inj_data            ( inj_data         ),
	.inj_we              ( inj_we           ),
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
assign red   = paused_r ? dim75(red_raw)   : red_raw;
assign green = paused_r ? dim75(green_raw) : green_raw;
assign blue  = paused_r ? dim75(blue_raw)  : blue_raw;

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
// Salamander sound board (Z80 + YM2151 + K007232 + VLM5030). Its main-side
// interface is the level pair sndcode[7:0] / sndint driven by u_main above
// -- see the contract note in jtsala_main.v. The board reads its ROM, the
// VLM5030 voice ROM and the K007232 sample ROM through the mem.yaml SDRAM
// buses and exposes the ym / pcm / vlm channels to the framework mixer.
// ---------------------------------------------------------------------------

jtsala_sound u_sound(
	.clk              ( clk               ),
	.rst              ( rst_int           ),
	.cen_3p5          ( cen_3p5 & ~snd_mute  ),
	.cen_1p7          ( cen_1p7 & ~snd_mute  ),
	.cpu_cen          ( sndcpu_cen & ~snd_mute ),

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

	.ym_l             ( ym_l_raw          ),
	.ym_r             ( ym_r_raw          ),
	.pcm_l            ( pcm_l_raw         ),
	.pcm_r            ( pcm_r_raw         ),
	.vlm              ( vlm_raw           ),

	.debug_bus        ( debug_bus         ),
	.st_dout          ( st_sound          )
);

endmodule
