// Salamander Sound Test screen.
// Date: 2026-12-19
//
// While enabled, replaces the whole 256x224 picture with a black
// music-selection screen (Syl's design: no attract demo behind):
//   y 14..27    "SOUND TEST"                  (5x7 font, x2, amber)
//   y 32..38    LOADING / PLAYING / STOPPED   (x1, centred)
//   y 46..189   track list, one row per track (x2): number and
//               title, selected row on a dark teal band with a
//               ">" marker and white text, others grey. Life
//               Force (Japan) lists 8 rows (no Peace Again).
//   y 202..208  "UP/DN TRACK  B PLAY/STOP"    (x1, pale blue)
// When disabled the input RGB passes through unchanged.
//
// jtframe convention: LHBL/LVBL are high during blanking. x counts
// pxl_cen pulses while !LHBL and resets while LHBL; y increments on
// the LHBL rising edge while !LVBL and resets while LVBL. RGB
// alignment against the registered colmix output is approximate
// (within a pixel); this only affects text position.
//
// One shared font lookup serves every line (only one line is
// active at a time) and characters come from case functions rather
// than wide string vectors, and geometry uses counters/shifts
// only: the first bar version's dividers plus wide string muxes
// made Quartus fit time explode.
`default_nettype none

module jtsala_soundtest_overlay(input clk, input rst, input pxl_cen, input enable, input [3:0] track, input japan, input playing, input ready, input LHBL, input LVBL, input [7:0] red_in, input [7:0] green_in, input [7:0] blue_in, output [7:0] red, output [7:0] green, output [7:0] blue);

// ------------------------------------------------------------ counters
reg [8:0] x, y;
reg       lhbl_d;

always @(posedge clk) begin
    if (rst) begin
        x      <= 9'd0;
        y      <= 9'd0;
        lhbl_d <= 1'b1;
    end else begin
        lhbl_d <= LHBL;
        if (LVBL)
            y <= 9'd0;
        else if (LHBL && !lhbl_d)
            y <= y + 9'd1;
        if (LHBL)
            x <= 9'd0;
        else if (pxl_cen)
            x <= x + 9'd1;
    end
end

// ------------------------------------------------------------ text content
function [4:0] title_len(input jp, input [3:0] t);
    case ({jp, t})
            {1'b0,4'd1}: title_len = 5'd14;
            {1'b0,4'd2}: title_len = 5'd8;
            {1'b0,4'd3}: title_len = 5'd12;
            {1'b0,4'd4}: title_len = 5'd9;
            {1'b0,4'd5}: title_len = 5'd13;
            {1'b0,4'd6}: title_len = 5'd16;
            {1'b0,4'd7}: title_len = 5'd15;
            {1'b0,4'd8}: title_len = 5'd11;
            {1'b0,4'd9}: title_len = 5'd15;
            {1'b1,4'd1}: title_len = 5'd14;
            {1'b1,4'd2}: title_len = 5'd11;
            {1'b1,4'd3}: title_len = 5'd12;
            {1'b1,4'd4}: title_len = 5'd13;
            {1'b1,4'd5}: title_len = 5'd6;
            {1'b1,4'd6}: title_len = 5'd16;
            {1'b1,4'd7}: title_len = 5'd15;
            {1'b1,4'd8}: title_len = 5'd15;
            {1'b1,4'd9}: title_len = 5'd15;
        default: title_len = 5'd3;
    endcase
endfunction

function [7:0] title_char(input jp, input [3:0] t, input [4:0] idx);
    case ({jp, t, idx})
            {1'b0,4'd1,5'd0}: title_char = "P";
            {1'b0,4'd1,5'd1}: title_char = "O";
            {1'b0,4'd1,5'd2}: title_char = "W";
            {1'b0,4'd1,5'd3}: title_char = "E";
            {1'b0,4'd1,5'd4}: title_char = "R";
            {1'b0,4'd1,5'd5}: title_char = " ";
            {1'b0,4'd1,5'd6}: title_char = "O";
            {1'b0,4'd1,5'd7}: title_char = "F";
            {1'b0,4'd1,5'd8}: title_char = " ";
            {1'b0,4'd1,5'd9}: title_char = "A";
            {1'b0,4'd1,5'd10}: title_char = "N";
            {1'b0,4'd1,5'd11}: title_char = "G";
            {1'b0,4'd1,5'd12}: title_char = "E";
            {1'b0,4'd1,5'd13}: title_char = "R";
            {1'b0,4'd2,5'd0}: title_char = "F";
            {1'b0,4'd2,5'd1}: title_char = "L";
            {1'b0,4'd2,5'd2}: title_char = "Y";
            {1'b0,4'd2,5'd3}: title_char = " ";
            {1'b0,4'd2,5'd4}: title_char = "H";
            {1'b0,4'd2,5'd5}: title_char = "I";
            {1'b0,4'd2,5'd6}: title_char = "G";
            {1'b0,4'd2,5'd7}: title_char = "H";
            {1'b0,4'd3,5'd0}: title_char = "P";
            {1'b0,4'd3,5'd1}: title_char = "L";
            {1'b0,4'd3,5'd2}: title_char = "A";
            {1'b0,4'd3,5'd3}: title_char = "N";
            {1'b0,4'd3,5'd4}: title_char = "E";
            {1'b0,4'd3,5'd5}: title_char = "T";
            {1'b0,4'd3,5'd6}: title_char = " ";
            {1'b0,4'd3,5'd7}: title_char = "R";
            {1'b0,4'd3,5'd8}: title_char = "A";
            {1'b0,4'd3,5'd9}: title_char = "T";
            {1'b0,4'd3,5'd10}: title_char = "I";
            {1'b0,4'd3,5'd11}: title_char = "S";
            {1'b0,4'd4,5'd0}: title_char = "S";
            {1'b0,4'd4,5'd1}: title_char = "T";
            {1'b0,4'd4,5'd2}: title_char = "A";
            {1'b0,4'd4,5'd3}: title_char = "R";
            {1'b0,4'd4,5'd4}: title_char = "F";
            {1'b0,4'd4,5'd5}: title_char = "I";
            {1'b0,4'd4,5'd6}: title_char = "E";
            {1'b0,4'd4,5'd7}: title_char = "L";
            {1'b0,4'd4,5'd8}: title_char = "D";
            {1'b0,4'd5,5'd0}: title_char = "B";
            {1'b0,4'd5,5'd1}: title_char = "U";
            {1'b0,4'd5,5'd2}: title_char = "R";
            {1'b0,4'd5,5'd3}: title_char = "N";
            {1'b0,4'd5,5'd4}: title_char = " ";
            {1'b0,4'd5,5'd5}: title_char = "T";
            {1'b0,4'd5,5'd6}: title_char = "H";
            {1'b0,4'd5,5'd7}: title_char = "E";
            {1'b0,4'd5,5'd8}: title_char = " ";
            {1'b0,4'd5,5'd9}: title_char = "W";
            {1'b0,4'd5,5'd10}: title_char = "I";
            {1'b0,4'd5,5'd11}: title_char = "N";
            {1'b0,4'd5,5'd12}: title_char = "D";
            {1'b0,4'd6,5'd0}: title_char = "D";
            {1'b0,4'd6,5'd1}: title_char = "E";
            {1'b0,4'd6,5'd2}: title_char = "S";
            {1'b0,4'd6,5'd3}: title_char = "T";
            {1'b0,4'd6,5'd4}: title_char = "R";
            {1'b0,4'd6,5'd5}: title_char = "O";
            {1'b0,4'd6,5'd6}: title_char = "Y";
            {1'b0,4'd6,5'd7}: title_char = " ";
            {1'b0,4'd6,5'd8}: title_char = "T";
            {1'b0,4'd6,5'd9}: title_char = "H";
            {1'b0,4'd6,5'd10}: title_char = "E";
            {1'b0,4'd6,5'd11}: title_char = "M";
            {1'b0,4'd6,5'd12}: title_char = " ";
            {1'b0,4'd6,5'd13}: title_char = "A";
            {1'b0,4'd6,5'd14}: title_char = "L";
            {1'b0,4'd6,5'd15}: title_char = "L";
            {1'b0,4'd7,5'd0}: title_char = "P";
            {1'b0,4'd7,5'd1}: title_char = "O";
            {1'b0,4'd7,5'd2}: title_char = "I";
            {1'b0,4'd7,5'd3}: title_char = "S";
            {1'b0,4'd7,5'd4}: title_char = "O";
            {1'b0,4'd7,5'd5}: title_char = "N";
            {1'b0,4'd7,5'd6}: title_char = " ";
            {1'b0,4'd7,5'd7}: title_char = "O";
            {1'b0,4'd7,5'd8}: title_char = "F";
            {1'b0,4'd7,5'd9}: title_char = " ";
            {1'b0,4'd7,5'd10}: title_char = "S";
            {1'b0,4'd7,5'd11}: title_char = "N";
            {1'b0,4'd7,5'd12}: title_char = "A";
            {1'b0,4'd7,5'd13}: title_char = "K";
            {1'b0,4'd7,5'd14}: title_char = "E";
            {1'b0,4'd8,5'd0}: title_char = "P";
            {1'b0,4'd8,5'd1}: title_char = "E";
            {1'b0,4'd8,5'd2}: title_char = "A";
            {1'b0,4'd8,5'd3}: title_char = "C";
            {1'b0,4'd8,5'd4}: title_char = "E";
            {1'b0,4'd8,5'd5}: title_char = " ";
            {1'b0,4'd8,5'd6}: title_char = "A";
            {1'b0,4'd8,5'd7}: title_char = "G";
            {1'b0,4'd8,5'd8}: title_char = "A";
            {1'b0,4'd8,5'd9}: title_char = "I";
            {1'b0,4'd8,5'd10}: title_char = "N";
            {1'b0,4'd9,5'd0}: title_char = "C";
            {1'b0,4'd9,5'd1}: title_char = "R";
            {1'b0,4'd9,5'd2}: title_char = "Y";
            {1'b0,4'd9,5'd3}: title_char = "S";
            {1'b0,4'd9,5'd4}: title_char = "T";
            {1'b0,4'd9,5'd5}: title_char = "A";
            {1'b0,4'd9,5'd6}: title_char = "L";
            {1'b0,4'd9,5'd7}: title_char = " ";
            {1'b0,4'd9,5'd8}: title_char = "F";
            {1'b0,4'd9,5'd9}: title_char = "O";
            {1'b0,4'd9,5'd10}: title_char = "R";
            {1'b0,4'd9,5'd11}: title_char = "E";
            {1'b0,4'd9,5'd12}: title_char = "V";
            {1'b0,4'd9,5'd13}: title_char = "E";
            {1'b0,4'd9,5'd14}: title_char = "R";
            {1'b1,4'd1,5'd0}: title_char = "P";
            {1'b1,4'd1,5'd1}: title_char = "O";
            {1'b1,4'd1,5'd2}: title_char = "W";
            {1'b1,4'd1,5'd3}: title_char = "E";
            {1'b1,4'd1,5'd4}: title_char = "R";
            {1'b1,4'd1,5'd5}: title_char = " ";
            {1'b1,4'd1,5'd6}: title_char = "O";
            {1'b1,4'd1,5'd7}: title_char = "F";
            {1'b1,4'd1,5'd8}: title_char = " ";
            {1'b1,4'd1,5'd9}: title_char = "A";
            {1'b1,4'd1,5'd10}: title_char = "N";
            {1'b1,4'd1,5'd11}: title_char = "G";
            {1'b1,4'd1,5'd12}: title_char = "E";
            {1'b1,4'd1,5'd13}: title_char = "R";
            {1'b1,4'd2,5'd0}: title_char = "T";
            {1'b1,4'd2,5'd1}: title_char = "H";
            {1'b1,4'd2,5'd2}: title_char = "U";
            {1'b1,4'd2,5'd3}: title_char = "N";
            {1'b1,4'd2,5'd4}: title_char = "D";
            {1'b1,4'd2,5'd5}: title_char = "E";
            {1'b1,4'd2,5'd6}: title_char = "R";
            {1'b1,4'd2,5'd7}: title_char = "B";
            {1'b1,4'd2,5'd8}: title_char = "O";
            {1'b1,4'd2,5'd9}: title_char = "L";
            {1'b1,4'd2,5'd10}: title_char = "T";
            {1'b1,4'd3,5'd0}: title_char = "P";
            {1'b1,4'd3,5'd1}: title_char = "L";
            {1'b1,4'd3,5'd2}: title_char = "A";
            {1'b1,4'd3,5'd3}: title_char = "N";
            {1'b1,4'd3,5'd4}: title_char = "E";
            {1'b1,4'd3,5'd5}: title_char = "T";
            {1'b1,4'd3,5'd6}: title_char = " ";
            {1'b1,4'd3,5'd7}: title_char = "R";
            {1'b1,4'd3,5'd8}: title_char = "A";
            {1'b1,4'd3,5'd9}: title_char = "T";
            {1'b1,4'd3,5'd10}: title_char = "I";
            {1'b1,4'd3,5'd11}: title_char = "S";
            {1'b1,4'd4,5'd0}: title_char = "S";
            {1'b1,4'd4,5'd1}: title_char = "L";
            {1'b1,4'd4,5'd2}: title_char = "A";
            {1'b1,4'd4,5'd3}: title_char = "S";
            {1'b1,4'd4,5'd4}: title_char = "H";
            {1'b1,4'd4,5'd5}: title_char = " ";
            {1'b1,4'd4,5'd6}: title_char = "F";
            {1'b1,4'd4,5'd7}: title_char = "I";
            {1'b1,4'd4,5'd8}: title_char = "G";
            {1'b1,4'd4,5'd9}: title_char = "H";
            {1'b1,4'd4,5'd10}: title_char = "T";
            {1'b1,4'd4,5'd11}: title_char = "E";
            {1'b1,4'd4,5'd12}: title_char = "R";
            {1'b1,4'd5,5'd0}: title_char = "C";
            {1'b1,4'd5,5'd1}: title_char = "O";
            {1'b1,4'd5,5'd2}: title_char = "M";
            {1'b1,4'd5,5'd3}: title_char = "B";
            {1'b1,4'd5,5'd4}: title_char = "A";
            {1'b1,4'd5,5'd5}: title_char = "T";
            {1'b1,4'd6,5'd0}: title_char = "D";
            {1'b1,4'd6,5'd1}: title_char = "E";
            {1'b1,4'd6,5'd2}: title_char = "S";
            {1'b1,4'd6,5'd3}: title_char = "T";
            {1'b1,4'd6,5'd4}: title_char = "R";
            {1'b1,4'd6,5'd5}: title_char = "O";
            {1'b1,4'd6,5'd6}: title_char = "Y";
            {1'b1,4'd6,5'd7}: title_char = " ";
            {1'b1,4'd6,5'd8}: title_char = "T";
            {1'b1,4'd6,5'd9}: title_char = "H";
            {1'b1,4'd6,5'd10}: title_char = "E";
            {1'b1,4'd6,5'd11}: title_char = "M";
            {1'b1,4'd6,5'd12}: title_char = " ";
            {1'b1,4'd6,5'd13}: title_char = "A";
            {1'b1,4'd6,5'd14}: title_char = "L";
            {1'b1,4'd6,5'd15}: title_char = "L";
            {1'b1,4'd7,5'd0}: title_char = "P";
            {1'b1,4'd7,5'd1}: title_char = "O";
            {1'b1,4'd7,5'd2}: title_char = "I";
            {1'b1,4'd7,5'd3}: title_char = "S";
            {1'b1,4'd7,5'd4}: title_char = "O";
            {1'b1,4'd7,5'd5}: title_char = "N";
            {1'b1,4'd7,5'd6}: title_char = " ";
            {1'b1,4'd7,5'd7}: title_char = "O";
            {1'b1,4'd7,5'd8}: title_char = "F";
            {1'b1,4'd7,5'd9}: title_char = " ";
            {1'b1,4'd7,5'd10}: title_char = "S";
            {1'b1,4'd7,5'd11}: title_char = "N";
            {1'b1,4'd7,5'd12}: title_char = "A";
            {1'b1,4'd7,5'd13}: title_char = "K";
            {1'b1,4'd7,5'd14}: title_char = "E";
            {1'b1,4'd8,5'd0}: title_char = "C";
            {1'b1,4'd8,5'd1}: title_char = "R";
            {1'b1,4'd8,5'd2}: title_char = "Y";
            {1'b1,4'd8,5'd3}: title_char = "S";
            {1'b1,4'd8,5'd4}: title_char = "T";
            {1'b1,4'd8,5'd5}: title_char = "A";
            {1'b1,4'd8,5'd6}: title_char = "L";
            {1'b1,4'd8,5'd7}: title_char = " ";
            {1'b1,4'd8,5'd8}: title_char = "F";
            {1'b1,4'd8,5'd9}: title_char = "O";
            {1'b1,4'd8,5'd10}: title_char = "R";
            {1'b1,4'd8,5'd11}: title_char = "E";
            {1'b1,4'd8,5'd12}: title_char = "V";
            {1'b1,4'd8,5'd13}: title_char = "E";
            {1'b1,4'd8,5'd14}: title_char = "R";
            {1'b1,4'd9,5'd0}: title_char = "C";
            {1'b1,4'd9,5'd1}: title_char = "R";
            {1'b1,4'd9,5'd2}: title_char = "Y";
            {1'b1,4'd9,5'd3}: title_char = "S";
            {1'b1,4'd9,5'd4}: title_char = "T";
            {1'b1,4'd9,5'd5}: title_char = "A";
            {1'b1,4'd9,5'd6}: title_char = "L";
            {1'b1,4'd9,5'd7}: title_char = " ";
            {1'b1,4'd9,5'd8}: title_char = "F";
            {1'b1,4'd9,5'd9}: title_char = "O";
            {1'b1,4'd9,5'd10}: title_char = "R";
            {1'b1,4'd9,5'd11}: title_char = "E";
            {1'b1,4'd9,5'd12}: title_char = "V";
            {1'b1,4'd9,5'd13}: title_char = "E";
            {1'b1,4'd9,5'd14}: title_char = "R";
        default: title_char = " ";
    endcase
endfunction

function [7:0] hint_char(input [4:0] idx);
    case (idx) // "UP/DN TRACK  B PLAY/STOP", 24 chars
            5'd0: hint_char = "U"; 5'd1: hint_char = "P";
            5'd2: hint_char = "/"; 5'd3: hint_char = "D";
            5'd4: hint_char = "N"; 5'd5: hint_char = " ";
            5'd6: hint_char = "T"; 5'd7: hint_char = "R";
            5'd8: hint_char = "A"; 5'd9: hint_char = "C";
            5'd10: hint_char = "K"; 5'd11: hint_char = " ";
            5'd12: hint_char = " "; 5'd13: hint_char = "B";
            5'd14: hint_char = " "; 5'd15: hint_char = "P";
            5'd16: hint_char = "L"; 5'd17: hint_char = "A";
            5'd18: hint_char = "Y"; 5'd19: hint_char = "/";
            5'd20: hint_char = "S"; 5'd21: hint_char = "T";
            5'd22: hint_char = "O"; 5'd23: hint_char = "P";
        default: hint_char = " ";
    endcase
endfunction

function [7:0] header_char(input [4:0] idx);
    case (idx) // "SOUND TEST", 10 chars
        5'd0: header_char = "S"; 5'd1: header_char = "O";
        5'd2: header_char = "U"; 5'd3: header_char = "N";
        5'd4: header_char = "D"; 5'd5: header_char = " ";
        5'd6: header_char = "T"; 5'd7: header_char = "E";
        5'd8: header_char = "S"; 5'd9: header_char = "T";
        default: header_char = " ";
    endcase
endfunction

// "LOADING" / "PLAYING" / "STOPPED", 7 chars each
function [7:0] status_char(input [4:0] idx, input rdy, input play);
    case (idx)
        5'd0: status_char = !rdy ? "L" : play ? "P" : "S";
        5'd1: status_char = !rdy ? "O" : play ? "L" : "T";
        5'd2: status_char = !rdy ? "A" : play ? "A" : "O";
        5'd3: status_char = !rdy ? "D" : play ? "Y" : "P";
        5'd4: status_char = !rdy ? "I" : play ? "I" : "P";
        5'd5: status_char = !rdy ? "N" : play ? "N" : "E";
        5'd6: status_char = !rdy ? "G" : play ? "G" : "D";
        default: status_char = " ";
    endcase
endfunction

// ------------------------------------------------------------ font ROM
// 5x7 glyphs, rows top to bottom, leftmost pixel is the MSB of each row.
function font_pixel;
    input [7:0] ch;
    input [2:0] row;
    input [2:0] col;
    reg [34:0] g;
    reg [4:0]  rbits;
    begin
        case (ch)
                "A": g = 35'b01110100011000111111100011000110001;
                "B": g = 35'b11110100011000111110100011000111110;
                "C": g = 35'b01110100011000010000100001000101110;
                "D": g = 35'b11100100101000110001100011001011100;
                "E": g = 35'b11111100001000011110100001000011111;
                "F": g = 35'b11111100001000011110100001000010000;
                "G": g = 35'b01110100011000010111100011000101111;
                "H": g = 35'b10001100011000111111100011000110001;
                "I": g = 35'b01110001000010000100001000010001110;
                "J": g = 35'b00111000100001000010000101001001100;
                "K": g = 35'b10001100101010011000101001001010001;
                "L": g = 35'b10000100001000010000100001000011111;
                "M": g = 35'b10001110111010110101100011000110001;
                "N": g = 35'b10001110011010110011100011000110001;
                "O": g = 35'b01110100011000110001100011000101110;
                "P": g = 35'b11110100011000111110100001000010000;
                "Q": g = 35'b01110100011000110001101011001001101;
                "R": g = 35'b11110100011000111110101001001010001;
                "S": g = 35'b01111100001000001110000010000111110;
                "T": g = 35'b11111001000010000100001000010000100;
                "U": g = 35'b10001100011000110001100011000101110;
                "V": g = 35'b10001100011000110001100010101000100;
                "W": g = 35'b10001100011000110101101011010101010;
                "X": g = 35'b10001010100010000100001000101010001;
                "Y": g = 35'b10001100010101000100001000010000100;
                "Z": g = 35'b11111000010001000100010001000011111;
                "0": g = 35'b01110100011001110101110011000101110;
                "1": g = 35'b00100011000010000100001000010001110;
                "2": g = 35'b01110100010000100110010001000011111;
                "3": g = 35'b11111000100010000010000011000101110;
                "4": g = 35'b00010001100101010010111110001000010;
                "5": g = 35'b11111100001111000001000011000101110;
                "6": g = 35'b00110010001000011110100011000101110;
                "7": g = 35'b11111000010001000100010000100001000;
                "8": g = 35'b01110100011000101110100011000101110;
                "9": g = 35'b01110100011000101111000010001001100;
                " ": g = 35'b00000000000000000000000000000000000;
                "<": g = 35'b00010001000100010000010000010000010;
                ">": g = 35'b01000001000001000001000100010001000;
                "/": g = 35'b00001000100001000100010000100010000;
                "-": g = 35'b00000000000000001110000000000000000;

            default: g = 35'd0;
        endcase
        rbits = g[((3'd6 - row) * 5) +: 5];
        font_pixel = (col < 3'd5) ? rbits[3'd4 - col] : 1'b0;
    end
endfunction

// ------------------------------------------------------------ geometry
// Character index/column counters, advanced with x on pxl_cen so
// they always match the current pixel. No dividers.
//   idx12/col12: 12 px cells from x=8 (header + track list, x2)
//   idx6/col6:   6 px cells from x=56 (status + hint, x1;
//                status starts 8 cells in, at x=104)
reg [4:0] idx12, idx6;
reg [3:0] col12;
reg [2:0] col6;

always @(posedge clk) begin
    if (rst || LHBL) begin
        idx12 <= 5'd0; col12 <= 4'd0;
        idx6  <= 5'd0; col6  <= 3'd0;
    end else if (pxl_cen) begin
        if (x == 9'd7) begin idx12 <= 5'd0; col12 <= 4'd0; end
        else if (x >= 9'd8 && x < 9'd247) begin
            if (col12 == 4'd11) begin col12 <= 4'd0; idx12 <= idx12 + 5'd1; end
            else col12 <= col12 + 4'd1;
        end
        if (x == 9'd55) begin idx6 <= 5'd0; col6 <= 3'd0; end
        else if (x >= 9'd56 && x < 9'd199) begin
            if (col6 == 3'd5) begin col6 <= 3'd0; idx6 <= idx6 + 5'd1; end
            else col6 <= col6 + 3'd1;
        end
    end
end

wire [3:0] nrows = japan ? 4'd8 : 4'd9;
wire       in_list = enable && (x < 9'd256) &&
                     (y >= 9'd46) && (y < 9'd46 + {nrows, 4'b0000});
wire [3:0] row_idx = (y - 9'd46) >> 4; // valid while in_list
// Life Force (Japan) has no track 8: its last row is track 9.
wire [3:0] row_track = (japan && row_idx == 4'd7) ? 4'd9
                                                   : row_idx + 4'd1;
wire       selected = in_list && (row_track == track);
wire [8:0] glyph_y = y - 9'd48 - {row_idx, 4'b0000};
wire       in_row_text = in_list && (glyph_y < 9'd14) &&
                         (x >= 9'd8) && (x < 9'd248);

wire in_header = enable && (y >= 9'd14) && (y < 9'd28) &&
                 (x >= 9'd68) && (x < 9'd188);
wire in_status = enable && (y >= 9'd32) && (y < 9'd39) &&
                 (x >= 9'd104) && (x < 9'd146);
wire in_hint   = enable && (y >= 9'd202) && (y < 9'd209) &&
                 (x >= 9'd56) && (x < 9'd200);

wire [7:0] row_digit = 8'h30 + {4'd0, row_track};
wire [7:0] list_char = (idx12 == 5'd0) ? (selected ? ">" : " ") :
                       (idx12 == 5'd1) ? row_digit :
                       (idx12 == 5'd2) ? " " :
                       title_char(japan, row_track, idx12 - 5'd3);

// One shared font lookup: only one line is active at a time.
wire [7:0] ch  = in_header   ? header_char(idx12 - 5'd5) :
                 in_row_text ? list_char :
                 in_status   ? status_char(idx6 - 5'd8, ready, playing) :
                               hint_char(idx6);
wire [2:0] row = in_header   ? ((y - 9'd14) >> 1) :
                 in_row_text ? (glyph_y >> 1) :
                 in_status   ? (y - 9'd32) : (y - 9'd202);
wire [2:0] col = (in_header || in_row_text) ? col12[3:1] : col6;
wire       pix = (in_header || in_row_text || in_status || in_hint) &&
                 font_pixel(ch, row, col);

// ------------------------------------------------------------ output
reg [7:0] r_out, g_out, b_out;
always @* begin
    if (!enable) begin
        r_out = red_in;
        g_out = green_in;
        b_out = blue_in;
    end else if (pix && in_header) begin
        r_out = 8'd255; g_out = 8'd208; b_out = 8'd64;  // amber
    end else if (pix && in_status && !ready) begin
        r_out = 8'd160; g_out = 8'd200; b_out = 8'd255; // pale blue
    end else if (pix && in_status && playing) begin
        r_out = 8'd80;  g_out = 8'd255; b_out = 8'd128; // green
    end else if (pix && in_status) begin
        r_out = 8'd255; g_out = 8'd96;  b_out = 8'd96;  // red
    end else if (pix && in_row_text && selected && idx12 == 5'd0) begin
        r_out = 8'd255; g_out = 8'd208; b_out = 8'd64;  // ">" amber
    end else if (pix && in_row_text && selected) begin
        r_out = 8'd255; g_out = 8'd255; b_out = 8'd255; // white
    end else if (pix && in_row_text) begin
        r_out = 8'd150; g_out = 8'd150; b_out = 8'd150; // grey
    end else if (pix) begin
        r_out = 8'd160; g_out = 8'd200; b_out = 8'd255; // hint
    end else if (selected) begin
        r_out = 8'd0;   g_out = 8'd72;  b_out = 8'd88;  // band
    end else begin
        r_out = 8'd0;   g_out = 8'd0;   b_out = 8'd0;   // black
    end
end

// Registered output: breaks the counter->char->font->RGB path at
// one master clock (1/8 pixel), uniformly for screen and passthrough.
reg [7:0] red_r, green_r, blue_r;
always @(posedge clk) begin
    red_r   <= r_out;
    green_r <= g_out;
    blue_r  <= b_out;
end
assign red   = red_r;
assign green = green_r;
assign blue  = blue_r;

endmodule
`default_nettype wire
