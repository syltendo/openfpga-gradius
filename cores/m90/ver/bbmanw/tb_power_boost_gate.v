// Unit test for power_boost_gate (in ../../hdl/m90.sv).
// Build: extract the module, then compile with iverilog:
//   sed -n '/^module power_boost_gate/,/^endmodule/p' \
//     ../../hdl/m90.sv > /tmp/gate.v
//   iverilog -o /tmp/tb_gate tb_power_boost_gate.v /tmp/gate.v
//   vvp /tmp/tb_gate
`timescale 1ns/1ps
module tb_power_boost_gate;
reg clk=0, reset_n=0, power_boost=1, unlimited_lives=0;
reg world_game=0, dyn_game=0, jpn_game=0, boot_done=0, credit_arm=0, credit_seen=0;
reg feat_wr_lo=0, feat_wr_hi=0;
reg [15:0] feat_addr=0;
reg [7:0] feat_lo=0, feat_hi=0;
wire boost_armed, flame_sub_lo, bombs_sub_lo, flame_sub_hi, bombs_sub_hi;
wire count_sub_lo, count_sub_hi, speed_sub_lo;
wire lives_sub_lo, lives_sub_hi;
wire [7:0] lives_sub_val;
integer errors=0;

power_boost_gate dut(
    .clk_sys(clk), .reset_n(reset_n), .power_boost(power_boost),
    .unlimited_lives(unlimited_lives),
    .world_game(world_game), .dyn_game(dyn_game), .jpn_game(jpn_game),
    .boot_done(boot_done), .credit_arm(credit_arm), .credit_seen(credit_seen),
    .feat_wr_lo(feat_wr_lo), .feat_wr_hi(feat_wr_hi),
    .feat_addr(feat_addr), .feat_lo(feat_lo), .feat_hi(feat_hi),
    .boost_armed(boost_armed),
    .flame_sub_lo(flame_sub_lo), .bombs_sub_lo(bombs_sub_lo),
    .flame_sub_hi(flame_sub_hi), .bombs_sub_hi(bombs_sub_hi),
    .count_sub_lo(count_sub_lo), .count_sub_hi(count_sub_hi),
    .speed_sub_lo(speed_sub_lo),
    .lives_sub_lo(lives_sub_lo), .lives_sub_hi(lives_sub_hi),
    .lives_sub_val(lives_sub_val));

always #5 clk = ~clk;

task tick; begin @(posedge clk); #1; end endtask
task wr_lo(input [15:0] a, input [7:0] v); begin
    feat_addr=a; feat_lo=v; feat_wr_lo=1; tick; feat_wr_lo=0;
end endtask
task wr_hi(input [15:0] a, input [7:0] v); begin
    feat_addr=a; feat_hi=v; feat_wr_hi=1; tick; feat_wr_hi=0;
end endtask
task check(input cond, input [8*48-1:0] name); begin
    if (!cond) begin errors=errors+1; $display("FAIL %0s", name); end
    else $display("ok   %0s", name);
end endtask
// combinational substitution probe: drive a write, sample, release
task probe_lo(input [15:0] a, input [7:0] v,
              input exp_flame, input exp_bombs,
              input [8*48-1:0] name); begin
    feat_addr=a; feat_lo=v; feat_wr_lo=1; #1;
    check(flame_sub_lo===exp_flame && bombs_sub_lo===exp_bombs, name);
    feat_wr_lo=0;
end endtask
task probe_hi(input [15:0] a, input [7:0] v,
              input exp_flame, input exp_bombs,
              input [8*48-1:0] name); begin
    feat_addr=a; feat_hi=v; feat_wr_hi=1; #1;
    check(flame_sub_hi===exp_flame && bombs_sub_hi===exp_bombs, name);
    feat_wr_hi=0;
end endtask
task probe_speed_lo(input [15:0] a, input [7:0] v,
              input exp_count, input exp_speed,
              input [8*48-1:0] name); begin
    feat_addr=a; feat_lo=v; feat_wr_lo=1; #1;
    check(count_sub_lo===exp_count && speed_sub_lo===exp_speed, name);
    feat_wr_lo=0;
end endtask
task probe_count_hi(input [15:0] a, input [7:0] v,
              input exp_count,
              input [8*48-1:0] name); begin
    feat_addr=a; feat_hi=v; feat_wr_hi=1; #1;
    check(count_sub_hi===exp_count, name);
    feat_wr_hi=0;
end endtask
task probe_lives_hi(input [15:0] a, input [7:0] v,
              input exp_sub, input [7:0] exp_val,
              input [8*48-1:0] name); begin
    feat_addr=a; feat_hi=v; feat_wr_hi=1; #1;
    check(lives_sub_hi===exp_sub &&
          (!exp_sub || lives_sub_val===exp_val), name);
    feat_wr_hi=0;
end endtask
task probe_lives_lo(input [15:0] a, input [7:0] v,
              input exp_sub, input [7:0] exp_val,
              input [8*48-1:0] name); begin
    feat_addr=a; feat_lo=v; feat_wr_lo=1; #1;
    check(lives_sub_lo===exp_sub &&
          (!exp_sub || lives_sub_val===exp_val), name);
    feat_wr_lo=0;
end endtask
task do_reset; begin
    reset_n=0; tick; tick; reset_n=1; tick;
end endtask

initial begin
    // ---- World layout ----
    world_game=1; boot_done=0; do_reset;
    wr_lo(16'h0B2A, 8'd0);
    check(boost_armed===0, "world boot world=0 does not arm");
    boot_done=1;
    wr_lo(16'h0B2A, 8'd0);
    check(boost_armed===0, "world attract world=0 no coin no arm");
    credit_seen=1;
    credit_arm=1; tick; credit_arm=0;
    check(boost_armed===1, "world credit arms");
    wr_lo(16'h0B2A, 8'd6);
    check(boost_armed===0, "world vs world=6 clears");
    probe_lo(16'h0BB6, 8'd2, 0, 0, "world vs flame stock");
    probe_speed_lo(16'h0BB4, 8'd0, 0, 0, "world vs skate count stock");
    probe_speed_lo(16'h111C, 8'h40, 0, 0, "world vs speed stock");
    wr_lo(16'h0B2A, 8'd0);
    check(boost_armed===1, "world normal world=0 re-arms");
    probe_lo(16'h0BB6, 8'd2, 1, 0, "world P1 flame 2->3");
    probe_lo(16'h0BB8, 8'd1, 0, 1, "world P1 bombs 1->2");
    probe_lo(16'h0BC6, 8'd2, 1, 0, "world P2 flame 2->3 (coop)");
    probe_lo(16'h0BC8, 8'd1, 0, 1, "world P2 bombs 1->2 (coop)");
    probe_lo(16'h0BB6, 8'd3, 0, 0, "world pickup flame=3 untouched");
    probe_lo(16'h0BB8, 8'd2, 0, 0, "world pickup bombs=2 untouched");
    probe_speed_lo(16'h0BB4, 8'd0, 1, 0, "world P1 skate count 0->1");
    probe_speed_lo(16'h0BC4, 8'd0, 1, 0, "world P2 skate count 0->1 (coop)");
    probe_speed_lo(16'h111C, 8'h40, 0, 1, "world P1 speed 40->50");
    probe_speed_lo(16'h115C, 8'h40, 0, 1, "world P2 speed 40->50 (coop)");
    probe_speed_lo(16'h0BB4, 8'd1, 0, 0, "world pickup count=1 untouched");
    probe_speed_lo(16'h111C, 8'h50, 0, 0, "world pickup speed=50 untouched");
    probe_lo(16'h0054, 8'd2, 0, 0, "world timer addr untouched");
    probe_lo(16'h0BB3, 8'd2, 0, 0, "world lives addr untouched");
    power_boost=0;
    probe_lo(16'h0BB6, 8'd2, 0, 0, "world boost Off stock");
    // +1 skate is built into Power Boost (no Speed Up
    // setting): Power Boost Off leaves both skate fields
    // stock, On substitutes them.
    probe_speed_lo(16'h0BB4, 8'd0, 0, 0, "world boost Off count stock");
    probe_speed_lo(16'h111C, 8'h40, 0, 0, "world boost Off speed stock");
    power_boost=1;
    probe_speed_lo(16'h0BB4, 8'd0, 1, 0, "world boost On count 0->1");
    probe_speed_lo(16'h111C, 8'h40, 0, 1, "world boost On speed 40->50");

    // ---- Dynablaster layout (no Vs) ----
    world_game=0; dyn_game=1; boot_done=1; credit_seen=1; do_reset;
    wr_hi(16'h0B1E, 8'd0);
    check(boost_armed===1, "dyn normal world=0 arms");
    probe_lo(16'h0BBE, 8'd2, 1, 0, "dyn P1 flame 2->3");
    probe_lo(16'h0BC0, 8'd1, 0, 1, "dyn P1 bombs 1->2");
    probe_lo(16'h0BCE, 8'd2, 1, 0, "dyn P2 flame 2->3 (coop)");
    probe_lo(16'h0BD0, 8'd1, 0, 1, "dyn P2 bombs 1->2 (coop)");
    probe_speed_lo(16'h0BBC, 8'd0, 1, 0, "dyn P1 skate count 0->1");
    probe_speed_lo(16'h0BCC, 8'd0, 1, 0, "dyn P2 skate count 0->1 (coop)");
    probe_speed_lo(16'h109C, 8'h40, 0, 1, "dyn P1 speed 40->50");
    probe_speed_lo(16'h10DC, 8'h40, 0, 1, "dyn P2 speed 40->50 (coop)");
    probe_lo(16'h0050, 8'd2, 0, 0, "dyn timer addr untouched");

    // ---- Japan layout ----
    dyn_game=0; jpn_game=1; do_reset;
    credit_arm=1; tick; credit_arm=0;
    check(boost_armed===1, "jpn credit arms");
    wr_lo(16'h0B12, 8'd6);
    check(boost_armed===0, "jpn vs world=6 clears");
    probe_hi(16'h0BAC, 8'd2, 0, 0, "jpn vs flame stock");
    probe_hi(16'h0BAE, 8'd1, 0, 0, "jpn vs bombs stock");
    probe_count_hi(16'h0BAA, 8'd0, 0, "jpn vs skate count stock");
    probe_speed_lo(16'h109C, 8'h40, 0, 0, "jpn vs speed stock");
    wr_lo(16'h0B12, 8'd0);
    check(boost_armed===1, "jpn normal world=0 re-arms");
    probe_hi(16'h0BAC, 8'd2, 1, 0, "jpn P1 flame 2->3");
    probe_hi(16'h0BAE, 8'd1, 0, 1, "jpn P1 bombs 1->2");
    probe_hi(16'h0BBC, 8'd2, 1, 0, "jpn P2 flame 2->3 (coop)");
    probe_hi(16'h0BBE, 8'd1, 0, 1, "jpn P2 bombs 1->2 (coop)");
    probe_count_hi(16'h0BAA, 8'd0, 1, "jpn P1 skate count 0->1");
    probe_count_hi(16'h0BBA, 8'd0, 1, "jpn P2 skate count 0->1 (coop)");
    probe_speed_lo(16'h109C, 8'h40, 0, 1, "jpn P1 speed 40->50");
    probe_speed_lo(16'h10DC, 8'h40, 0, 1, "jpn P2 speed 40->50 (coop)");
    probe_hi(16'h0044, 8'd2, 0, 0, "jpn timer/credits addr untouched");

    // ---- Unlimited Lives: World ----
    world_game=1; dyn_game=0; jpn_game=0; boot_done=1;
    credit_seen=1; unlimited_lives=1; do_reset;
    wr_lo(16'h0B2A, 8'd0);
    check(boost_armed===1, "unlim world normal arms");
    probe_lives_hi(16'h0BB2, 8'd2, 0, 0, "unlim world P1 init passes");
    wr_hi(16'h0BB2, 8'd2);
    probe_lives_hi(16'h0BB2, 8'd1, 1, 8'd2, "unlim world P1 death blocked");
    wr_hi(16'h0BB2, 8'd1);
    probe_lives_hi(16'h0BB2, 8'd1, 1, 8'd2, "unlim world P1 death blocked again");
    wr_hi(16'h0BB2, 8'd1);
    probe_lives_hi(16'h0BB2, 8'd3, 0, 0, "unlim world extra life passes");
    wr_hi(16'h0BB2, 8'd3);
    probe_lives_hi(16'h0BB2, 8'd2, 1, 8'd3, "unlim world P1 death keeps 3");
    wr_hi(16'h0BC2, 8'd2);
    probe_lives_hi(16'h0BC2, 8'd1, 1, 8'd2, "unlim world P2 coop death blocked");
    unlimited_lives=0;
    probe_lives_hi(16'h0BB2, 8'd2, 0, 0, "unlim Off stock decrement");
    unlimited_lives=1;
    wr_lo(16'h0B2A, 8'd6);
    check(boost_armed===0, "unlim world vs clears");
    probe_lives_hi(16'h0BB2, 8'd2, 0, 0, "unlim world Vs stock decrement");
    wr_hi(16'h0BB2, 8'd2);
    wr_lo(16'h0B2A, 8'd0);
    wr_hi(16'h0BB2, 8'd2);
    probe_lives_hi(16'h0BB2, 8'd1, 1, 8'd2, "unlim world normal re-arm blocks");

    // ---- Unlimited Lives: Dynablaster ----
    world_game=0; dyn_game=1; do_reset;
    wr_hi(16'h0B1E, 8'd0);
    wr_hi(16'h0BBA, 8'd2);
    probe_lives_hi(16'h0BBA, 8'd1, 1, 8'd2, "unlim dyn P1 death blocked");
    wr_hi(16'h0BCA, 8'd2);
    probe_lives_hi(16'h0BCA, 8'd1, 1, 8'd2, "unlim dyn P2 coop death blocked");

    // ---- Unlimited Lives: Japan ----
    dyn_game=0; jpn_game=1; do_reset;
    credit_arm=1; tick; credit_arm=0;
    wr_lo(16'h0BAA, 8'd2);
    probe_lives_lo(16'h0BAA, 8'd1, 1, 8'd2, "unlim jpn P1 death blocked");
    wr_lo(16'h0BBA, 8'd2);
    probe_lives_lo(16'h0BBA, 8'd1, 1, 8'd2, "unlim jpn P2 coop death blocked");
    wr_lo(16'h0B12, 8'd6);
    probe_lives_lo(16'h0BAA, 8'd1, 0, 0, "unlim jpn Vs stock decrement");

    if (errors==0) $display("PASS all power_boost_gate checks");
    else $display("FAIL %0d checks", errors);
    $finish;
end
endmodule
