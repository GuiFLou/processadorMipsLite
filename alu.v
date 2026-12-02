// alu.v – cobre todas as operações do ISA caseiro
module alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  op,
    input  wire [7:0]  shamt,
    output reg  [31:0] y,
    output reg  [31:0] hi_out,
    output reg  [31:0] lo_out,
    output wire        zero
);
    reg signed [63:0] mult_result;

    // DIV em RTL. O / e o % de 32 bits fazem o Quartus 17.1 inferir lpm_divide
    // e gravar abs_divider sem a entidade alt_u_div_6af (erro 12006).
    // Trunca em direção a zero; o resto fica com o sinal do dividendo.
    function [63:0] div_s;
        input [31:0] n;
        input [31:0] d;
        reg [31:0] un, ud, qbits;
        reg [32:0] acc;
        reg neg_q, neg_r;
        integer i;
        begin
            neg_q = n[31] ^ d[31];
            neg_r = n[31];
            un = n[31] ? (~n + 32'd1) : n;
            ud = d[31] ? (~d + 32'd1) : d;
            qbits = un;
            acc = 33'd0;
            for (i = 0; i < 32; i = i + 1) begin
                acc = {acc[31:0], qbits[31]};
                qbits = {qbits[30:0], 1'b0};
                if (acc >= {1'b0, ud}) begin
                    acc = acc - {1'b0, ud};
                    qbits[0] = 1'b1;
                end
            end
            div_s[31:0]  = neg_q ? (~qbits + 32'd1) : qbits;
            div_s[63:32] = neg_r ? (~acc[31:0] + 32'd1) : acc[31:0];
        end
    endfunction

    always @* begin
        mult_result = 64'sd0;
        hi_out = 32'd0;
        lo_out = 32'd0;

        case (op)
            4'h0: y = a + b;                                // ADD
            4'h1: y = a - b;                                // SUB
            4'h2: y = a & b;                                // AND
            4'h3: y = a | b;                                // OR
            4'h4: y = ~a;                                   // NOT (unário – usa A)
            4'h5: y = a << shamt[4:0];                      // SL
            4'h6: y = $signed(a) >>> shamt[4:0];              // SR (aritmético)
            4'h7: y = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0; // SLT
            4'h8: begin                                      // MULT
                mult_result = $signed({{32{a[31]}}, a}) * $signed({{32{b[31]}}, b});
                hi_out = mult_result[63:32];
                lo_out = mult_result[31:0];
                y = lo_out;
            end
            4'h9: begin                                      // DIV
                if (b == 0) begin
                    hi_out = a;
                    lo_out = 32'hFFFF_FFFF;
                end else begin
                    {hi_out, lo_out} = div_s(a, b);
                end
                y = lo_out;
            end
            4'hA: y = a;                                    // PASS – MOVE
            default: y = 32'hDEAD_BEEF;
        endcase
    end
    assign zero = (y == 32'd0);
endmodule
