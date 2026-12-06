`timescale 1ns / 1ps

// Sessao de quem so usa o menu e responde o que o programa pede.
// Confere o SO e tambem o numero que cada programa coloca no visor:
//   fase 1 (opcao 1, um processo, timer desligado)
//   fase 2 (opcao 2, timer, troca, dois processos)
// A imagem e so.txt + hd_image.txt. Se so.cms mudar, so.txt precisa ser remontado.
module tb_exec;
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

    integer fails;
    integer n;
    integer wn;
    integer guard;
    integer watch_n;
    integer list_idx;
    integer k0, k3, k3071;
    integer round_base;

    integer n_in0, n_in1;
    integer exp0, exp1;
    integer in0 [0:3];
    integer in1 [0:3];
    integer took0, took1;
    integer outs;
    integer out_pid [0:3];
    integer out_val [0:3];
    integer procs;
    integer timer_must;
    integer want_windows;
    integer max_guard;

    integer snap0, snap1;
    integer code0, code1;
    integer win0, win1;
    integer entry_timer;
    integer saw0, saw1;
    integer id0, id1;
    integer id0_set, id1_set;
    integer saw_timer;
    integer saw_alone;
    integer timer_bad;
    integer mashed;
    integer arrows_done;

    integer pid_now;
    integer swv;
    integer got_sw;
    integer same_pid;
    integer trio;
    integer words_ok;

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

    task wait_id;
        input integer wanted;
        begin
            for (wn = 0; wn < 200000 && uut.disp_id !== wanted; wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_id !== wanted) begin
                $display("FAIL id %0d, ficou %0d (sel %0d)",
                         wanted, uut.disp_id, uut.disp_sel);
                fails = fails + 1;
            end
        end
    endtask

    task wait_rearm;
        begin
            for (wn = 0; wn < 200000 && uut.disp_ack !== 1'b0; wn = wn + 1)
                @(posedge uut.clk_cpu);
            if (uut.disp_ack !== 1'b0) begin
                $display("FAIL ack nao zerou no modo %0d", uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    /* Trio do programa na folha, ou janela zerada dos setores 61–63. */
    task mem_ok;
        input integer kind;   // 0 = codigo na IMEM, 1 = janela na RAM
        input integer sector;
        output integer ok;
        integer i;
        integer addr;
        reg [31:0] got;
        reg [31:0] exp;
        begin
            ok = 1;
            for (i = 0; i < 768; i = i + 1) begin
                addr = (sector + (i >> 8)) * 256 + (i & 8'hff);
                exp  = uut.HD.storage[addr];
                if (kind == 0)
                    got = uut.IMEM.mem[3072 + i];
                else
                    got = uut.DRAM.mem[1536 + i];
                if (got !== exp)
                    ok = 0;
            end
        end
    endtask

    task windows_differ;
        output integer diff;
        integer i;
        integer a;
        integer b;
        begin
            diff = 0;
            for (i = 0; i < 768; i = i + 1) begin
                a = (31 + (i >> 8)) * 256 + (i & 8'hff);
                b = (34 + (i >> 8)) * 256 + (i & 8'hff);
                if (uut.HD.storage[a] !== uut.HD.storage[b])
                    diff = 1;
            end
        end
    endtask

    task note_bad;
        input integer cond;
        input [8*80-1:0] msg;
        begin
            if (cond) begin
                $display("FAIL %0s", msg);
                fails = fails + 1;
            end
        end
    endtask

    /* Menu em sel 0. which = 0 RUN, 1 MLT, 2 ARQ. */
    task choose_menu;
        input integer which;
        integer k;
        begin
            for (k = 0; k < which; k = k + 1)
                pulse_key(2);
            @(posedge uut.clk_cpu);
            #1;
            if (uut.disp_mode !== 8'd1 || uut.disp_sel !== which) begin
                $display("FAIL menu which=%0d mode=%0d sel=%0d",
                         which, uut.disp_mode, uut.disp_sel);
                fails = fails + 1;
            end
            pulse_key(1);
        end
    endtask

    task wait_row;
        input integer mode;
        input integer sel;
        input integer idv;
        input integer kind;
        begin
            for (wn = 0; wn < 200000 && !(uut.disp_mode === mode[7:0] &&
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
        begin
            took0 = 0;
            took1 = 0;
            outs = 0;
            snap0 = 0;
            snap1 = 0;
            code0 = 0;
            code1 = 0;
            win0 = 0;
            win1 = 0;
            entry_timer = 0;
            saw0 = 0;
            saw1 = 0;
            id0_set = 0;
            id1_set = 0;
            saw_timer = 0;
            saw_alone = 0;
            timer_bad = 0;
            mashed = 0;
            arrows_done = 0;
        end
    endtask

    /* timer_must: 0 desligado, 1 tem que cortar, 2 armado e o corte e opcional. */
    task observe;
        begin
            snapshot();
            if (uut.cause_reg === 32'd5)
                saw_timer = 1;
            if (uut.disp_mode === 8'd3) begin
                if (uut.disp_pid === 4'd0) begin
                    saw0 = 1;
                    if (!id0_set) begin
                        id0 = uut.disp_id;
                        id0_set = 1;
                    end else if (uut.disp_id !== id0) begin
                        $display("FAIL pid 0 trocou de programa");
                        fails = fails + 1;
                        id0 = uut.disp_id;
                    end
                end
                if (uut.disp_pid === 4'd1) begin
                    saw1 = 1;
                    if (!id1_set) begin
                        id1 = uut.disp_id;
                        id1_set = 1;
                    end else if (uut.disp_id !== id1) begin
                        $display("FAIL pid 1 trocou de programa");
                        fails = fails + 1;
                        id1 = uut.disp_id;
                    end
                end
                if (uut.disp_pid > 4'd1) begin
                    $display("FAIL pid %0d fora da rodada", uut.disp_pid);
                    fails = fails + 1;
                end
            end
            if (timer_must == 0 && (uut.timer_en !== 1'b0 || uut.cause_reg === 32'd5))
                timer_bad = 1;
            if (procs == 2 && saw0 && saw1 &&
                uut.user_mode === 1'b1 && uut.timer_en === 1'b0)
                saw_alone = 1;
        end
    endtask

    task snapshot;
        integer pid;
        integer id;
        integer sector;
        integer ok;
        begin
            if (uut.user_mode === 1'b1 && uut.pc === 32'd3072) begin
                pid = uut.disp_pid;
                id  = uut.disp_id;
                sector = 1 + 3 * id;
                mem_ok(0, sector, ok);
                if (pid == 0 && !snap0) begin
                    snap0 = 1;
                    code0 = ok;
                    mem_ok(1, 61, ok);
                    win0 = ok;
                    entry_timer = uut.timer_en;
                end
                if (pid == 1 && !snap1) begin
                    snap1 = 1;
                    code1 = ok;
                    mem_ok(1, 61, ok);
                    win1 = ok;
                end
            end
        end
    endtask

    task give_input;
        begin
            pid_now = uut.disp_pid;
            note_bad(uut.cause_reg !== 32'd3,
                     "IN sem causa 3");
            note_bad(uut.user_mode !== 1'b0,
                     "IN com a CPU ainda em usuario");
            note_bad(uut.disp_mode !== 8'd14,
                     "IN saiu da tela RUN");
            note_bad(uut.epc < 32'd3072 || uut.epc > 32'd3839,
                     "IN com epc fora da folha");
            note_bad(uut.DRAM.mem[1036] !== 32'd1536,
                     "IN com gp fora da janela");
            note_bad(uut.DRAM.mem[1037] < 32'd1536 || uut.DRAM.mem[1037] > 32'd2303,
                     "IN com sp fora da janela");
            if (pid_now == 0) begin
                if (took0 >= n_in0) begin
                    $display("FAIL processo 0 pediu entrada extra");
                    fails = fails + 1;
                    swv = 0;
                end else begin
                    swv = in0[took0];
                    took0 = took0 + 1;
                end
            end else if (pid_now == 1) begin
                if (took1 >= n_in1) begin
                    $display("FAIL processo 1 pediu entrada extra");
                    fails = fails + 1;
                    swv = 0;
                end else begin
                    swv = in1[took1];
                    took1 = took1 + 1;
                end
            end else begin
                $display("FAIL IN do pid %0d", pid_now);
                fails = fails + 1;
                swv = 0;
            end

            /* A tela RUN tem um item. Setas enquanto o programa espera nao andam. */
            if (!arrows_done) begin
                pulse_key(2);
                pulse_key(3);
                @(posedge uut.clk_cpu);
                #1;
                note_bad(uut.disp_mode !== 8'd14 || uut.disp_sel !== 5'd0 ||
                         uut.disp_pid !== pid_now || !uut.stall_in,
                         "setas durante o IN mudaram a tela");
                arrows_done = 1;
            end

            SW = swv;
            got_sw = 0;
            same_pid = 0;
            watch_n = 0;
            fork
                begin
                    while (watch_n < 300000 && !same_pid) begin
                        @(posedge uut.clk_cpu);
                        #1;
                        watch_n = watch_n + 1;
                        observe();
                        if (uut.DRAM.mem[1025] === swv && uut.disp_pid === pid_now)
                            got_sw = 1;
                        if (got_sw && uut.user_mode === 1'b1 &&
                            uut.disp_pid === pid_now && uut.disp_mode === 8'd3 &&
                            uut.DRAM.mem[1025] === swv)
                            same_pid = 1;
                    end
                end
                begin
                    pulse_key(1);
                end
            join
            if (!same_pid) begin
                $display("FAIL entrada %0d nao voltou ao pid %0d (1025=%0d user=%b modo=%0d)",
                         swv, pid_now, uut.DRAM.mem[1025], uut.user_mode, uut.disp_mode);
                fails = fails + 1;
            end
        end
    endtask

    task take_output;
        begin
            /* out_reg grava na borda em que o OUT privilegiado ja esta no ar. */
            @(posedge uut.clk_cpu);
            #1;
            pid_now = uut.disp_pid;
            note_bad(uut.cause_reg !== 32'd4, "OUT sem causa 4");
            note_bad(uut.user_mode !== 1'b0, "OUT em modo usuario");
            note_bad(uut.disp_mode !== 8'd15, "OUT saiu da tela RUN");
            if (uut.out_reg !== uut.DRAM.mem[1025]) begin
                $display("FAIL OUT pid %0d exibiu %0d e o v0 salvo era %0d",
                         pid_now, uut.out_reg, uut.DRAM.mem[1025]);
                fails = fails + 1;
            end
            if (pid_now == 0 && uut.out_reg !== exp0) begin
                $display("FAIL resultado %0d do primeiro, esperava %0d",
                         uut.out_reg, exp0);
                fails = fails + 1;
            end
            if (pid_now == 1 && uut.out_reg !== exp1) begin
                $display("FAIL resultado %0d do segundo, esperava %0d",
                         uut.out_reg, exp1);
                fails = fails + 1;
            end
            if (outs < 4) begin
                out_pid[outs] = pid_now;
                out_val[outs] = uut.out_reg;
            end
            outs = outs + 1;
            pulse_key(1);
        end
    endtask

    /* Do confirma até a volta ao menu. Os numeros de in0/in1 sao as entradas. */
    task service_round;
        begin
            clear_round();
            guard = 0;
            while (guard < max_guard &&
                   !(snap0 && uut.disp_mode === 8'd1)) begin
                @(posedge uut.clk_cpu);
                #1;
                guard = guard + 1;
                observe();
                if (!mashed && snap0 && uut.disp_mode === 8'd3 &&
                    !uut.stall_in && !uut.stall_out) begin
                    mashed = 1;
                    pulse_key(2);
                    pulse_key(3);
                    @(posedge uut.clk_cpu);
                    #1;
                    note_bad(uut.disp_mode === 8'd3 && uut.disp_sel !== 5'd0,
                             "setas durante RUN mudaram o indice");
                end else if (uut.stall_in) begin
                    give_input();
                end else if (uut.stall_out) begin
                    take_output();
                end
            end

            if (!(snap0 && uut.disp_mode === 8'd1)) begin
                $display("FAIL rodada nao voltou ao menu (modo %0d pid %0d ciclos %0d)",
                         uut.disp_mode, uut.disp_pid, guard);
                fails = fails + 1;
            end
            note_bad(!snap0, "processo 0 nao entrou na folha");
            note_bad(!code0, "folha nao recebeu o codigo do processo 0");
            note_bad(!win0, "janela do processo 0 nao veio limpa dos setores 61-63");
            note_bad(took0 != n_in0, "processo 0 nao consumiu as entradas");
            note_bad(outs != procs, "quantidade de OUT diferente da quantidade de processos");
            note_bad(uut.user_mode !== 1'b0, "voltou ao menu em modo usuario");
            note_bad(uut.timer_en !== 1'b0, "timer ficou ligado no menu");
            note_bad(uut.RF.rf[28] !== 32'd0, "gp do kernel nao voltou a 0");
            note_bad(uut.IMEM.mem[0] !== k0 || uut.IMEM.mem[3] !== k3 ||
                     uut.IMEM.mem[3071] !== k3071,
                     "kernel na IMEM foi alterado");
            if (timer_must == 0) begin
                note_bad(entry_timer != 0, "timer armado com um processo so");
                note_bad(timer_bad, "timer disparou com um processo so");
            end else begin
                note_bad(entry_timer != 1, "timer nao estava armado com dois processos");
                if (timer_must == 1)
                    note_bad(!saw_timer, "quantum nao interrompeu nenhum processo");
            end
            if (procs == 1) begin
                note_bad(saw1, "segundo processo apareceu na opcao de um so");
            end else begin
                note_bad(!snap1, "processo 1 nao entrou na folha");
                note_bad(!code1, "folha nao recebeu o codigo do processo 1");
                note_bad(!win1, "janela do processo 1 nao veio limpa no primeiro despacho");
                note_bad(!saw0 || !saw1, "a tela RUN nao mostrou os dois PIDs");
                note_bad(took1 != n_in1, "processo 1 nao consumiu as entradas");
                note_bad(!saw_alone, "o ultimo processo nao rodou com o timer desligado");
                if (want_windows) begin
                    windows_differ(words_ok);
                    note_bad(!words_ok, "janelas dos dois PIDs ficaram iguais no disco");
                end
            end
        end
    endtask

    task show_round;
        input [8*72-1:0] nome;
        integer i;
        begin
            if (fails == round_base) begin
                $write("PASS %0s", nome);
                for (i = 0; i < outs && i < 4; i = i + 1)
                    $write("  pid%0d:%0d", out_pid[i], out_val[i]);
                $display("");
            end else
                $display("FAIL %0s (%0d)", nome, fails - round_base);
            round_base = fails;
        end
    endtask

    initial begin
        fails = 0;
        round_base = 0;
        SW = 18'd0;
        KEY = 4'b1111;
        KEY[0] = 1'b0;
        repeat (40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;

        wait_mode(8'd2);
        pulse_key(1);
        wait_mode(8'd1);
        k0 = uut.IMEM.mem[0];
        k3 = uut.IMEM.mem[3];
        k3071 = uut.IMEM.mem[3071];
        if (fails == 0)
            $display("PASS boot no menu");
        else
            $display("FAIL boot");

        /* ---------- Fase 1: um programa, do menu ate a volta ---------- */
        $display("-- fase 1: um processo");
        round_base = fails;
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 400000;
        n_in0 = 2;
        n_in1 = 0;
        in0[0] = 4;
        in0[1] = 6;
        exp0 = 12;
        choose_menu(0);
        open_root();
        step_list(3);
        pulse_key(1);
        service_round();
        show_round("fase 1: um processo vai e volta, timer desligado");

        /* Lista da a volta no fim e no começo. O confirmado e o que carrega. */
        $display("-- fase 1: volta na lista, outro programa, janela limpa");
        round_base = fails;
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 400000;
        n_in0 = 1;
        n_in1 = 0;
        in0[0] = 58;
        exp0 = 13;
        choose_menu(0);
        open_root();
        step_list(2);
        note_bad(uut.disp_sel !== 5'd10 || uut.disp_id !== 10'd9 || uut.disp_pid !== 4'd3,
                 "KEY3 em VOLTA nao foi para SORT");
        step_list(3);
        note_bad(uut.disp_sel !== 5'd0 || uut.disp_pid !== 4'd0,
                 "KEY2 em SORT nao voltou para VOLTA");
        for (n = 0; n < 9; n = n + 1)
            step_list(3);
        note_bad(list_idx != 9 || uut.disp_id !== 10'd8, "lista nao parou no programa 9");
        pulse_key(1);
        service_round();
        show_round("fase 1: escolha apos voltar na lista, janela limpa");

        /* ---------- Fase 2 com um so: o timer continua desligado ---------- */
        $display("-- fase 2: quantidade 1");
        round_base = fails;
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 400000;
        n_in0 = 2;
        n_in1 = 0;
        in0[0] = 8;
        in0[1] = 2;
        exp0 = 8;
        choose_menu(1);
        wait_mode(8'd7);
        pulse_key(3);
        @(posedge uut.clk_cpu);
        #1;
        note_bad(uut.disp_mode !== 8'd7 || uut.disp_sel !== 5'd9,
                 "KEY3 em QUANTOS nao voltou ao 10");
        pulse_key(2);
        @(posedge uut.clk_cpu);
        #1;
        note_bad(uut.disp_mode !== 8'd7 || uut.disp_sel !== 5'd0,
                 "KEY2 nao voltou a quantidade 1");
        pulse_key(1);
        open_root();
        step_list(3);
        pulse_key(1);
        service_round();
        show_round("fase 2 com um so: timer desligado");

        /* Dois programas curtos. O codigo da folha troca. O IN nao troca o PID. */
        $display("-- fase 2: dois programas");
        round_base = fails;
        procs = 2;
        timer_must = 2;
        want_windows = 0;
        max_guard = 800000;
        n_in0 = 2;
        n_in1 = 1;
        in0[0] = 10;
        in0[1] = 4;
        in1[0] = 19;
        exp0 = 20;
        exp1 = 10;
        choose_menu(1);
        wait_mode(8'd7);
        pulse_key(2);
        @(posedge uut.clk_cpu);
        #1;
        note_bad(uut.disp_sel !== 5'd1, "quantidade nao ficou em 2");
        pulse_key(1);
        open_root();
        step_list(3);
        pulse_key(1);
        open_root();
        for (n = 0; n < 9; n = n + 1)
            step_list(3);
        pulse_key(1);
        service_round();
        note_bad(id0 !== 0 || id1 !== 8, "os dois programas nao ficaram nos PIDs");
        show_round("fase 2: dois programas, IN nao troca o PID");

        /* Dois fatoriais. O quantum corta. As janelas no disco divergem. */
        $display("-- fase 2: preempcao");
        round_base = fails;
        procs = 2;
        timer_must = 1;
        want_windows = 1;
        max_guard = 2000000;
        n_in0 = 1;
        n_in1 = 1;
        in0[0] = 5;
        in1[0] = 3;
        exp0 = 120;
        exp1 = 6;
        choose_menu(1);
        wait_mode(8'd7);
        pulse_key(2);
        @(posedge uut.clk_cpu);
        #1;
        pulse_key(1);
        open_root();
        step_list(3);
        step_list(3);
        step_list(3);
        note_bad(uut.disp_sel !== 5'd3 || uut.disp_id !== 10'd2,
                 "lista nao parou no fatorial");
        pulse_key(1);
        open_root();
        step_list(3);
        step_list(3);
        step_list(3);
        pulse_key(1);
        service_round();
        note_bad(id0 !== 2 || id1 !== 2, "as duas instancias nao compartilharam o programa");
        show_round("fase 2: preempcao, janelas distintas, ultimo segue sozinho");

        /* A opcao 1 ainda funciona depois da multitarefa. */
        $display("-- fase 1 de novo, depois da fase 2");
        round_base = fails;
        procs = 1;
        timer_must = 0;
        want_windows = 0;
        max_guard = 400000;
        n_in0 = 1;
        n_in1 = 0;
        in0[0] = 7;
        exp0 = 7;
        choose_menu(0);
        open_root();
        for (n = 0; n < 9; n = n + 1)
            step_list(3);
        pulse_key(1);
        service_round();
        show_round("fase 1 outra vez: tabela zerada, janela limpa");

        if (fails == 0)
            $display("PASS tb_exec");
        else
            $display("FAIL tb_exec (%0d)", fails);
        $finish;
    end
endmodule
