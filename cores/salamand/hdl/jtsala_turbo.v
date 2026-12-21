/*

Turbo Shot+Missile for the Salamander Pocket core.

While held is asserted (Turbo Shot+Missile setting On and Shot
and/or Missile held), assert the output for one
video frame out of every five. At the board's 60.606 Hz frame rate
that is a 12.12 Hz pulse train, aligned with the Gradius core's
Turbo Shot+Missile cadence (Syl, 2026-12-21). The first frame tick after the button
is pressed is active, so a press is not delayed by a free-running
divider phase. Releasing the button stops the output immediately.

This module deliberately knows nothing about the individual
buttons: the caller ANDs its output with the held Shot/Missile
lines only, never Power-up.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module jtsala_turbo(
    input  wire clk,
    input  wire rst,
    input  wire frame_tick,
    input  wire held,
    output wire active
);

reg       pulse_r;
reg       held_z;
reg [2:0] phase;

assign active = held & pulse_r;

always @(posedge clk) begin
    if( rst ) begin
        pulse_r <= 1'b0;
        held_z  <= 1'b0;
        phase   <= 3'd0;
    end else if( frame_tick ) begin
        held_z <= held;
        if( !held ) begin
            pulse_r <= 1'b0;
            phase   <= 3'd0;
        end else if( !held_z ) begin
            // First tick of a press: fire now, then stay quiet for
            // the next four frame ticks.
            pulse_r <= 1'b1;
            phase   <= 3'd1;
        end else begin
            pulse_r <= phase == 3'd0;
            phase   <= phase == 3'd4 ? 3'd0 : phase + 3'd1;
        end
    end
end

endmodule

`default_nettype wire
