`timescale 1ns / 1ps

// Cinco GCD no MLT. Conta, em ciclos de clk_cpu, cada trecho em que o
// LCD está no modo 15 (letra O), o 7-seg segue apagado e o OUT não está
// parado. O relato da placa é esse trecho durando o bastante para ler,
// com o PID mudando. A fresta entre show_pid(15) e o out do kernel é
// curta e de um PID só. Mais de um PID, ou mais de 200 ciclos, é bug.
module tb_gcd_preempt;
    parameter BTN_STABLE = 3;

    reg         CLOCK_50;
    reg  [17:0] SW;
    reg  [3:0]  KEY;
    wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6;
    wire [17:0] LEDR;
    wire [7:0]  LCD_DATA;
    wire        LCD_EN, LCD_RS, LCD_RW, LCD_ON, LCD_BLON;

    Processador_GUI_MIPS #(
        .CPU_DIV(1),
        .BTN_STABLE(BTN_STABLE),
        .ROM_FILE("so.txt"),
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

    initial CLOCK_50 = 1'b0;
    always #10 CLOCK_50 = ~CLOCK_50;

    integer wn, list_idx, guard, n, fails, pid_now, swv;
    integer ina [0:4], inb [0:4], expv [0:4], took [0:4];
    integer out_n;

    reg        armed = 1'b0;
    reg        gap_on = 1'b0;
    integer    gap_cycles;
    integer    gap_mask;
    integer    gap_n;
    integer    max_gap;
    integer    bugs;

    task pulse_key;
        input integer idx;
        begin
            KEY[idx] = 1'b0;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
            KEY[idx] = 1'b1;
            repeat (BTN_STABLE + 20) @(posedge CLOCK_50);
        end
    endtask

    task wait_mode;
        input integer wanted;
        begin
            for (wn = 0; wn < 200000 && uut.disp_mode !== wanted; wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_mode !== wanted) begin
                $display("FAIL modo %0d, ficou %0d", wanted, uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    task wait_row;
        input integer mode, sel, idv, kind;
        begin
            for (wn = 0; wn < 200000 && !(uut.disp_mode === mode[7:0] &&
                 uut.disp_sel === sel[4:0] && uut.disp_id === idv[9:0] &&
                 uut.disp_pid === kind[3:0]); wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_mode !== mode[7:0] || uut.disp_sel !== sel[4:0] ||
                uut.disp_id !== idv[9:0] || uut.disp_pid !== kind[3:0]) begin
                $display("FAIL linha %0d %0d %0d %0d, ficou %0d %0d %0d %0d",
                         mode, sel, idv, kind,
                         uut.disp_mode, uut.disp_sel, uut.disp_id, uut.disp_pid);
                fails = fails + 1;
            end
        end
    endtask

    task open_root;
        begin
            wait_row(20, 0, 0, 1);
            pulse_key(1);
            wait_row(50, 0, 0, 0);
            list_idx = 0;
        end
    endtask

    task step_list;
        input integer dir;
        integer word, kind, key;
        begin
            key = (dir == 3) ? 2 : 3;
            pulse_key(key);
            if (dir == 3)
                list_idx = (list_idx == 10) ? 0 : list_idx + 1;
            else
                list_idx = (list_idx == 0) ? 10 : list_idx - 1;
            if (list_idx == 0) begin
                word = 0;
                kind = 0;
            end else begin
                word = list_idx - 1;
                kind = 3;
            end
            wait_row(50, list_idx, word, kind);
        end
    endtask

    task pick_gcd;
        integer k;
        begin
            open_root();
            for (k = 0; k < 5; k = k + 1)
                step_list(3);
            pulse_key(1);
        end
    endtask

    function integer bits_set;
        input integer m;
        integer c, i;
        begin
            c = 0;
            for (i = 0; i < 10; i = i + 1)
                if (m[i]) c = c + 1;
            bits_set = c;
        end
    endfunction

    always @(posedge uut.clk_cpu) begin
        if (armed) begin
            #1;
            if (uut.disp_mode === 8'd15 && uut.hex_blank === 1'b1 &&
                uut.stall_out === 1'b0) begin
                if (!gap_on) begin
                    gap_on = 1'b1;
                    gap_cycles = 1;
                    gap_mask = 0;
                end else
                    gap_cycles = gap_cycles + 1;
                if (uut.disp_pid < 4'd10)
                    gap_mask = gap_mask | (1 << uut.disp_pid);
            end else if (gap_on) begin
                gap_n = gap_n + 1;
                if (gap_cycles > max_gap)
                    max_gap = gap_cycles;
                $display("GAP n=%0d ciclos=%0d pids=%0d mask=%b fim_modo=%0d fim_pid=%0d blank=%0b stall=%0b out=%0d",
                         gap_n, gap_cycles, bits_set(gap_mask), gap_mask[9:0],
                         uut.disp_mode, uut.disp_pid, uut.hex_blank,
                         uut.stall_out, uut.out_reg);
                if (bits_set(gap_mask) > 1) begin
                    $display("BUG O sem numero atravessou PIDs");
                    bugs = bugs + 1;
                end
                if (gap_cycles > 200) begin
                    $display("BUG O sem numero durou %0d ciclos", gap_cycles);
                    bugs = bugs + 1;
                end
                if (uut.hex_blank === 1'b1 && uut.disp_mode !== 8'd15) begin
                    $display("BUG saiu do O sem acender o visor");
                    bugs = bugs + 1;
                end
                gap_on = 1'b0;
            end
        end
    end

    initial begin
        fails = 0;
        gap_n = 0;
        max_gap = 0;
        bugs = 0;
        out_n = 0;
        gap_cycles = 0;
        gap_mask = 0;
        SW = 0;
        KEY = 4'b1111;
        KEY[0] = 0;
        for (n = 0; n < 5; n = n + 1)
            took[n] = 0;
        ina[0] = 15;  inb[0] = 25; expv[0] = 5;
        ina[1] = 48;  inb[1] = 18; expv[1] = 6;
        ina[2] = 21;  inb[2] = 14; expv[2] = 7;
        ina[3] = 100; inb[3] = 35; expv[3] = 5;
        ina[4] = 89;  inb[4] = 55; expv[4] = 1;

        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1;
        wait_mode(2);
        pulse_key(1);
        wait_mode(1);
        pulse_key(2);
        pulse_key(1);
        wait_mode(7);
        repeat (4) pulse_key(2);
        pulse_key(1);
        for (n = 0; n < 5; n = n + 1)
            pick_gcd();
        $display("ARMADO cinco GCD");
        armed = 1;

        guard = 0;
        while (guard < 8000000 && uut.disp_mode !== 8'd1) begin
            @(posedge uut.clk_cpu);
            #1;
            guard = guard + 1;
            if (uut.stall_in) begin
                pid_now = uut.disp_pid;
                if (pid_now > 4) swv = 0;
                else if (took[pid_now] == 0) begin
                    swv = ina[pid_now];
                    took[pid_now] = 1;
                end else begin
                    swv = inb[pid_now];
                    took[pid_now] = 2;
                end
                SW = swv;
                pulse_key(1);
            end else if (uut.stall_out) begin
                // is_out aparece na borda; out_reg e pid_out gravam na seguinte.
                @(posedge uut.clk_cpu);
                #1;
                if (uut.disp_pid <= 4 &&
                    (uut.out_reg !== expv[uut.disp_pid] ||
                     uut.pid_out[uut.disp_pid] !== expv[uut.disp_pid])) begin
                    $display("FAIL out pid %0d val %0d slot %0d esp %0d",
                             uut.disp_pid, uut.out_reg,
                             uut.pid_out[uut.disp_pid], expv[uut.disp_pid]);
                    fails = fails + 1;
                end
                out_n = out_n + 1;
                pulse_key(1);
            end
        end

        $display("RESUMO gaps=%0d max=%0d bugs=%0d outs=%0d fails=%0d modo=%0d",
                 gap_n, max_gap, bugs, out_n, fails, uut.disp_mode);
        if (bugs == 0 && fails == 0 && out_n == 5 && uut.disp_mode === 8'd1)
            $display("PASS tb_gcd_preempt");
        else
            $display("FAIL tb_gcd_preempt bugs=%0d fails=%0d outs=%0d",
                     bugs, fails, out_n);
        $finish;
    end
endmodule
