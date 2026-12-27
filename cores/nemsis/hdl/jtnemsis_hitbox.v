/*

Gradius Pocket addition (fork-only, not upstream): Small Hitbox.

Unlike Salamander, whose ship object carries a half-size word in
work RAM, Gradius/Nemesis hard-codes the ship collision window as
immediate constants in the program. The ship-vs-enemy/bullet
routine (Nemesis 0xf8f6, same structure in World and in the
Japan program RAM) loads d5 = 0x800 (half window, 8 px) and
d1 = 0x1000 (window, 16 px) twice -- once for the enemy pools, once for the
enemy bullet pool -- and d5 = 0xc00 / d1 = 0x1800 for the large
object pool (24 px window). The enemy point must land in
x [ship_x+2, ship_x+18) and y [ship_y-8, ship_y+8) to kill the
ship: a 16x16 px window centred at (ship_x+10, ship_y), verified
pixel by pixel in 68000 simulation in all three versions.

Small Hitbox substitutes the immediate words on the CPU data bus
while a game is running: 0x800 -> 0x400 and 0x1000 -> 0x800
(8x8 px window, same centre; Syl hardware-tested 4x4 on
2026-12-27 and found it too easy), and 0xc00 -> 0xa00 and
0x1800 -> 0x1400 for the large object pool (20x20 px window,
same centre; Syl's call 2026-12-27 after identifying the pool
as the Moai heads, multi-sprite enemies and Big Core barrier
segments). The
substitution is keyed on the exact immediate address plus the
stock value, so the Nemesis and World address sets can share one
table: at each other's addresses the two programs hold different
words and the value check never matches. Japan executes from
program RAM, so its sites are RAM addresses; jp_mode selects
that table.

Arming mirrors the Salamander semantics. The setting is latched
at new-game (in-game flag 0x60042 / JP 0x70042 written with 1)
and at every ship spawn (state byte 0x60800 / JP 0x70800 written
with 1) while a game is running, so toggling it mid-life takes
effect at the next respawn, never mid-life, and attract/demo
keeps the stock window. Game over (flag written with 0) clears
it. Because the substitution is inert outside a running game,
the boot ROM checksum and the service-mode ROM test always read
the stock program -- patching the ROM itself would fail the
checksum (verified in simulation).

Terrain collision, capsule pickup, the Force Field absorb
routine and the boss body check use separate constants and are
untouched. The Konami Code grant does not respawn the ship, so
it does not change the latched size.

(c) 2026 Sylvain Joly.
SPDX-License-Identifier: GPL-3.0-only

*/

`default_nettype none

module jtnemsis_hitbox(
    input         rst,
    input         clk,
    input         small_on,     // Small Hitbox setting (dipsw bit 27, active-low)
    input         jp_mode,
    input         arm_wr,       // in-game flag written with 1 (new game)
    input         flag_clear_wr,// in-game flag written with 0 (game over/attract)
    input         spawn_wr,     // ship state byte written with 1 (spawn/respawn)
    input         rnw,          // CPU read cycle
    input  [23:1] cpu_addr,
    input  [15:0] din_raw,
    output [15:0] din,
    output        small_active
);

reg armed;
reg active;
assign small_active = active;

always @(posedge clk) begin
    if( rst ) begin
        armed  <= 1'b0;
        active <= 1'b0;
    end else if( flag_clear_wr ) begin
        armed  <= 1'b0;
        active <= 1'b0;
    end else begin
        if( arm_wr ) begin
            armed  <= 1'b1;
            active <= small_on;
        end else if( spawn_wr )
            active <= armed & small_on;
    end
end

// Immediate sites, word addresses (byte address >> 1). Each entry
// also checks the stock word, so a site can never fire on other
// data. Nemesis and World share the table (value check
// disambiguates); Japan has its own program-RAM sites.
reg [15:0] sub;
reg        hit;
always @(*) begin
    hit = 1'b0;
    sub = din_raw;
    if( active & rnw ) begin
        if( jp_mode ) begin
            case( cpu_addr )
                23'h0f8ce, 23'h0f939:
                    if( din_raw == 16'h0800 ) begin hit = 1'b1; sub = 16'h0400; end
                23'h0f8d0, 23'h0f93b:
                    if( din_raw == 16'h1000 ) begin hit = 1'b1; sub = 16'h0800; end
                23'h0f8f6:
                    if( din_raw == 16'h0c00 ) begin hit = 1'b1; sub = 16'h0a00; end
                23'h0f8f9:
                    if( din_raw == 16'h1800 ) begin hit = 1'b1; sub = 16'h1400; end
                default: ;
            endcase
        end else begin
            case( cpu_addr )
                // Nemesis: enemy pools, large pool, bullet pool
                23'h07c90, 23'h07cfb,
                // Nemesis (World): same three pairs
                23'h07b3c, 23'h07ba7:
                    if( din_raw == 16'h0800 ) begin hit = 1'b1; sub = 16'h0400; end
                23'h07c92, 23'h07cfd,
                23'h07b3e, 23'h07ba9:
                    if( din_raw == 16'h1000 ) begin hit = 1'b1; sub = 16'h0800; end
                23'h07cb8, 23'h07b64:
                    if( din_raw == 16'h0c00 ) begin hit = 1'b1; sub = 16'h0a00; end
                23'h07cbb, 23'h07b67:
                    if( din_raw == 16'h1800 ) begin hit = 1'b1; sub = 16'h1400; end
                default: ;
            endcase
        end
    end
end

assign din = hit ? sub : din_raw;

endmodule
