`timescale 1ns / 1ps

// Dois casos: os dez programas juntos, e so o decimo pelo caminho
// "1 RUN" (um programa, sem corte no meio).
module tb_dez;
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

    integer fails, n, wn, guard, watch_n, list_idx, hop;
    integer nprocs, timer_must, expect_outs, max_guard;
    integer outs, n_cut, timer_bad, entry_timer, saw_alone, prev_cause;
    integer nin [0:9];
    integer took [0:9];
    integer nexp [0:9];
    integer ngot [0:9];
    integer expv [0:99];
    integer feed [0:159];
    integer snap [0:9];
    integer seen [0:9];
    integer idof [0:9];
    integer out_pid [0:31];
    integer out_val [0:31];
    integer pid_now, sw_full, expect_sw, got_sw, same_pid;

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
            for (wn = 0; wn < 400000 && uut.disp_mode !== wanted; wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_mode !== wanted) begin
                $display("FAIL modo %0d, ficou %0d", wanted, uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    task wait_id;
        input integer wanted;
        begin
            for (wn = 0; wn < 400000 && uut.disp_id !== wanted; wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_id !== wanted) begin
                $display("FAIL programa %0d, ficou %0d", wanted, uut.disp_id);
                fails = fails + 1;
            end
        end
    endtask

    task wait_rearm;
        begin
            for (wn = 0; wn < 400000 && uut.disp_ack !== 1'b0; wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_ack !== 1'b0) begin
                $display("FAIL confirmacao nao zerou");
                fails = fails + 1;
            end
        end
    endtask

    task choose_menu;
        input integer which;
        integer k;
        begin
            for (k = 0; k < which; k = k + 1)
                pulse_key(2);
            @(posedge uut.clk_cpu);
            #1;
            pulse_key(1);
        end
    endtask

    task wait_row;
        input integer mode;
        input integer sel;
        input integer idv;
        input integer kind;
        begin
            for (wn = 0; wn < 400000 && !(uut.disp_mode === mode[7:0] &&
                 uut.disp_sel === sel[4:0] && uut.disp_id === idv[9:0] &&
                 uut.disp_pid === kind[3:0]); wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_mode !== mode[7:0] || uut.disp_sel !== sel[4:0] ||
                uut.disp_id !== idv[9:0] || uut.disp_pid !== kind[3:0]) begin
                $display("FAIL linha modo %0d sel %0d num %0d tipo %0d, ficou %0d %0d %0d %0d",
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

    /* dir 3 avança a lista e aperta KEY[2]. dir 2 volta e aperta KEY[3]. */
    task step_list;
        input integer dir;
        integer word;
        integer kind;
        integer key;
        begin
            if (dir == 3)
                key = 2;
            else
                key = 3;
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

    task clear_round;
        integer p;
        begin
            outs = 0;
            n_cut = 0;
            timer_bad = 0;
            entry_timer = 0;
            saw_alone = 0;
            prev_cause = 0;
            for (p = 0; p < 10; p = p + 1) begin
                took[p] = 0;
                ngot[p] = 0;
                snap[p] = 0;
                seen[p] = 0;
            end
        end
    endtask

    task observe;
        integer p, seen_n;
        begin
            if (uut.user_mode === 1'b1 && uut.pc === 32'd3072) begin
                p = uut.disp_pid;
                if (p < 10 && !snap[p]) begin
                    snap[p] = 1;
                    idof[p] = uut.disp_id;
                    if (p == 0)
                        entry_timer = uut.timer_en;
                    $display("  comeca o processo %0d no programa %0d", p, uut.disp_id);
                end
            end
            if (uut.cause_reg === 32'd5 && prev_cause !== 32'd5)
                n_cut = n_cut + 1;
            prev_cause = uut.cause_reg;
            if (uut.disp_mode === 8'd3 && uut.disp_pid < 10)
                seen[uut.disp_pid] = 1;
            if (timer_must == 0 && (uut.timer_en !== 1'b0 || uut.cause_reg === 32'd5))
                timer_bad = 1;
            seen_n = 0;
            for (p = 0; p < nprocs; p = p + 1)
                if (seen[p])
                    seen_n = seen_n + 1;
            if (nprocs > 1 && seen_n == nprocs &&
                uut.user_mode === 1'b1 && uut.timer_en === 1'b0)
                saw_alone = 1;
        end
    endtask

    task give_input;
        integer p, slot;
        begin
            pid_now = uut.disp_pid;
            p = pid_now;
            if (p > 9 || took[p] >= nin[p]) begin
                $display("FAIL processo %0d pediu entrada demais", p);
                fails = fails + 1;
                sw_full = 0;
            end else begin
                slot = p * 16 + took[p];
                sw_full = feed[slot];
                took[p] = took[p] + 1;
            end
            SW = sw_full[17:0];
            expect_sw = SW[9:0];
            got_sw = 0;
            same_pid = 0;
            watch_n = 0;
            fork
                begin
                    while (watch_n < 400000 && !same_pid) begin
                        @(posedge uut.clk_cpu);
                        #1;
                        watch_n = watch_n + 1;
                        observe();
                        if (uut.DRAM.mem[1025] === expect_sw &&
                            uut.disp_pid === pid_now && uut.user_mode === 1'b1)
                            same_pid = 1;
                    end
                end
                begin
                    pulse_key(1);
                end
            join
            if (!same_pid) begin
                $display("FAIL processo %0d nao recebeu %0d", pid_now, expect_sw);
                fails = fails + 1;
            end else
                $display("  processo %0d leu %0d", pid_now, expect_sw);
        end
    endtask

    task take_output;
        begin
            @(posedge uut.clk_cpu);
            #1;
            if (uut.out_reg !== uut.DRAM.mem[1025] || uut.disp_mode !== 8'd15) begin
                $display("FAIL saida nao veio do processo que estava na tela");
                fails = fails + 1;
            end
            pid_now = uut.disp_pid;
            if (pid_now > 9 || ngot[pid_now] >= nexp[pid_now] ||
                uut.out_reg !== expv[pid_now * 10 + ngot[pid_now]]) begin
                $display("FAIL processo %0d mostrou %0d na saida %0d",
                         pid_now, uut.out_reg, ngot[pid_now]);
                fails = fails + 1;
            end else
                ngot[pid_now] = ngot[pid_now] + 1;
            if (outs < 32) begin
                out_pid[outs] = uut.disp_pid;
                out_val[outs] = uut.out_reg;
            end
            $display("  processo %0d mostrou %0d", uut.disp_pid, uut.out_reg);
            outs = outs + 1;
            pulse_key(1);
        end
    endtask

    task service_round;
        integer p, seen_n;
        begin
            clear_round();
            guard = 0;
            while (guard < max_guard && !(snap[0] && uut.disp_mode === 8'd1)) begin
                @(posedge uut.clk_cpu);
                #1;
                guard = guard + 1;
                observe();
                if (uut.stall_in)
                    give_input();
                else if (uut.stall_out)
                    take_output();
            end
            if (!(snap[0] && uut.disp_mode === 8'd1)) begin
                $display("FAIL nao voltou ao menu (modo %0d)", uut.disp_mode);
                fails = fails + 1;
            end else
                $display("  voltou ao menu");
            seen_n = 0;
            for (p = 0; p < nprocs; p = p + 1) begin
                if (!snap[p] || took[p] != nin[p]) begin
                    $display("FAIL processo %0d entradas %0d/%0d",
                             p, took[p], nin[p]);
                    fails = fails + 1;
                end
                if (ngot[p] != nexp[p]) begin
                    $display("FAIL processo %0d mostrou %0d de %0d resultados",
                             p, ngot[p], nexp[p]);
                    fails = fails + 1;
                end
                if (nprocs == 1 && idof[0] !== 9) begin
                    $display("FAIL o unico programa foi o %0d, nao o decimo", idof[0]);
                    fails = fails + 1;
                end
                if (nprocs != 1 && idof[p] !== p) begin
                    $display("FAIL processo %0d ficou com o programa %0d", p, idof[p]);
                    fails = fails + 1;
                end
                if (seen[p])
                    seen_n = seen_n + 1;
            end
            if (outs != expect_outs) begin
                $display("FAIL %0d saidas, eram %0d", outs, expect_outs);
                fails = fails + 1;
            end
            if (timer_must == 0) begin
                if (entry_timer != 0 || timer_bad || n_cut != 0) begin
                    $display("FAIL houve corte com um programa so (%0d)", n_cut);
                    fails = fails + 1;
                end else
                    $display("  sem corte no meio");
            end else begin
                if (entry_timer != 1 || n_cut == 0) begin
                    $display("FAIL os dez nao foram interrompidos (cortes %0d)", n_cut);
                    fails = fails + 1;
                end else
                    $display("  interrompido no meio %0d vezes", n_cut);
                if (!saw_alone) begin
                    $display("FAIL o ultimo nao seguiu sozinho");
                    fails = fails + 1;
                end else
                    $display("  o ultimo seguiu sem corte");
            end
            if (seen_n != nprocs) begin
                $display("FAIL so %0d processos apareceram", seen_n);
                fails = fails + 1;
            end
        end
    endtask

    task show;
        input [8*64-1:0] nome;
        begin
            if (fails == 0)
                $display("PASS %0s", nome);
            else
                $display("FAIL %0s (%0d)", nome, fails);
        end
    endtask

    initial begin
        fails = 0;
        SW = 0;
        KEY = 4'b1111;
        KEY[0] = 0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1;

        wait_mode(2);
        pulse_key(1);
        wait_mode(1);

        /* ---------- dez programas ---------- */
        $display("-- dez programas");
        nprocs = 10;
        timer_must = 1;
        expect_outs = 19;
        max_guard = 20000000;
        nin[0] = 2; feed[0] = 2; feed[1] = 2;
        nin[1] = 7;
        for (n = 0; n < 6; n = n + 1)
            feed[16 + n] = 1;
        feed[22] = 1;
        nin[2] = 1; feed[32] = 1;
        nin[3] = 1; feed[48] = 1;
        nin[4] = 2; feed[64] = 4; feed[65] = 2;
        nin[5] = 5;
        for (n = 0; n < 5; n = n + 1)
            feed[80 + n] = 2;
        nin[6] = 1; feed[96] = 1;
        nin[7] = 2; feed[112] = 2; feed[113] = 1;
        nin[8] = 1; feed[128] = 9;
        nin[9] = 10;
        for (n = 0; n < 10; n = n + 1)
            feed[144 + n] = 1;
        for (n = 0; n < 10; n = n + 1)
            nexp[n] = 0;
        nexp[0] = 1; expv[0] = 2;
        nexp[1] = 1; expv[10] = 5;
        nexp[2] = 1; expv[20] = 1;
        nexp[3] = 1; expv[30] = 0;
        nexp[4] = 1; expv[40] = 2;
        nexp[5] = 1; expv[50] = 2;
        nexp[6] = 1; expv[60] = 1;
        nexp[7] = 1; expv[70] = 2;
        nexp[8] = 1; expv[80] = 9;
        nexp[9] = 10;
        for (n = 0; n < 10; n = n + 1)
            expv[90 + n] = 1;
        choose_menu(1);
        wait_mode(7);
        for (n = 0; n < 9; n = n + 1)
            pulse_key(2);
        pulse_key(1);
        for (n = 0; n < 10; n = n + 1) begin
            open_root();
            for (hop = 0; hop < n + 1; hop = hop + 1)
                step_list(3);
            pulse_key(1);
        end
        service_round();
        show("dez programas juntos");
        if (fails != 0)
            $display("FAIL tb_dez (%0d)", fails);
        else begin
        $display("-- decimo programa, um so");
        fails = 0;
        nprocs = 1;
        timer_must = 0;
        expect_outs = 10;
        max_guard = 2000000;
        nin[0] = 10;
        feed[0] = 4; feed[1] = 9; feed[2] = 1; feed[3] = 7; feed[4] = 3;
        feed[5] = 8; feed[6] = 2; feed[7] = 6; feed[8] = 5; feed[9] = 0;
        for (n = 0; n < 10; n = n + 1)
            nexp[n] = 0;
        nexp[0] = 10;
        for (n = 0; n < 10; n = n + 1)
            expv[n] = n;
        choose_menu(0);
        open_root();
        for (n = 0; n < 10; n = n + 1)
            step_list(3);
        if (uut.disp_sel !== 5'd10 || uut.disp_id !== 10'd9) begin
            $display("FAIL lista parada em sel %0d num %0d", uut.disp_sel, uut.disp_id);
            fails = fails + 1;
        end else
            $display("  lista parada no programa 10");
        pulse_key(1);
        service_round();
        for (n = 0; n < 10; n = n + 1) begin
            if (out_pid[n] !== 0 || out_val[n] !== n) begin
                $display("FAIL saida %0d foi processo %0d valor %0d",
                         n, out_pid[n], out_val[n]);
                fails = fails + 1;
            end
        end
        if (fails == 0)
            $display("  ordem mostrada: 0 1 2 3 4 5 6 7 8 9");
        show("decimo programa pelo caminho de um so");

        if (fails == 0)
            $display("PASS tb_dez");
        else
            $display("FAIL tb_dez (%0d)", fails);
        end
        $finish;
    end
endmodule
