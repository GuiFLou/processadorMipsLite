`timescale 1ns / 1ps

// Kernel tb_trap.cms com dispatch(). A folha 3584 testa a proteção do modo
// usuário com o timer desligado; a 3072 recebe o sort do HD (setor 28) e
// roda com o timer de 50 ligado. Se tb_trap.cms mudar, tb_trap.txt precisa
// ser recompilado.

module tb_trap;
    reg         CLOCK_50;
    reg  [17:0] SW;
    reg  [3:0]  KEY;
    wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6;
    wire [17:0] LEDR;
    wire [7:0]  LCD_DATA;
    wire        LCD_EN, LCD_RS, LCD_RW, LCD_ON, LCD_BLON;

    Processador_GUI_MIPS #(
        .CPU_DIV(1),
        .BTN_STABLE(3),
        .ROM_FILE("tb_trap.txt"),
        .LCD_T_POWER(8),
        .LCD_T_INIT1(4),
        .LCD_T_INIT2(3),
        .LCD_T_CLEAR(6),
        .LCD_T_CMD(4),
        .LCD_T_SETUP(2),
        .LCD_T_EN(2)
    ) uut (
        .CLOCK_50(CLOCK_50), .SW(SW), .KEY(KEY),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3),
        .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .LEDR(LEDR),
        .LCD_DATA(LCD_DATA), .LCD_EN(LCD_EN), .LCD_RS(LCD_RS),
        .LCD_RW(LCD_RW), .LCD_ON(LCD_ON), .LCD_BLON(LCD_BLON)
    );

    localparam [5:0] OP_ADDI = 6'd1, OP_LW = 6'd15, OP_SW = 6'd16, OP_HLT = 6'd24;
    localparam [5:0] T0 = 6'd8, T1 = 6'd9, T2 = 6'd10, T3 = 6'd11, T4 = 6'd12;
    localparam PROT = 3584;
    localparam PROT_HLT = PROT + 9;

    /* F2 com base $zero: ADDI rd,$zero,imm, SW rd,imm($zero), LW rd,imm($zero). */
    function [31:0] f2;
        input [5:0] op;
        input [5:0] rd;
        input [13:0] imm;
        f2 = {op, rd, 6'd0, imm};
    endfunction

    integer n, k, fails;
    integer commits, ntimer, bad_quantum, nin, nout;
    reg     saw_prot_hlt, prot_bad, user_stall, key_tested, key_bad;

    initial CLOCK_50 = 1'b0;
    always #10 CLOCK_50 = ~CLOCK_50;

    /* Entre duas traps de timer cabem exatamente 50 instruções concluídas;
     * IN e OUT não zeram a contagem, só o ctrl recarrega. */
    always @(posedge uut.clk_cpu) begin
        if (uut.ctrl_write)
            commits = 0;
        if (uut.user_commit)
            commits = commits + 1;
        if (uut.trap_timer) begin
            if (commits != 50)
                bad_quantum = bad_quantum + 1;
            commits = 0;
            ntimer = ntimer + 1;
        end
        if (uut.trap_in)
            nin = nin + 1;
        if (uut.trap_out)
            nout = nout + 1;
        if (uut.user_mode && LEDR[17])
            user_stall = 1'b1;
        if (uut.trap_hlt && uut.pc === PROT_HLT) begin
            saw_prot_hlt = 1'b1;
            if (uut.RF.rf[9] !== 32'd0 || uut.RF.rf[10] !== 32'd0 ||
                uut.RF.rf[12] !== 32'd99 || uut.timer_en)
                prot_bad = 1'b1;
        end
    end

    /* KEY[1] apertado durante o programa não confirma o LCD. */
    initial begin
        key_tested = 1'b0;
        key_bad = 1'b0;
        wait (ntimer == 5);
        @(posedge uut.clk_cpu);
        #1;
        while (!(uut.user_mode && !uut.is_in && !uut.is_out)) begin
            @(posedge uut.clk_cpu);
            #1;
        end
        force uut.enter_pulse = 1'b1;
        @(posedge uut.clk_cpu);
        #1;
        release uut.enter_pulse;
        key_tested = 1'b1;
        key_bad = (uut.disp_ack !== 1'b0);
    end

    initial begin
        fails = 0;
        commits = 0;
        ntimer = 0;
        bad_quantum = 0;
        nin = 0;
        nout = 0;
        saw_prot_hlt = 1'b0;
        prot_bad = 1'b0;
        user_stall = 1'b0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (4) @(posedge CLOCK_50);

        for (k = 0; k < 768; k = k + 1)
            uut.IMEM.mem[3072 + k] = uut.HD.storage[28 * 256 + k];
        /* Fora da janela, a escrita some e a leitura dá 0; 4090 e 4088
         * não respondem ao usuário. Só o SW e o LW em 1600 valem. */
        uut.IMEM.mem[PROT + 0] = f2(OP_ADDI, T0, 14'd99);
        uut.IMEM.mem[PROT + 1] = f2(OP_SW,   T0, 14'd1200);
        uut.IMEM.mem[PROT + 2] = f2(OP_SW,   T0, 14'd4090);
        uut.IMEM.mem[PROT + 3] = f2(OP_ADDI, T3, 14'd3072);
        uut.IMEM.mem[PROT + 4] = f2(OP_SW,   T3, 14'd4088);
        uut.IMEM.mem[PROT + 5] = f2(OP_LW,   T1, 14'd1043);
        uut.IMEM.mem[PROT + 6] = f2(OP_LW,   T2, 14'd4089);
        uut.IMEM.mem[PROT + 7] = f2(OP_SW,   T0, 14'd1600);
        uut.IMEM.mem[PROT + 8] = f2(OP_LW,   T4, 14'd1600);
        uut.IMEM.mem[PROT + 9] = {OP_HLT, 26'd0};
        uut.DRAM.mem[1200] = 32'd0;
        uut.DRAM.mem[1600] = 32'd0;

        repeat (36) @(posedge CLOCK_50);
        KEY[0] = 1'b1;

        for (n = 0; n < 2000000 && !LEDR[16]; n = n + 1)
            @(posedge uut.clk_cpu);

        if (!LEDR[16]) begin
            $display("FAIL kernel nao terminou, pc=%0d user=%b", uut.pc, uut.user_mode);
            fails = fails + 1;
        end else
            $display("PASS kernel terminou em modo privilegiado");

        if (uut.DRAM.mem[1300] !== 32'd2 || uut.DRAM.mem[1400] !== PROT_HLT) begin
            $display("FAIL primeira trap: causa %0d epc %0d",
                     uut.DRAM.mem[1300], uut.DRAM.mem[1400]);
            fails = fails + 1;
        end else
            $display("PASS HLT de usuario: causa 2, epc no proprio HLT");

        if (!saw_prot_hlt || prot_bad) begin
            $display("FAIL protecao: hlt=%b t1=%0d t2=%0d t4=%0d",
                     saw_prot_hlt, uut.DRAM.mem[1027], uut.DRAM.mem[1028],
                     uut.DRAM.mem[1030]);
            fails = fails + 1;
        end else
            $display("PASS leitura fora da janela da 0, ctrl e 4088 ignorados");

        if (uut.DRAM.mem[1200] !== 32'd0 || uut.DRAM.mem[1600] !== 32'd99) begin
            $display("FAIL escrita: ram1200=%0d ram1600=%0d",
                     uut.DRAM.mem[1200], uut.DRAM.mem[1600]);
            fails = fails + 1;
        end else
            $display("PASS escrita so dentro da janela");

        if (nin !== 10 || nout !== 10) begin
            $display("FAIL sort: %0d IN e %0d OUT", nin, nout);
            fails = fails + 1;
        end else
            $display("PASS sort: 10 traps de IN e 10 de OUT");

        for (k = 0; k < 10; k = k + 1)
            if (uut.DRAM.mem[1500 + k] !== 37 + 7 * k) begin
                $display("FAIL saida %0d = %0d, esperava %0d",
                         k, uut.DRAM.mem[1500 + k], 37 + 7 * k);
                fails = fails + 1;
            end
        if (uut.DRAM.mem[1500] === 32'd37 && uut.DRAM.mem[1509] === 32'd100)
            $display("PASS sort preemptado ordenou 37..100");

        if (ntimer < 10 || bad_quantum != 0) begin
            $display("FAIL timer: %0d traps, %0d fora de 50", ntimer, bad_quantum);
            fails = fails + 1;
        end else
            $display("PASS %0d traps de timer, todas apos 50 instrucoes", ntimer);

        if (user_stall || uut.out_reg !== 32'd0) begin
            $display("FAIL IN/OUT de usuario tocaram o periferico: stall=%b out=%0d",
                     user_stall, uut.out_reg);
            fails = fails + 1;
        end else
            $display("PASS IN/OUT de usuario sem stall e sem 7-seg");

        if (!key_tested || key_bad) begin
            $display("FAIL KEY[1] em modo usuario: testado=%b ack=%b", key_tested, uut.disp_ack);
            fails = fails + 1;
        end else
            $display("PASS KEY[1] em modo usuario nao confirma o LCD");

        if (fails == 0)
            $display("PASS tb_trap");
        else
            $display("FAIL tb_trap (%0d)", fails);
        $finish;
    end
endmodule
