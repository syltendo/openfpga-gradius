/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

This core is available for hardware compatible with MiSTer.
Other FPGA systems may be supported by the time you read this.
This work is not mantained by the MiSTer project. Please contact the
core authors for issues and updates.

(c) LMN-san, OScherler, Raki 2020–2026.
SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
SPDX-License-Identifier: GPL-3.0-only
Project edit date: 2026-11-08.

The authors do not endorse or participate in illegal distribution
of copyrighted material. This work can be used with legally
obtained ROM dumps of games or with homebrew software for
the arcade platform.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

//================================================================================
//  Salamander Main Module (68000 CPU board minus audio, GX587 board)
//
//  Adapted from Salamander_cpu.v of the MiSTer Salamander core onto the
//  jtframe shell contract of the Nemesis main: fx68k clock enables,
//  DTACK flip-flops and the SDRAM main bus follow the Nemesis pattern.
//  The CPU map and latch semantics follow MAME's salamand_map and
//  INPUT_PORTS(salamand) in doc/nemesis.cpp.
//
//  Sound link contract (consumed by the sound board, next stage):
//    sndcode[7:0]  level: last byte written to the sound latch (0x0C0001)
//    sndint        level: outlatch bit 3 (sound_irq); the sound board
//                  edge-detects the rising edge to interrupt its Z80
//================================================================================

`default_nettype none

module jtsala_main
(
    input         rst,
    input         clk,
    input         pxl_cen,
    input         cen_9,
    input         vblank,       // Existing preLVBL_n polarity: high while blank.
    input         v256,         // 256V / frame-parity signal from the video board.
    input         clk6,         // Physical 6 MHz clock level, not an enable.
    input         h1_n,
    input         h2,

    output        chacs_n,
    output        rw_n,
    output        uds_n,
    output        lds_n,
    output        inter_non,
    output        resolution_288_256,
    output        vflip,
    output        hflip,
    output        objram_n,
    output        vcs2,
    output        vcs1,
    output        vzcs,

    output [18:1] main_addr,
    output        main_cs,      // Active high SDRAM request.
    input  [15:0] main_data,
    input         main_ok,

    output [ 7:0] sndcode,
    output        sndint,

    output [15:1] video_addr,
    input  [15:0] video_din,    // Data entering main from the video bus.
    output [15:0] video_dout,   // Data driven from main onto the video bus.
    output [11:1] pal_cpu_addr,
    output [15:0] pal_cpu_din,
    output [ 1:0] pal_cpu_we,
    input  [15:0] pal_cpu_dout,
    input  [15:0] pal_video_dout,

    output reg [ 4:0] red,
    output reg [ 4:0] green,
    output reg [ 4:0] blue,

    input  [ 7:0] in0,          // Active-high input bytes, MAME layout,
    input  [ 7:0] in1,          // assembled in the game shell.
    input  [ 7:0] in2,
    input  [23:0] dipsw,        // [7:0]=DIPSW1 (SW1), [15:8]=DIPSW2 (SW2)
    input  [ 2:0] start_stage,  // Start Stage select: 0 = stage 1 .. 5 = stage 6
    input  [ 1:0] start_loop,   // Start Loop select:  0 = loop 1 .. 3 = loop 4
    input         small_hitbox, // Hitbox=Small: 1 = ship half-size 1/1 (stock 4/5)
    input         invincible,   // Hitbox=Invincible: 1 = ship flag bit 6 held clear in game
    input         dip_pause,
    // Konami Code (Life Force (Japan) only, jtsala_konami in the
    // shell): game state tracking + borrowed work-RAM high lane.
    output        in_game,
    output        in_play,    // main state 7 / substate 4: real gameplay only
    output        rearm_a,
    output        rearm_b,
    output [ 7:0] owned_a,
    output [ 7:0] owned_b,
    output [ 7:0] opt_count,
    output        inj_grant,
    input         inj_active,
    input  [13:0] inj_addr,
    input  [ 7:0] inj_data,
    input         inj_we,

    input  [ 7:0] debug_bus,
    output [ 7:0] st_dout,
    input  [ 3:0] ioctl_addr
    `ifdef JTFRAME_IOCTL_RD
    , output [ 7:0] ioctl_din
    `endif
);

// ---------------------------------------------------------------------------
// Signals
// ---------------------------------------------------------------------------

// clock enables
reg         cpu_cen, cpu_cenb;

// address and data buses
wire        as_n, rnw, vpa_n;
wire        cpu_halt_n;
wire        ram_lo_we, ram_hi_we, video_cs_n;
reg         dtack_n;
reg  [ 2:0] ipl_n;
wire        dtack_other_n, dtack_vzure_objram_n, dtack_vram_chara_n;
wire        lanes_idle, clk6_1h_2h;
wire [23:1] cpu_addr;
wire [15:0] cpu_dout;
reg  [15:0] cpu_din;
wire [ 7:0] ram_hi_dout, ram_lo_dout;
// Hitbox substitution window (declared here for the read mux
// below; driven by the $80047 new-game/game-over writes in
// the Start Stage section): armed from new game to game
// over, so attract/demo reads stock in every Hitbox mode.
reg         hitbox_armed;
reg  [ 7:0] io_byte;

// chip selects (video selects are active low, as on the Nemesis board)
wire        prog_cs_n, data_cs_n, rom_cs_n, workram_cs_n, palram_cs_n,
            syscfg_cs, io0_cs, io1_cs,
            chara, vzure, vramcs1, vramcs2, objram;
wire        vzcs_objram_n, vram_chara_n;
wire        dipsw1_rd, io1_rd;

// system latches and sound latch (byte-wide, see MAME salamand_map)
reg  [ 7:0] outlatch, intlatch, soundlatch;
wire        syscfg_wr, sndlatch_wr;

// interrupts: intlatch bit 0 enables the vblank IRQ (level 2), bit 1 the
// frame-parity / 256V IRQ (level 1) -- MiSTer Salamander_cpu assignment.
// MAME names the same bits irq1/irq2 but only generates the vblank IRQ
// (level 1) for salamand; the game only ever sets bit 0 (ori.w #1 on the
// latch shadow) and acks by clearing both bits, so bit 0 must be vblank.
// The previous hybrid (bit 0 = 256V, bit 1 = vblank) gave the game a
// 30 Hz frame-parity IRQ instead of the 60 Hz vblank IRQ.
wire        irq1_en, irq2_en;
reg         vblank_z, v256_z;
reg         irq1_pending, irq2_pending;

`ifndef NOMAIN

// Combinational wiring
assign video_cs_n = &{ objram, vzure, vramcs1, vramcs2, chara };
assign ram_lo_we = &{ ~workram_cs_n, ~rnw, ~lds_n };
assign ram_hi_we = &{ ~workram_cs_n, ~rnw, ~uds_n };
assign cpu_halt_n = ~rst;
assign lanes_idle = &{ lds_n, uds_n };
assign clk6_1h_2h = ~|{ clk6, ~h1_n, h2 };
assign vpa_n = |{ ~cpu_addr[23], as_n };
// The CPU map and the SDRAM download layout are congruent (program at
// 0x000000, data ROM at 0x040000 in both), so the word address passes
// through unchanged.
assign main_addr = cpu_addr[18:1];
assign main_cs = ~prog_cs_n | ~data_cs_n;
assign rom_cs_n = &{ prog_cs_n, data_cs_n };
assign vzcs_objram_n = &{ vzure, objram };
assign vram_chara_n = &{ vramcs1, vramcs2, chara };

// ---------------------------------------------------------------------------
// Inputs / Outputs
// ---------------------------------------------------------------------------

// chip select outputs to video
assign chacs_n      = chara;
assign vzcs         = vzure;
assign vcs1         = vramcs1;
assign vcs2         = vramcs2;
assign objram_n     = objram;

// address and data to video
assign rw_n         = rnw;
assign video_addr = cpu_addr[15:1];
assign video_dout = cpu_dout;

// Salamander has no interlace or 288-line latch bit (the MiSTer core ties
// its video's H288 input low as well).
assign inter_non = 1'b0;
assign resolution_288_256 = 1'b0;

// ---------------------------------------------------------------------------
// System latches (0x0A0000-0x0AFFFF, byte-wide -- "direct latch instead
// of 74259" per MAME). Even byte (UDS) is the outlatch, odd byte (LDS)
// the intlatch. Writes are qualified with ~rnw; Salamander_cpu latches
// on the strobes alone, which would also capture read cycles.
// ---------------------------------------------------------------------------

assign syscfg_wr = syscfg_cs & ~rnw;

always @(posedge clk) begin
    if( rst ) begin
        outlatch <= 8'h00;
        intlatch <= 8'h00;
    end else begin
        if( syscfg_wr & ~uds_n ) outlatch <= cpu_dout[15:8];
        if( syscfg_wr & ~lds_n ) intlatch <= cpu_dout[7:0];
    end
end

// outlatch bit 3 is sound_irq: a level, edge-detected by the sound board.
assign sndint = outlatch[3];
// coin lockouts (outlatch bits 1, 2) have no consumer, as in the
// MiSTer core.

// intlatch bits 2, 3 are the screen flips (MAME gfx_flipx / gfx_flipy).
assign hflip = intlatch[2];
assign vflip = intlatch[3];

// ---------------------------------------------------------------------------
// Sound latch (write at 0x0C0001, low byte)
// ---------------------------------------------------------------------------

assign sndlatch_wr = io0_cs & ( cpu_addr[2:1] == 2'd0 ) & ~rnw & ~lds_n;

always @(posedge clk) begin
    if( rst ) soundlatch <= 8'h00;
    else if( sndlatch_wr ) soundlatch <= cpu_dout[7:0];
end

assign sndcode = soundlatch;

// ---------------------------------------------------------------------------
// Interrupts
//
// Pending flags follow Salamander_cpu: a flag is set by its source edge
// while enabled, and held cleared while its enable bit is low (the game
// acknowledges by writing the latch). Sources: vblank rising edge for
// IRQ2 (intlatch bit 0), 256V (frame parity) rising edge for IRQ1
// (intlatch bit 1).
// ---------------------------------------------------------------------------

assign irq2_en = intlatch[0];
assign irq1_en = intlatch[1];

always @(posedge clk) begin
    if( rst ) begin
        vblank_z     <= 1'b0;
        v256_z       <= 1'b0;
        irq1_pending <= 1'b0;
        irq2_pending <= 1'b0;
    end else begin
        vblank_z <= vblank;
        v256_z   <= v256;
        if( ~irq2_en ) irq2_pending <= 1'b0;
        else if( vblank & ~vblank_z ) irq2_pending <= 1'b1;
        if( ~irq1_en ) irq1_pending <= 1'b0;
        else if( v256 & ~v256_z ) irq1_pending <= 1'b1;
    end
end

always @(*) begin
    if( irq2_pending & dip_pause )
        ipl_n = 3'b101;   // level 2
    else if( irq1_pending & dip_pause )
        ipl_n = 3'b110;   // level 1
    else
        ipl_n = 3'b111;
end

// ---------------------------------------------------------------------------
// CPU Clock Enables
// ---------------------------------------------------------------------------

// generate enPhi1 and enPhi2 for fx68k by advancing and delaying 9 MHz clock by 1 48 MHz clock
always @(posedge clk ) begin
	reg cpu_cen_dly;

	cpu_cen  <= cen_9;
	cpu_cen_dly <= cpu_cen;
	cpu_cenb <= cpu_cen_dly;
end

// ---------------------------------------------------------------------------
// CPU Data Bus Input
// ---------------------------------------------------------------------------

// IO1 read mux (IN0 / IN1 / IN2 / DIPSW2 by word address)
always @(*) begin
	case( cpu_addr[2:1] )
		2'd0: io_byte = in0;
		2'd1: io_byte = in1;
		2'd2: io_byte = in2;
		2'd3: io_byte = dipsw[15:8];
	endcase
end

assign dipsw1_rd = io0_cs & ( cpu_addr[2:1] == 2'd1 );
assign io1_rd = io1_cs;

// NOTE: dipsw1_rd / io1_rd are active-HIGH, unlike the _n chip selects
// above them. They must not sit in the case(1'b0) mux as-is: that mux
// matches the first signal that is 0, so an active-high read strobe
// matched precisely when it was NOT selected, and every IN0/IN1/DSW
// read returned dipsw[7:0] (DSW0 read returned in1). That was the
// root cause of dead DIP settings, dead coin/start and silent attract
// on hardware, proven by the full-sim IO-read log (din=fff0 for IN0
// while in0=60). Invert them into the mux instead.
// Hitbox read-side substitution (live, 2026-12-29): the ship
// half-size word ($80516 P1 / $80546 P2) reads $0101 in
// Small and the ship flag byte ($80500 / $80530) reads with
// bit 6 clear in Invincible, while a game is running
// (hitbox_armed). Substituting on READ, not on the spawn
// write as before, makes a Core Settings change apply to
// the current life at once -- write-side substitution only
// landed at the next spawn/respawn write, which on hardware
// read as "Hitbox does not work live" (Syl) while Weapon
// Assist, combinational on the inputs, applied instantly.
// Stored RAM always holds the program's own values ($0405,
// flag $47/$57 alive, $07/$17 entry), so returning to
// Normal restores stock reads just as fast, and attract
// (disarmed) is stock in every mode. Byte reads ride the
// same word lanes, so half-size/flag byte loads are covered.
// Detail and measurements in the Hitbox section below.
wire ship_size_rd = cpu_addr == 23'h4028b | cpu_addr == 23'h402a3;
wire ship_flag_rd = cpu_addr == 23'h40280 | cpu_addr == 23'h40298;
wire [15:0] ram_dout_sub =
    hitbox_armed & small_hitbox & ship_size_rd ? 16'h0101 :
    hitbox_armed & invincible & ship_flag_rd ?
        { ram_hi_dout & 8'hbf, ram_lo_dout } :
        { ram_hi_dout, ram_lo_dout };

always @(*) begin
	case( 1'b0 )
		rom_cs_n:       cpu_din = main_data;
		workram_cs_n:   cpu_din = ram_dout_sub;
		palram_cs_n:    cpu_din = { 8'hff, cpu_addr[1] ? pal_cpu_dout[7:0] : pal_cpu_dout[15:8] };
		video_cs_n:     cpu_din = video_din;
		~dipsw1_rd:     cpu_din = { 8'hff, dipsw[7:0] };
		~io1_rd:        cpu_din = { 8'hff, io_byte };
		default:        cpu_din = 16'hffff;
	endcase
end

// ---------------------------------------------------------------------------
// dtack_n Generation
//
// ROM waits for the SDRAM, scroll/object RAM follow the 1H-timed path,
// video/char RAM the slower path. Everything else (work RAM, palette,
// latches, IO) is zero-wait, combinational from the data strobes, as in
// MiSTer Salamander_cpu (dtack = uds_n & lds_n for ROM/RAM/latches/IO)
// and MAME (no wait states). This path previously used a clk6-clocked
// flop copied from the Nemesis/GX400 schematic: DTACK then asserted
// 0-8 master clocks after the strobes and roughly a third of RAM/IO
// accesses took an extra wait state, stealing CPU time and making the
// game's authentic marginal slowdown much worse on Pocket. BRAM read
// data is registered with the address valid from S0, so it is ready
// before the CPU samples it; IO/latch reads are combinational.
// dtack_other_n also feeds the video/char flop below, matching MiSTer
// dtack2_pre = dtack0.
// ---------------------------------------------------------------------------

assign dtack_other_n = lanes_idle;

always @(*) begin
	case( { rom_cs_n, vzcs_objram_n, vram_chara_n } )
		3'b011:  dtack_n = ( lanes_idle | ~main_ok ); // ROM (add ROM OK signal to wait for SDRAM ready)
		3'b101:  dtack_n = dtack_vzure_objram_n;      // scroll or object RAM
		3'b110:  dtack_n = dtack_vram_chara_n;        // video/color or char RAM
		default: dtack_n = dtack_other_n;
	endcase
end

// ---------------------------------------------------------------------------
// Start Stage / Start Loop substitution (Core Settings, interact
// ids 22/23; dipsw bits [24:22] / [26:25] decoded in the game
// shell, active-high, 0 = stage 1 / loop 1 = stock).
//
// Verified in 68000 simulation on all five versions (same RAM
// addresses everywhere): the stage byte $80044 (0-5 = stages 1-6,
// 6 = loop-complete sentinel, 7 = title) and the loop byte
// $801e4 (0 = loop 1) are cleared by consecutive game-init
// substeps before stage setup reads them, and everything (char
// upload, rank tables, orientation, terrain streaming) derives
// from those two bytes at setup time -- no preload fixups are
// needed, unlike Gradius. So substituting the two clear-writes
// is the whole feature.
//
// Arming: a write of 1 to the in-game flag $80047 happens only
// on a new game start (P1 or P2 first, including start during
// the game-over countdown, which is a new game). Attract/demo
// (which also executes both clears), join-in, buy-in lives and
// stage/loop transitions never write it, so they behave exactly
// as stock and keep the current stage/loop. After arming, the
// first clr.b of $80044 (init sub0) takes the selected stage,
// then the clr.b of $801e4 (init sub1) takes the selected loop
// and disarms. A write of 0 to $80047 (game over) disarms as a
// safety net. Stage 6 selected still completes into the ending
// and loop+1 naturally (no failback). cpu_addr is the byte
// address >> 1; even bytes ride the hi lane (UDS), odd the lo
// lane (LDS).
// ---------------------------------------------------------------------------

wire workram_wr = ~workram_cs_n & ~rnw;
wire arm_wr     = workram_wr & ~lds_n &
                  cpu_addr == 23'h40023 & cpu_dout[7:0] == 8'd1; // $80047 = 1
wire disarm_wr  = workram_wr & ~lds_n &
                  cpu_addr == 23'h40023 & cpu_dout[7:0] == 8'd0; // $80047 = 0
wire stage_wr   = workram_wr & ~uds_n & lds_n &
                  cpu_addr == 23'h40022 & cpu_dout[15:8] == 8'd0; // clr.b $80044
wire loop_wr    = workram_wr & ~uds_n & lds_n &
                  cpu_addr == 23'h400f2 & cpu_dout[15:8] == 8'd0; // clr.b $801e4

reg stage_armed;
reg stage_done;
reg loop_sub_hold;
// hitbox_armed is declared with the bus signals above (the
// read mux needs it) and driven here with the stage arming.
always @(posedge clk) begin
    if( rst ) begin
        stage_armed   <= 1'b0;
        stage_done    <= 1'b0;
        loop_sub_hold <= 1'b0;
        hitbox_armed  <= 1'b0;
    end else begin
        if( arm_wr ) begin
            stage_armed <= 1'b1;
            stage_done  <= 1'b0;
            hitbox_armed <= 1'b1;
        end else if( disarm_wr ) begin
            stage_armed <= 1'b0;
            stage_done  <= 1'b0;
            hitbox_armed <= 1'b0;
        end else if( stage_armed & stage_done & loop_wr ) begin
            stage_armed <= 1'b0;
        end
        if( stage_armed & stage_wr )
            stage_done <= 1'b1;

        // A 68000 write strobe spans several clk cycles and the
        // RAM writes on every one of them. The stage substitution
        // needs no hold (still armed across its strobe), but the
        // loop substitution disarms, so keep substituting until
        // the loop write strobe ends; otherwise its later cycles
        // would overwrite the loop with the stock clear value 0.
        if( stage_armed & stage_done & loop_wr )
            loop_sub_hold <= 1'b1;
        else if( ~loop_wr )
            loop_sub_hold <= 1'b0;
    end
end

// Clamp the stage select to 0-5: 6 is the loop-complete sentinel
// and 7 the title screen (the interact list only offers 1-6).
wire [2:0] start_stage_clamped = start_stage > 3'd5 ? 3'd0 : start_stage;
wire stage_sub = stage_armed & stage_wr;
wire loop_sub  = loop_wr & (loop_sub_hold | (stage_armed & stage_done));
// Hitbox=Small (interact id 26, status[18] active-high, live):
// at ship spawn the program writes half-size word $0405 to
// $80516 (P1) / $80546 (P2), same in all five versions
// (sim-verified 2026-12-22). Reads of that word return $0101
// while a game is running (hitbox_armed, set by the same
// $80047=1 new-game write that arms Start Stage, cleared at
// game over; substitution in the read mux above), so the
// attract/demo ship keeps stock size and a live change
// applies to the current life at once. Measured 2026-12-26
// (real collision routine,
// all five versions): first byte is the horizontal half-width,
// second byte the full vertical height, so $0101 is a 2x1 px
// continuous box (point target kills at dx -1..+1, dy 0..+1;
// stock $0405 is 8x5, dx -4..+4, dy -2..+3). Applies via the
// ship-vs-grid routine to enemies, bullets and large objects
// alike; capsule pickup (fixed 32x32), terrain, Options and
// Force Field are untouched.
// (Read-side substitution wires are with the CPU read mux.)
// Hitbox=Invincible (interact id 26, status[19] active-high, live, in
// shell): the ship object flag byte ($80500 P1 / $80530 P2)
// bit 6 is the program's own respawn protection -- alive
// flags are $47/$57, entry/respawn flags $07/$17 with bit 6
// clear until the respawn timer sets it. Both death gates
// check that bit (68000 sim, all five versions): the
// ship-vs-grid collision (enemies, bullets, large objects /
// boss parts) only writes the $66 death flag when bit 6 is
// set, and the alive ship handler only calls the terrain
// routine when bit 6 is set. Clearing bit 6 on every CPU
// read of the two ship flag bytes while a game is running
// (same hitbox_armed window as Small: new game to game over,
// attract/demo and Service Mode untouched) therefore keeps
// both ships in respawn protection for the whole game, coop
// included, from the moment the setting changes. Capsule
// pickup is a separate proximity routine and the Force
// Field grant/shield state do not read the bit, so both
// stay intact; the target of a would-be hit is not consumed
// either. Stored RAM keeps the program's flag, so Normal
// reads stock again immediately. (Read wires: CPU read mux.)
wire [15:0] ram_din = loop_sub  ? { 6'b0, start_loop, cpu_dout[7:0] } :
                      stage_sub ? { 5'b0, start_stage_clamped, cpu_dout[7:0] } :
                                  cpu_dout;

// Konami Code state tracking. in_game follows the $80047 flag
// writes (1 = new game, 0 = game over); the owned-equipment bytes
// ($80389 player 1 / $803c9 player 2, odd = low lane) and the
// shared Option count ($800ae, even = high lane) are shadowed
// from CPU writes. A write of 0 to an owned byte is the death
// strip (68000 sim 2026-12-26, pc $66c2) and re-arms that
// player's once-per-life allowance; new game and game over
// re-arm both. The grant FSM borrows the RAM high lane only
// while the CPU is not accessing the work RAM.
reg        in_game_r;
reg [ 7:0] owned_a_r, owned_b_r, opt_count_r;
assign in_game   = in_game_r;
// Weapon Assist window: shadow the program main state $80003
// and substate $80005 (same addresses and values in all five
// versions, Musashi-verified 2026-12-29 through game over).
// Real gameplay is state 7 / substate 4 only; init is 7/0-3,
// the ending/game-over sequence (continue countdown and name
// entry) is 7/5 with $80047 still 1, attract/ranking/title/
// demo are states 0-6. Turbo pulses only in_play, so holding
// Shot/Missile at the Game Over name entry or in attract reads
// as a plain steady press (Syl, 2026-12-29: name entry was
// hard with turbo). Odd bytes: low lane of $80002/$80004 words.
reg [ 7:0] main_state_r, sub_state_r;
assign in_play   = main_state_r == 8'd7 & sub_state_r == 8'd4;
wire main_state_wr = workram_wr & ~lds_n & cpu_addr == 23'h40001; // $80003
wire sub_state_wr  = workram_wr & ~lds_n & cpu_addr == 23'h40002; // $80005
assign owned_a   = owned_a_r;
assign owned_b   = owned_b_r;
assign opt_count = opt_count_r;
assign inj_grant = workram_cs_n;
wire owned_a_wr = workram_wr & ~lds_n & cpu_addr == 23'h401c4; // $80389
wire owned_b_wr = workram_wr & ~lds_n & cpu_addr == 23'h401e4; // $803c9
wire opt_wr     = workram_wr & ~uds_n & cpu_addr == 23'h40057; // $800ae
assign rearm_a = arm_wr | disarm_wr |
                 (owned_a_wr & cpu_dout[7:0] == 8'd0);
assign rearm_b = arm_wr | disarm_wr |
                 (owned_b_wr & cpu_dout[7:0] == 8'd0);
always @(posedge clk) begin
    if( rst ) begin
        in_game_r   <= 1'b0;
        main_state_r <= 8'd0;
        sub_state_r  <= 8'd0;
        owned_a_r   <= 8'd0;
        owned_b_r   <= 8'd0;
        opt_count_r <= 8'd0;
    end else begin
        if( arm_wr )    in_game_r <= 1'b1;
        if( disarm_wr ) in_game_r <= 1'b0;
        if( main_state_wr ) main_state_r <= cpu_dout[7:0];
        if( sub_state_wr )  sub_state_r  <= cpu_dout[7:0];
        if( owned_a_wr ) owned_a_r <= cpu_dout[7:0];
        if( owned_b_wr ) owned_b_r <= cpu_dout[7:0];
        if( opt_wr )     opt_count_r <= cpu_dout[15:8];
    end
end

// ---------------------------------------------------------------------------
// Instances
// ---------------------------------------------------------------------------

jtsala_palram_if u_palram_if(
	.cpu_addr ( cpu_addr[12:1] ),
	.cpu_din  ( cpu_dout       ),
	.cs_n     ( palram_cs_n    ),
	.rnw      ( rnw            ),
	.lds_n    ( lds_n          ),
	.pal_addr ( pal_cpu_addr ),
	.pal_din  ( pal_cpu_din  ),
	.pal_we   ( pal_cpu_we   )
);

jtsala_68k_addr_dec u_addr_dec(
	.as_n           ( as_n           ),
	.cpu_addr       ( cpu_addr       ),

	.prog_cs_n      ( prog_cs_n      ),
	.data_cs_n      ( data_cs_n      ),
	.workram_cs_n   ( workram_cs_n   ),
	.palram_cs_n    ( palram_cs_n    ),
	.syscfg_cs      ( syscfg_cs      ),
	.io0_cs         ( io0_cs         ),
	.io1_cs         ( io1_cs         ),
	.chara          ( chara          ),
	.vzure          ( vzure          ),
	.vramcs1        ( vramcs1        ),
	.vramcs2        ( vramcs2        ),
	.objram         ( objram         )
);

jtframe_ff u_17e_bottom(
	.rst     ( rst               ),
	.clk     ( clk               ),
	.cen     ( 1'b1                ),
	.sigedge ( h1_n              ),
	.set     ( lanes_idle               ),
	.clr     ( 1'b0                ),
	.din     ( lanes_idle               ),
	.q       ( dtack_vzure_objram_n ),
	.qn      (                     )
);

jtframe_ff u_18f(
	.rst     ( rst             ),
	.clk     ( clk             ),
	.cen     ( 1'b1              ),
	.sigedge ( clk6_1h_2h        ),
	.set     ( lanes_idle             ),
	.clr     ( 1'b0              ),
	.din     ( dtack_other_n      ),
	.q       ( dtack_vram_chara_n ),
	.qn      (                   )
);

// ** 2 x CMOS SRAM, 32 KB work RAM total **
// ** (byte lanes split by UDS/LDS, as on the PCB) **

jtframe_ram #( .AW(14) ) u_ram_lo(
	.clk    ( clk                        ),
	.cen    ( 1'b1                         ),
	.addr   ( cpu_addr[14:1]               ),
	.data   ( ram_din[ 7:0]                ),
	.we     ( ram_lo_we ),
	.q      ( ram_lo_dout                  )
);

jtframe_ram #( .AW(14) ) u_ram_hi(
	.clk    ( clk                        ),
	.cen    ( 1'b1                         ),
	.addr   ( inj_active ? inj_addr : cpu_addr[14:1] ),
	.data   ( inj_active ? inj_data : ram_din[15:8]   ),
	.we     ( ram_hi_we | (inj_active & inj_we)       ),
	.q      ( ram_hi_dout                  )
);

fx68k u_cpu(
	.clk        ( clk       ), // input - 48 MHz
	.extReset   ( rst       ), // input - active high (real 68k reset is active low)
	.pwrUp      ( rst       ), // input
	.enPhi1     ( cpu_cen        ), // input
	.enPhi2     ( cpu_cenb       ), // input
	.HALTn      ( cpu_halt_n ), // input

	// Buses
	.eab        ( cpu_addr    ), // output
	.iEdb       ( cpu_din     ), // input
	.oEdb       ( cpu_dout    ), // output

	.eRWn       ( rnw         ), // output
	.LDSn       ( lds_n       ), // output
	.UDSn       ( uds_n       ), // output
	.ASn        ( as_n        ), // output
	.VPAn       ( vpa_n       ), // input

	.BERRn      ( 1'b1        ), // input

	// Bus arbitration
	.BRn        ( 1'b1        ), // input
	.BGACKn     ( 1'b1        ), // input

	.DTACKn     ( dtack_n      ), // input
	.IPL0n      ( ipl_n[0]    ), // input
	.IPL1n      ( ipl_n[1]    ), // input
	.IPL2n      ( ipl_n[2]    ), // input

	// Unused
	.BGn        (             ), // output
	.FC0        (             ), // output
	.FC1        (             ), // output
	.FC2        (             ), // output
	.oRESETn    (             ), // output
	.oHALTEDn   (             ), // output
	.VMAn       (             ), // output
	.E          (             )  // output
);

assign st_dout = debug_bus[1:0] == 2'd0 ? outlatch :
                 debug_bus[1:0] == 2'd1 ? intlatch : 8'd0;

`else

// NOMAIN scene runs: keep every output at its idle level.
assign cpu_addr = 23'd0;
assign cpu_dout = 16'd0;
assign chacs_n      = 1'b1;
assign objram_n     = 1'b1;
assign vcs1         = 1'b1;
assign vcs2         = 1'b1;
assign vzcs         = 1'b1;
assign rw_n         = 1'b1;
assign uds_n        = 1'b1;
assign lds_n        = 1'b1;
assign inter_non    = 1'b0;
assign resolution_288_256 = 1'b0;
assign hflip        = 1'b0;
assign vflip        = 1'b0;
assign video_addr = 15'd0;
assign video_dout = 16'd0;
assign main_cs       = 1'b0;
assign main_addr     = 18'd0;
assign sndcode      = 8'd0;
assign sndint       = 1'b0;
assign pal_cpu_addr = 11'd0;
assign pal_cpu_din  = 16'd0;
assign pal_cpu_we   = 2'b00;
assign st_dout      = 8'd0;
assign in_game      = 1'b0;
assign in_play      = 1'b0;
assign rearm_a      = 1'b0;
assign rearm_b      = 1'b0;
assign owned_a      = 8'd0;
assign owned_b      = 8'd0;
assign opt_count    = 8'd0;
assign inj_grant    = 1'b0;

`endif

`ifdef JTFRAME_IOCTL_RD
// Latch state is not part of the ioctl save/restore set yet (the Nemesis
// LS259 MMR modules do not match Salamander's byte-wide latches).
assign ioctl_din = 8'd0;
`endif

always @( posedge clk ) if( pxl_cen ) begin
	red   <= pal_video_dout[4:0];
	green <= pal_video_dout[9:5];
	blue  <= pal_video_dout[14:10];
end

endmodule
