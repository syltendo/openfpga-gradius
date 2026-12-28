/*

FPGA compatible core of arcade hardware by LMN-san, OScherler, Raki.

(c) LMN-san, OScherler, Raki 2020-2026.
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
//  Board detection and wave PROM loading from the ROM download
//================================================================================
//
// The memgen game interface has no ioctl_rom/ioctl_wr/ioctl_dout ports
// (those exist only under the debug-only JTFRAME_IOCTL_RD), so this
// module works from the signals the shell does provide: prog_we /
// prog_ba / prog_addr / prog_data for SDRAM-bound bytes, prom_we for
// bytes at or past JTFRAME_PROM_START (0x52000), and ioctl_ram to
// tell NVRAM restores apart from ROM downloads (during a restore the
// shell passes ioctl_wr/ioctl_addr through prog_we/prog_addr).
//
// Download map (byte offsets in the .rom file, unchanged):
//   Nemesis: main 256kB @0, audio 16kB @0x40000, wave PROMs @0x44000
//            (total 0x44200)
//   JP Gradius: BIOS 64kB @0, maindata[0:192kB] @0x10000,
//            audio 8kB @0x40000, maindata[192kB:256kB] @0x42000,
//            wave PROMs @0x52000 (total 0x52200)
//
// JP detection: prom_we only asserts for download offsets >= 0x52000,
// which only the JP .rom reaches, so prom_we sets jp_mode. The first
// bank-0 word of a ROM download (prog_we, prog_ba==0, prog_addr==0)
// clears it, so loading Nemesis after JP (or vice versa) without a
// power cycle still lands on the right board. Soft reset touches
// neither, so the board type survives it. NVRAM restores are gated
// out with ioctl_ram.
//
// Wave PROMs (2 x 256 x 4):
//   JP: captured straight from the download stream via prom_we /
//       prog_addr / prog_data, like TwinBee. prom_we may stay high
//       for several cycles per byte; rewriting the same cell with
//       the same data is harmless.
//   Nemesis: the PROM bytes at 0x44000 now land in SDRAM bank 1
//       (PROM_START moved past the JP maindata tail), where the
//       download stream gives no per-byte parity to the game module
//       (prog_addr is a word address and prog_mask is not exposed).
//       Instead, once a Nemesis download has finished and reset is
//       released, a copy engine reads the 512 PROM bytes back over
//       the tail bus (bank-1 word 0x2000.., idle in Nemesis mode)
//       and writes both PROMs. jtframe_dwnld stores even file bytes
//       in the SDRAM low byte and odd bytes in the high byte
//       (SWAB=1: prog_mask = (addr[0]^1) ? 2'b10 : 2'b01 drives
//       {DQMH,DQML}, so an even offset masks the high lane and
//       writes the low one; this is also why the MRA pre-swaps
//       68000 words with reverse=true), so word i holds PROM bytes
//       2i (low) and 2i+1 (high); only the low nibble of each byte
//       is kept, as with
//       the prom_we capture. Any further download activity re-arms
//       the copy, so a pass that starts during a mid-download gap
//       is always followed by a final one.

`default_nettype none

module jtnemsis_prom_dl(
    input         clk,
    input         rst,
    // Download stream from the shell
    input         prog_we,
    input  [ 1:0] prog_ba,
    input  [21:0] prog_addr,
    input  [ 7:0] prog_data,
    input         prom_we,
    input         ioctl_ram,
    // Tail SDRAM bus: muxed between the main board (JP maindata)
    // and the Nemesis PROM copy engine
    input  [16:1] main_tail_addr,
    input         main_tail_cs,
    output [16:1] tail_addr,
    output        tail_cs,
    input  [15:0] tail_data,
    input         tail_ok,
    // Results
    output reg    jp_mode,
    output        dl_start,
    output [ 7:0] wav1_wr_addr,
    output        wav1_we,
    output [ 7:0] wav2_wr_addr,
    output        wav2_we,
    output [ 3:0] wav_wr_data
);

localparam [21:0] WAV1_OFFSET = 22'h05_2000,
                  WAV2_OFFSET = 22'h05_2100,
                  PROM_END    = 22'h05_2200;

// A ROM download byte, as opposed to an NVRAM restore byte passed
// through prog_we/prog_addr by the shell.
wire dl_activity = (prog_we & ~ioctl_ram) | prom_we;
assign dl_start  = prog_we & ~ioctl_ram & prog_ba == 2'd0
                   & prog_addr == 22'd0;

initial jp_mode = 1'b0;
always @(posedge clk) begin
    if( prom_we )
        jp_mode <= 1'b1;
    else if( dl_start )
        jp_mode <= 1'b0;
end

// ---------------------------------------------------------------------------
// JP wave PROM capture from the download stream
// ---------------------------------------------------------------------------
wire jp_wav1_we = prom_we & prog_addr >= WAV1_OFFSET
                           & prog_addr <  WAV2_OFFSET;
wire jp_wav2_we = prom_we & prog_addr >= WAV2_OFFSET
                           & prog_addr <  PROM_END;

// ---------------------------------------------------------------------------
// Nemesis wave PROM copy engine (SDRAM bank 1 -> PROM BRAMs)
// ---------------------------------------------------------------------------
localparam [1:0] CP_IDLE = 2'd0,
                 CP_REQ  = 2'd1,
                 CP_LO   = 2'd2,
                 CP_HI   = 2'd3;

reg  [ 1:0] cp_state = CP_IDLE;
reg  [ 7:0] cp_idx   = 8'd0;     // SDRAM word index, 0..255
reg  [15:0] cp_word  = 16'd0;
reg         cp_pending = 1'b0;   // a download finished, copy owed
reg  [11:0] dl_idle  = 12'd0;    // cycles since last download byte

wire cp_active = cp_state != CP_IDLE;
wire cp_abort  = cp_active & (rst | jp_mode);

always @(posedge clk) begin
    if( dl_activity )
        dl_idle <= 12'd0;
    else if( dl_idle != 12'hfff )
        dl_idle <= dl_idle + 12'd1;

    if( cp_abort ) begin
        cp_state   <= CP_IDLE;
        // JP needs no copy (PROMs came via prom_we); a reset during
        // the copy re-arms it for after the reset is released.
        cp_pending <= ~jp_mode;
    end else begin
        if( dl_activity )
            cp_pending <= 1'b1;
        case( cp_state )
            CP_IDLE: begin
                if( !dl_activity & cp_pending ) begin
                    if( jp_mode )
                        cp_pending <= 1'b0;
                    else if( !rst & dl_idle == 12'hfff ) begin
                        cp_pending <= 1'b0;
                        cp_idx     <= 8'd0;
                        cp_state   <= CP_REQ;
                    end
                end
            end
            CP_REQ: begin
                if( tail_ok ) begin
                    cp_word  <= tail_data;
                    cp_state <= CP_LO;
                end
            end
            CP_LO: cp_state <= CP_HI;
            CP_HI: begin
                if( cp_idx == 8'hff )
                    cp_state <= CP_IDLE;
                else begin
                    cp_idx   <= cp_idx + 8'd1;
                    cp_state <= CP_REQ;
                end
            end
            default: cp_state <= CP_IDLE;
        endcase
    end
end

// Tail bus mux: the copy engine owns it while running (Nemesis mode
// only, where the main board never requests it); cs drops between
// words, as jtframe_romrq prefers.
assign tail_addr = cp_active ? (16'h2000 + {8'd0, cp_idx})
                             : main_tail_addr;
assign tail_cs   = cp_active ? (cp_state == CP_REQ) : main_tail_cs;

// PROM write mux: JP capture and the copy engine never run at the
// same time (copy is Nemesis-only), but mux on cp_active anyway.
wire        cp_wr   = cp_state == CP_LO | cp_state == CP_HI;
wire [ 7:0] cp_addr = { cp_idx[6:0], cp_state == CP_HI };
wire [ 3:0] cp_data = cp_state == CP_HI ? cp_word[11:8]
                                        : cp_word[ 3:0];

assign wav1_wr_addr = cp_active ? cp_addr : prog_addr[7:0];
assign wav2_wr_addr = cp_active ? cp_addr : prog_addr[7:0];
assign wav1_we      = cp_active ? (cp_wr & ~cp_idx[7]) : jp_wav1_we;
assign wav2_we      = cp_active ? (cp_wr &  cp_idx[7]) : jp_wav2_we;
assign wav_wr_data  = cp_active ? cp_data : prog_data[3:0];

endmodule
