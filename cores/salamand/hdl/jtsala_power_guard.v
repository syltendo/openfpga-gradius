/*

Power-up edge qualification for the Salamander Pocket core.

Syl hardware report 2026-12-21: with Turbo Shot+Missile On
(now Weapon Assist Both; the guard applies whenever either
turbo is on),
firing with X (Shot+Missile) also activated the Life Force
(Japan) power-up. The program spends the meter only on a
Power-up rising edge, so the Power-up line itself was asserting
alongside the combo (shared physical button via PocketOS remap,
or ghosting). The first guard suppressed Power-up for as long
as Turbo was On and X held, which also blocked a voluntary Y
press until X was released.

This guard qualifies the Power-up rising edge instead, per
logical player (instantiated after the Player 1 is pad swap,
so Lord British solo and docked coop are both covered):

- Weapon Assist Off: Power-up passes through unchanged.
- Y pressed while X is not held: allowed, and stays allowed
  while Y is held even if X is pressed afterwards (no second
  rising edge reaches the program, so no double spend).
- Y pressed after X has already been held for two video
  frames (~33 ms): a voluntary press, allowed immediately
  without releasing X.
- Y asserting together with X, or within the first two frames
  of X: the parasitic signature, blocked until Y is released.
  Releasing and re-pressing Y while X stays held then works,
  because X is by then older than two frames.

A ghost asserting more than two frames after X is
indistinguishable from a voluntary Y press; no input logic can
tell them apart without another signal.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module jtsala_power_guard(
    input  wire clk,
    input  wire rst,
    input  wire frame_tick,
    input  wire turbo_en, // either Weapon Assist turbo on
    input  wire combo,     // X (Shot+Missile), active high
    input  wire power_in,  // Y (Power-up), active high
    output wire power_out
);

reg       power_z;
reg       allowed;
reg [1:0] combo_age; // frames combo held, saturates at 2

assign power_out = turbo_en ? (power_in & allowed) : power_in;

always @(posedge clk) begin
    if( rst ) begin
        power_z   <= 1'b0;
        allowed   <= 1'b0;
        combo_age <= 2'd0;
    end else begin
        power_z <= power_in;
        if( !combo )
            combo_age <= 2'd0;
        else if( frame_tick && combo_age != 2'd2 )
            combo_age <= combo_age + 2'd1;
        if( !power_in )
            allowed <= 1'b0;
        else if( !power_z )
            // Rising edge of Y: qualify it once, then hold the
            // verdict until Y is released.
            allowed <= !turbo_en | !combo | (combo_age == 2'd2);
    end
end

endmodule

`default_nettype wire
