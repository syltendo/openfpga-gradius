/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

This core is available for hardware compatible with MiSTer.
Other FPGA systems may be supported by the time you read this.
This work is not mantained by the MiSTer project. Please contact the
core authors for issues and updates.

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
//  Salamander Sound Module (GX587 sound board)
//
//  Z80 sound CPU with YM2151 (jt51), K007232 PCM and VLM5030 speech.
//  Adapted from the MiSTer Salamander core's Salamander_sound.v to the
//  jtframe shell: the Z80 ROM, VLM5030 voice ROM and K007232 sample ROM
//  are read through the mem.yaml SDRAM buses (audio / vlm / k007232)
//  instead of PROM loaders, and the chips expose separate channels
//  (ym / pcm / vlm) to the framework mixer instead of mixing internally.
//================================================================================

`default_nettype none

module jtsala_sound(
    input         rst,
    input         clk,             // 48 MHz
    input         cen_3p5,
    input         cen_1p7,
    input         cpu_cen,         // generated audio ROM wait enable

    input  [ 7:0] sndcode,         // Sound code latch from the main CPU
    input         sndint,          // Sound interrupt request from main CPU

    output        audio_cs,
    output [14:0] audio_addr,
    input  [ 7:0] audio_data,

    output        vlm_cs,
    output [13:0] vlm_addr,
    input  [ 7:0] vlm_data,
    input         vlm_ok,

    output        k007232_cs,
    output [16:0] k007232_addr,
    input  [ 7:0] k007232_data,
    input         k007232_ok,

    output signed [15:0] ym_l,
    output signed [15:0] ym_r,
    output signed [10:0] pcm_l,
    output signed [10:0] pcm_r,
    output signed [ 9:0] vlm,

    input  [ 7:0] debug_bus,
    output reg [7:0] st_dout
);

`ifndef NOSOUND

// ---------------------------------------------------------------------------
// Sound CPU bus and address decoding (MAME sal_sound_map, as implemented
// by Salamander_sound.v):
//   0x0000-0x7FFF  sound ROM (audio SDRAM bus)
//   0x8000-0x8FFF  sound RAM window (2kB RAM, mirrored)
//   0xA000-0xAFFF  sound code read
//   0xB000-0xBFFF  K007232 registers
//   0xC000-0xCFFF  YM2151
//   0xD000-0xDFFF  VLM5030 parameter/data write
//   0xE000-0xEFFF  VLM5030 busy read
//   0xF000-0xFFFF  VLM5030 control write (RST/ST/VCU latch)
// ---------------------------------------------------------------------------

wire        cpu_rst_n, cpu_rfsh_n, cpu_mreq_n, cpu_iorq_n, cpu_rd_n, cpu_wr_n;
wire [15:0] cpu_addr;
reg  [ 7:0] cpu_data_in;
wire [ 7:0] cpu_data_out, cpu_ram_data, ym_data;
reg         sndram_cs, sndcode_rd, pcm_cs, ymfm_cs;
reg         vlmparam_wr, vlmbusy_rd, vlmctrl_wr;
wire        sndrom_rd = ~cpu_addr[15];
wire        ram_we, cpu_int_n;

assign cpu_rst_n = ~rst;
assign audio_cs   = cpu_rfsh_n & ~cpu_mreq_n & ~cpu_addr[15];
assign audio_addr = cpu_addr[14:0];
assign ram_we     = sndram_cs & ~cpu_wr_n;

always @(*) begin
    sndram_cs   = 1'b0;
    sndcode_rd  = 1'b0;
    pcm_cs      = 1'b0;
    ymfm_cs     = 1'b0;
    vlmparam_wr = 1'b0;
    vlmbusy_rd  = 1'b0;
    vlmctrl_wr  = 1'b0;

    if (!cpu_mreq_n && cpu_rfsh_n && cpu_addr[15]) begin
        case (cpu_addr[14:12])
            3'd0: sndram_cs   = 1'b1;
            3'd1: ;
            3'd2: sndcode_rd  = 1'b1;
            3'd3: pcm_cs      = 1'b1;
            3'd4: ymfm_cs     = 1'b1;
            3'd5: vlmparam_wr = 1'b1;
            3'd6: vlmbusy_rd  = 1'b1;
            3'd7: vlmctrl_wr  = 1'b1;
        endcase
    end
end

// Z80 data input mux (same priority as Salamander_sound.v).
always @(*) begin
    cpu_data_in = 8'hFF;

    if (sndrom_rd)         cpu_data_in = audio_data;
    else if (sndram_cs)    cpu_data_in = cpu_ram_data;
    else if (ymfm_cs)      cpu_data_in = ym_data;
    else if (sndcode_rd)   cpu_data_in = sndcode;
    else if (vlmbusy_rd)   cpu_data_in = {7'b0000_000, vlm_busy};
end

// Status pages: last sound code, PCM volume latch, VLM busy flag.
always @(*) begin
    case (debug_bus[1:0])
        2'd0:    st_dout = sndcode;
        2'd1:    st_dout = pcm_vol;
        default: st_dout = {7'd0, vlm_busy};
    endcase
end

// ---------------------------------------------------------------------------
// Sound interrupt: the main CPU's SNDINT level is edge-detected through a
// 4-stage delay (CDC from the main board) and held until the Z80 takes an
// interrupt (IORQ). Pattern kept from Salamander_sound.v.
// ---------------------------------------------------------------------------

reg [3:0] sndint_dly;
reg       int_n_r;

always @(posedge clk) begin
    sndint_dly[0]   <= sndint;
    sndint_dly[3:1] <= sndint_dly[2:0];

    if (rst | ~cpu_iorq_n) int_n_r <= 1'b1;
    else if (sndint_dly[3:2] == 2'b01) int_n_r <= 1'b0;
end

assign cpu_int_n = int_n_r;

// ---------------------------------------------------------------------------
// Sound RAM: 2kB, mirrored over the 0x8000-0x8FFF window.
// ---------------------------------------------------------------------------

jtframe_ram #(.AW(11)) u_sndram(
    .clk  (clk),
    .cen  (cpu_cen),
    .addr (cpu_addr[10:0]),
    .data (cpu_data_out),
    .we   (ram_we),
    .q    (cpu_ram_data)
);

// ---------------------------------------------------------------------------
// YM2151 via jt51. Its irq output is unused by this game (MAME notes the
// YM irq goes nowhere).
// ---------------------------------------------------------------------------

/* verilator lint_off PINCONNECTEMPTY */
jt51 u_ym(
    .rst        (rst),
    .clk        (clk),
    .cen        (cen_3p5),
    .cen_p1     (cen_1p7),
    .cs_n       (~ymfm_cs),
    .wr_n       (cpu_wr_n),
    .a0         (cpu_addr[0]),
    .din        (cpu_data_out),
    .dout       (ym_data),
    .ct1        (),
    .ct2        (),
    .irq_n      (),
    .sample     (),
    .left       (),
    .right      (),
    .xleft      (ym_l),
    .xright     (ym_r)
);
/* verilator lint_on PINCONNECTEMPTY */

// ---------------------------------------------------------------------------
// VLM5030 speech. Control latches per Salamander_sound.v:
//   parameter latch <= data written at 0xD000
//   control latch   <= data[2:0] written at 0xF000 (bit0 RST, bit1 ST,
//                      bit2 VCU: 1 = data read from voice ROM, 0 = param)
// The voice ROM is read through the vlm SDRAM bus: whenever the address
// presented by the chip has no latched byte yet, a bus request is issued
// and the returned byte is held for the chip.
// ---------------------------------------------------------------------------

reg [7:0] vlm_param_latch;
reg [2:0] vlm_ctrl_latch = 3'b000;

always @(posedge clk) begin
    if (vlmparam_wr && !cpu_wr_n) vlm_param_latch <= cpu_data_out;
    if (vlmctrl_wr  && !cpu_wr_n) vlm_ctrl_latch  <= cpu_data_out[2:0];
end

wire        vlm_busy;
wire [15:0] vlm_a_full;
wire        vlm_me_n;
wire [7:0]  vlm_di = vlm_ctrl_latch[2] ? vlmrom_q : vlm_param_latch;

reg  [13:0] vlm_req_addr;
reg  [ 7:0] vlmrom_q;
reg         vlm_pending, vlm_have;

assign vlm_addr = vlm_req_addr;
assign vlm_cs   = vlm_pending;

always @(posedge clk) begin
    if (rst) begin
        vlm_pending  <= 1'b0;
        vlm_have     <= 1'b0;
        vlm_req_addr <= 14'd0;
        vlmrom_q     <= 8'd0;
    end else if (vlm_pending) begin
        if (vlm_ok) begin
            vlmrom_q    <= vlm_data;
            vlm_pending <= 1'b0;
            vlm_have    <= 1'b1;
        end
    end else if (!vlm_have || vlm_a_full[13:0] != vlm_req_addr) begin
        vlm_req_addr <= vlm_a_full[13:0];
        vlm_pending  <= 1'b1;
    end
end

/* verilator lint_off PINCONNECTEMPTY */
vlm5030_gl u_vlm5030(
    .i_clk   (clk),
    .i_oscen (cen_3p5),
    .i_rst   (vlm_ctrl_latch[0]),
    .i_start (vlm_ctrl_latch[1]),
    .i_vcu   (1'b0),
    .i_vref  (1'b1),
    .i_tst1  (1'b0),
    .o_tst2  (),
    .i_tst3  (1'b1),
    .o_tst4  (),
    .i_d     (vlm_di),
    .o_a     (vlm_a_full),
    .o_me_l  (vlm_me_n),
    .o_mte   (),
    .o_bsy   (vlm_busy),
    .o_dao   (),
    .o_audio (vlm)
);
/* verilator lint_on PINCONNECTEMPTY */

// ---------------------------------------------------------------------------
// K007232 PCM (imported MiSTer model, as-is). Notes:
// - i_NCEN is tied to the same enable as i_PCEN: inside K007232.v every
//   internal derived clock (clk_div2/4/1024 "ncen") is ANDed with pcen;
//   the bare ncen only samples the 6809 Q output, which is not connected
//   here (same as Salamander_sound.v). The audio path is unaffected.
// - Register reads are disabled (i_RD_n = 1), as in Salamander_sound.v.
// - The volume latch is external to the chip: o_SLEV_n strobes it.
// - Sample ROM reads go through the k007232 SDRAM bus with the same
//   request/latch scheme as the VLM bus above.
// ---------------------------------------------------------------------------

wire [16:0] pcmrom_addr;
wire [ 6:0] pcm_snd_a, pcm_snd_b;
wire        pcm_vol_wr_n;
reg  [ 7:0] pcm_vol = 8'hFF;

// Volume latch (SLEV strobe from the chip's register-D write).
always @(posedge clk) begin
    if (!pcm_vol_wr_n) pcm_vol <= cpu_data_out;
end

reg  [16:0] pcm_req_addr;
reg  [ 7:0] pcmrom_q;
reg         pcm_pending, pcm_have;

assign k007232_addr = pcm_req_addr;
assign k007232_cs   = pcm_pending;

always @(posedge clk) begin
    if (rst) begin
        pcm_pending  <= 1'b0;
        pcm_have     <= 1'b0;
        pcm_req_addr <= 17'd0;
        pcmrom_q     <= 8'd0;
    end else if (pcm_pending) begin
        if (k007232_ok) begin
            pcmrom_q    <= k007232_data;
            pcm_pending <= 1'b0;
            pcm_have    <= 1'b1;
        end
    end else if (!pcm_have || pcmrom_addr != pcm_req_addr) begin
        pcm_req_addr <= pcmrom_addr;
        pcm_pending  <= 1'b1;
    end
end

/* verilator lint_off PINCONNECTEMPTY */
K007232 u_pcm(
    .i_EMUCLK  (clk),
    .i_PCEN    (cen_3p5),
    .i_NCEN    (cen_3p5),
    .i_RST_n   (~rst),
    .i_RCS_n   (1'b1),
    .i_DACS_n  (~pcm_cs | (cpu_wr_n & cpu_rd_n)),
    .i_RD_n    (1'b1),
    .i_AB      ({cpu_addr[3:1], ~cpu_addr[0]}),
    .i_DB      (cpu_data_out),
    .o_DB      (),
    .o_DB_OE   (),
    .o_SLEV_n  (pcm_vol_wr_n),
    .o_Q_n     (),
    .o_E_n     (),
    .i_RAM     (pcmrom_q),
    .o_RAM     (),
    .o_RAM_OE  (),
    .o_SA      (pcmrom_addr),
    .o_ASD     (pcm_snd_a),
    .o_BSD     (pcm_snd_b),
    .o_CK2M    ()
);
/* verilator lint_on PINCONNECTEMPTY */

// Signed output conversion, scaled by the volume nibbles exactly as in
// Salamander_sound.v. Channel A goes to the left output, B to the right
// (MAME's volume_callback maps A to one speaker side, B to the other).
// |value| <= 64*15 = 960, which fits the signed 11-bit channel.
reg signed [13:0] pcm_a_signed, pcm_b_signed;

always @(posedge clk) if (cen_3p5) begin
    pcm_a_signed <= ($signed({1'b0, pcm_snd_a}) - 8'sd64) * $signed({1'b0, pcm_vol[7:4]});
    pcm_b_signed <= ($signed({1'b0, pcm_snd_b}) - 8'sd64) * $signed({1'b0, pcm_vol[3:0]});
end

assign pcm_l = pcm_a_signed[10:0];
assign pcm_r = pcm_b_signed[10:0];

// ---------------------------------------------------------------------------
// Z80 sound CPU (jtframe Z80 file set, same hookup as the Nemesis board:
// the framework gates cpu_cen while the audio SDRAM bus is busy).
// ---------------------------------------------------------------------------

/* verilator lint_off PINCONNECTEMPTY */
T80s u_audio_cpu(
    .RFSH_n  (cpu_rfsh_n),
    .MREQ_n  (cpu_mreq_n),
    .INT_n   (cpu_int_n),
    .IORQ_n  (cpu_iorq_n),
    .RESET_n (cpu_rst_n),
    .NMI_n   (1'b1),
    .BUSRQ_n (1'b1),
    .WAIT_n  (1'b1),
    .BUSAK_n (),
    .CLK     (clk),
    .M1_n    (),
    .HALT_n  (),
    .CEN     (cpu_cen),
    .RD_n    (cpu_rd_n),
    .WR_n    (cpu_wr_n),
    .A       (cpu_addr),
    .DI      (cpu_data_in),
    .DOUT    (cpu_data_out),
    .OUT0    (1'b0)
);
/* verilator lint_on PINCONNECTEMPTY */

`else

assign audio_cs     = 1'b0;
assign audio_addr   = 15'd0;
assign vlm_cs       = 1'b0;
assign vlm_addr     = 14'd0;
assign k007232_cs   = 1'b0;
assign k007232_addr = 17'd0;
assign ym_l         = 16'sd0;
assign ym_r         = 16'sd0;
assign pcm_l        = 11'sd0;
assign pcm_r        = 11'sd0;
assign vlm          = 10'sd0;
initial st_dout = 8'd0;

`endif

endmodule
