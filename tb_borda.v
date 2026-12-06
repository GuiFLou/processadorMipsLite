`timescale 1ns / 1ps

// Bordas do menu e da rodada, e o apagar de um programa que esta na raiz.
// A sessao que cria pasta, move e depois roda com e sem preempcao e o tb_uso.
// Textos da tela, mudar de ideia no menu, nao sair da lista sem Enter,
// visor parado, chave esquecida, numero alem das 10 chaves, Enter na troca
// de tela, reinicio no meio, tres programas e os dez.
module tb_borda;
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

    integer fails, n, wn, guard, watch_n, list_idx, round_base, hop;
    integer sig0;
    integer nprocs, timer_must, expect_outs, max_guard, race_enter;
    integer outs, saw_timer, saw_alone, timer_bad, entry_timer;
    integer mashed, arrows_done;
    integer nin [0:9];
    integer took [0:9];
    integer nexp [0:9];
    integer ngot [0:9];
    integer expv [0:99];
    integer feed [0:159];
    integer snap [0:9];
    integer code_ok [0:9];
    integer win_ok [0:9];
    integer seen [0:9];
    integer idof [0:9];
    integer idset [0:9];
    integer pid_now, sw_full, expect_sw, got_sw, same_pid;
    integer i, ok, raced;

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
                $display("FAIL id %0d, ficou %0d", wanted, uut.disp_id);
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

    task wait_disp_sw;
        input integer wanted;
        begin
            @(posedge uut.clk_cpu);
            #1;
            for (wn = 0; wn < 2000000 && !(uut.memWrite && uut.is_disp_ctx &&
                                           uut.rf_b[7:0] == wanted); wn = wn + 1) begin
                @(posedge uut.clk_cpu);
                #1;
            end
            if (wn == 2000000) begin
                $display("FAIL a tela %0d nao foi escrita", wanted);
                fails = fails + 1;
            end
        end
    endtask

    task enter_now;
        begin
            force uut.enter_pulse = 1'b1;
            @(posedge uut.clk_cpu);
            #1;
            release uut.enter_pulse;
        end
    endtask

    task show_screen;
        integer c;
        begin
            $write("  tela \"");
            for (c = 0; c < 16; c = c + 1) $write("%c", uut.u_lcd.line1[c]);
            $write("\" / \"");
            for (c = 0; c < 16; c = c + 1) $write("%c", uut.u_lcd.line2[c]);
            $display("\"");
        end
    endtask

    /* 16 caracteres, espacos no fim. O primeiro caractere fica no byte alto. */
    task wait_line;
        input integer row;
        input [127:0] text;
        integer g, c, good;
        reg [7:0] expc, gotc;
        begin
            g = 0;
            good = 0;
            while (g < 8000 && !good) begin
                @(posedge CLOCK_50);
                good = 1;
                for (c = 0; c < 16; c = c + 1) begin
                    expc = text[8*(15-c) +: 8];
                    if (row == 1)
                        gotc = uut.u_lcd.line1[c];
                    else
                        gotc = uut.u_lcd.line2[c];
                    if (gotc !== expc)
                        good = 0;
                end
                g = g + 1;
            end
            if (!good) begin
                $display("FAIL texto da linha %0d", row);
                show_screen();
                fails = fails + 1;
            end
        end
    endtask

    task mem_ok;
        input integer kind;
        input integer sector;
        output integer good;
        integer w;
        integer addr;
        reg [31:0] got, exp;
        begin
            good = 1;
            for (w = 0; w < 768; w = w + 1) begin
                addr = (sector + (w >> 8)) * 256 + (w & 8'hff);
                exp = uut.HD.storage[addr];
                if (kind == 0)
                    got = uut.IMEM.mem[3072 + w];
                else
                    got = uut.DRAM.mem[1536 + w];
                if (got !== exp)
                    good = 0;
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
            if (uut.disp_mode !== 8'd1 || uut.disp_sel !== which) begin
                $display("FAIL menu opcao %0d, sel %0d", which, uut.disp_sel);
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
            saw_timer = 0;
            saw_alone = 0;
            timer_bad = 0;
            entry_timer = 0;
            mashed = 0;
            arrows_done = 0;
            raced = 0;
            for (p = 0; p < 10; p = p + 1) begin
                took[p] = 0;
                ngot[p] = 0;
                snap[p] = 0;
                code_ok[p] = 0;
                win_ok[p] = 0;
                seen[p] = 0;
                idset[p] = 0;
            end
        end
    endtask

    task observe;
        integer p, id, sector, good, seen_n;
        begin
            if (uut.user_mode === 1'b1 && uut.pc === 32'd3072) begin
                p = uut.disp_pid;
                id = uut.disp_id;
                if (p < 10 && !snap[p]) begin
                    sector = 1 + 3 * id;
                    mem_ok(0, sector, good);
                    code_ok[p] = good;
                    mem_ok(1, 61, good);
                    win_ok[p] = good;
                    snap[p] = 1;
                    if (p == 0)
                        entry_timer = uut.timer_en;
                end
            end
            if (uut.cause_reg === 32'd5)
                saw_timer = 1;
            if (uut.disp_mode === 8'd3 && uut.disp_pid < 10) begin
                p = uut.disp_pid;
                seen[p] = 1;
                if (!idset[p]) begin
                    idof[p] = uut.disp_id;
                    idset[p] = 1;
                end else if (uut.disp_id !== idof[p]) begin
                    $display("FAIL o processo %0d mudou de programa", p);
                    fails = fails + 1;
                    idof[p] = uut.disp_id;
                end
            end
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
                slot = p*16 + took[p];
                sw_full = feed[slot];
                took[p] = took[p] + 1;
            end
            if (uut.cause_reg !== 32'd3 || uut.user_mode !== 1'b0 ||
                uut.disp_mode !== 8'd14) begin
                $display("FAIL entrada fora do programa em execucao");
                fails = fails + 1;
            end
            if (!arrows_done) begin
                pulse_key(2);
                pulse_key(3);
                arrows_done = 1;
                if (uut.disp_mode !== 8'd14 || uut.disp_sel !== 0 || !uut.stall_in) begin
                    $display("FAIL setas na hora de digitar mudaram a tela");
                    fails = fails + 1;
                end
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
                        if (uut.DRAM.mem[1025] === expect_sw && uut.disp_pid === pid_now)
                            got_sw = 1;
                        if (got_sw && uut.user_mode === 1'b1 &&
                            uut.disp_pid === pid_now && uut.DRAM.mem[1025] === expect_sw)
                            same_pid = 1;
                    end
                end
                begin
                    pulse_key(1);
                end
            join
            if (!same_pid) begin
                $display("FAIL entrou %0d e o processo %0d recebeu %0d",
                         expect_sw, pid_now, uut.DRAM.mem[1025]);
                fails = fails + 1;
            end
        end
    endtask

    task take_output;
        reg [31:0] shown;
        reg [6:0]  dig;
        integer hold;
        begin
            @(posedge uut.clk_cpu);
            #1;
            if (uut.cause_reg !== 32'd4 || uut.user_mode !== 1'b0 ||
                uut.out_reg !== uut.DRAM.mem[1025]) begin
                $display("FAIL saida %0d diferente do valor do processo %0d",
                         uut.out_reg, uut.DRAM.mem[1025]);
                fails = fails + 1;
            end
            shown = uut.out_reg;
            pid_now = uut.disp_pid;
            if (pid_now > 9 || ngot[pid_now] >= nexp[pid_now] ||
                uut.out_reg !== expv[pid_now * 10 + ngot[pid_now]]) begin
                $display("FAIL processo %0d mostrou %0d na saida %0d",
                         pid_now, uut.out_reg, ngot[pid_now]);
                fails = fails + 1;
            end else
                ngot[pid_now] = ngot[pid_now] + 1;
            dig = HEX0;
            for (hold = 0; hold < 400; hold = hold + 1) begin
                @(posedge uut.clk_cpu);
                #1;
            end
            if (uut.out_reg !== shown || HEX0 !== dig || !uut.stall_out) begin
                $display("FAIL o visor mudou antes da confirmacao");
                fails = fails + 1;
            end
            outs = outs + 1;
            pulse_key(1);
        end
    endtask

    task service_round;
        integer p, seen_n;
        begin
            clear_round();
            guard = 0;
            fork
                begin
                    if (race_enter) begin
                        wait_disp_sw(1);
                        enter_now();
                        raced = 1;
                    end
                end
                begin
                    while (guard < max_guard &&
                           !(snap[0] && uut.disp_mode === 8'd1)) begin
                        @(posedge uut.clk_cpu);
                        #1;
                        guard = guard + 1;
                        observe();
                        if (uut.stall_in)
                            give_input();
                        else if (uut.stall_out)
                            take_output();
                    end
                end
            join
            if (!(snap[0] && uut.disp_mode === 8'd1)) begin
                $display("FAIL nao voltou ao menu (modo %0d, ciclos %0d)",
                         uut.disp_mode, guard);
                fails = fails + 1;
            end
            seen_n = 0;
            for (p = 0; p < nprocs; p = p + 1) begin
                if (!snap[p]) begin
                    $display("FAIL processo %0d nao chegou a rodar", p);
                    fails = fails + 1;
                end
                if (!code_ok[p]) begin
                    $display("FAIL processo %0d rodou outro codigo", p);
                    fails = fails + 1;
                end
                if (!win_ok[p]) begin
                    $display("FAIL processo %0d nao comecou com dados limpos", p);
                    fails = fails + 1;
                end
                if (took[p] != nin[p]) begin
                    $display("FAIL processo %0d consumiu %0d de %0d entradas",
                             p, took[p], nin[p]);
                    fails = fails + 1;
                end
                if (ngot[p] != nexp[p]) begin
                    $display("FAIL processo %0d mostrou %0d de %0d resultados",
                             p, ngot[p], nexp[p]);
                    fails = fails + 1;
                end
                if (seen[p])
                    seen_n = seen_n + 1;
            end
            if (seen_n != nprocs) begin
                $display("FAIL apareceram %0d de %0d processos", seen_n, nprocs);
                fails = fails + 1;
            end
            if (outs != expect_outs) begin
                $display("FAIL %0d saidas, esperadas %0d", outs, expect_outs);
                fails = fails + 1;
            end
            if (uut.user_mode !== 1'b0 || uut.timer_en !== 1'b0) begin
                $display("FAIL voltou ao menu ainda executando");
                fails = fails + 1;
            end
            if (timer_must == 0) begin
                if (entry_timer != 0 || timer_bad) begin
                    $display("FAIL o corte ligou com um processo so");
                    fails = fails + 1;
                end
            end else begin
                if (entry_timer != 1) begin
                    $display("FAIL o corte nao armou com varios processos");
                    fails = fails + 1;
                end
                if (timer_must == 1 && !saw_timer) begin
                    $display("FAIL ninguem foi interrompido no meio");
                    fails = fails + 1;
                end
                if (!saw_alone) begin
                    $display("FAIL o ultimo nao seguiu sozinho");
                    fails = fails + 1;
                end
            end
            if (race_enter) begin
                repeat (200) @(posedge uut.clk_cpu);
                if (!raced || uut.disp_mode !== 8'd1 || uut.disp_ack !== 1'b0) begin
                    $display("FAIL Enter na volta ao menu confirmou a tela nova");
                    fails = fails + 1;
                end
            end
        end
    endtask

    task show_round;
        input [8*72-1:0] nome;
        begin
            if (fails == round_base)
                $display("PASS %0s", nome);
            else
                $display("FAIL %0s (%0d)", nome, fails - round_base);
            round_base = fails;
        end
    endtask

    task boot_to_menu;
        begin
            wait_mode(2);
            repeat (30) @(posedge CLOCK_50);
            wait_line(1, "Bem vindo ao    ");
            wait_line(2, "Guindows        ");
            pulse_key(1);
            wait_mode(1);
            repeat (30) @(posedge CLOCK_50);
            wait_line(1, "MENU            ");
            wait_line(2, ">1 RUN          ");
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
        sig0 = uut.HD.storage[0];

        boot_to_menu();
        if (fails == 0)
            $display("PASS boas-vindas e menu escritos por extenso");
        else
            $display("FAIL textos iniciais");
        round_base = fails;

        /* Mudar de ideia entre as tres opcoes e voltar para a primeira. */
        $display("-- menu: mudar de ideia");
        pulse_key(2);
        repeat (20) @(posedge CLOCK_50);
        wait_line(2, ">2 MLT          ");
        pulse_key(2);
        repeat (20) @(posedge CLOCK_50);
        wait_line(2, ">3 ARQ          ");
        pulse_key(3);
        repeat (20) @(posedge CLOCK_50);
        wait_line(2, ">2 MLT          ");
        pulse_key(3);
        repeat (20) @(posedge CLOCK_50);
        wait_line(1, "MENU            ");
        wait_line(2, ">1 RUN          ");
        if (uut.disp_sel !== 0) begin
            $display("FAIL voltou para a opcao %0d", uut.disp_sel);
            fails = fails + 1;
        end
        show_round("menu: foi ate arquivos, voltou e ficou em executar");

        /* Arquivos: caminha e nao mexe no disco. O reset so sai da opcao. */
        $display("-- arquivos");
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "PASTA           ");
        wait_line(2, ">VOLTA          ");
        pulse_key(1);
        wait_mode(1);
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "MENU            ");
        choose_menu(2);
        wait_row(22, 0, 0, 0);
        pulse_key(2);
        wait_row(22, 1, 0, 1);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">RAIZ           ");
        pulse_key(2);
        wait_row(22, 2, 0, 4);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">CRIAR          ");
        pulse_key(3);
        wait_row(22, 1, 0, 1);
        pulse_key(1);
        wait_row(50, 0, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "PROG            ");
        wait_line(2, ">VOLTA          ");
        pulse_key(2);
        wait_row(50, 1, 0, 3);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">AREA           ");
        pulse_key(1);
        wait_row(9, 0, 0, 0);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">MOVER          ");
        pulse_key(2);
        pulse_key(2);
        wait_row(9, 2, 0, 0);
        pulse_key(1);
        wait_row(11, 0, 0, 0);
        pulse_key(2);
        wait_row(11, 1, 0, 0);
        pulse_key(1);
        wait_row(22, 0, 0, 0);
        if (uut.HD.storage[0] !== sig0 || uut.HD.storage[20] !== 32'd1 ||
            uut.HD.storage[84] !== 32'd0 || uut.HD.storage[93] !== 32'd9) begin
            $display("FAIL a opcao de arquivos alterou o disco");
            fails = fails + 1;
        end
        KEY[0] = 1'b0;
        repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
        KEY[0] = 1'b1;
        repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
        boot_to_menu();
        show_round("arquivos: caminha, volta ao menu, disco intacto");

        /* Quantidade: da para errar e voltar. Nao da para sair sem Enter. */
        $display("-- quantidade");
        choose_menu(1);
        wait_mode(7);
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "QUANTOS         ");
        wait_line(2, ">01             ");
        pulse_key(3);
        repeat (20) @(posedge CLOCK_50);
        if (uut.disp_mode !== 8'd7) begin
            $display("FAIL saiu da quantidade sem Enter");
            fails = fails + 1;
        end
        wait_line(2, ">10             ");
        pulse_key(2);
        repeat (20) @(posedge CLOCK_50);
        wait_line(2, ">01             ");
        pulse_key(1);
        open_root();
        repeat (30) @(posedge CLOCK_50);
        wait_line(1, "PROG            ");
        wait_line(2, ">VOLTA          ");
        step_list(3);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">AREA           ");
        step_list(3);
        step_list(3);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">FAT            ");
        if (uut.disp_mode !== 8'd50) begin
            $display("FAIL saiu da lista sem Enter");
            fails = fails + 1;
        end
        for (n = 0; n < 6; n = n + 1)
            step_list(3);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">DIG            ");
        for (n = 0; n < 8; n = n + 1)
            step_list(2);
        repeat (30) @(posedge CLOCK_50);
        wait_line(2, ">AREA           ");
        if (uut.disp_mode !== 8'd50) begin
            $display("FAIL a lista fechou sozinha");
            fails = fails + 1;
        end
        show_round("lista e quantidade: as setas mudam o item, so o Enter sai");

        /* Chaves esquecidas em 4, visor parado, Enter bem na volta ao menu. */
        $display("-- chaves paradas e visor");
        round_base = fails;
        nprocs = 1;
        timer_must = 0;
        expect_outs = 1;
        max_guard = 400000;
        race_enter = 1;
        nin[0] = 2;
        feed[0] = 4;
        feed[1] = 4;
        for (n = 0; n < 10; n = n + 1)
            nexp[n] = 0;
        nexp[0] = 1;
        expv[0] = 8;
        pulse_key(1);
        service_round();
        show_round("chaves esquecidas em 4, visor parado, Enter nao pula o menu");

        /* Bit acima das 10 chaves de entrada nao entra no programa. */
        $display("-- numero grande");
        round_base = fails;
        nprocs = 1;
        timer_must = 0;
        expect_outs = 1;
        max_guard = 400000;
        race_enter = 0;
        nin[0] = 1;
        feed[0] = 1024 + 58;
        for (n = 0; n < 10; n = n + 1)
            nexp[n] = 0;
        nexp[0] = 1;
        expv[0] = 13;
        choose_menu(0);
        open_root();
        for (n = 0; n < 9; n = n + 1)
            step_list(3);
        pulse_key(1);
        service_round();
        show_round("numero acima de 1023: so as 10 chaves entram");

        /* Reinicio no meio de uma entrada. */
        $display("-- reinicio no meio");
        round_base = fails;
        choose_menu(0);
        open_root();
        step_list(3);
        pulse_key(1);
        wait_mode(3);
        guard = 0;
        while (guard < 400000 && !uut.stall_in) begin
            @(posedge uut.clk_cpu);
            guard = guard + 1;
        end
        if (!uut.stall_in) begin
            $display("FAIL o programa nao pediu numero antes do reinicio");
            fails = fails + 1;
        end else begin
            KEY[0] = 1'b0;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            KEY[0] = 1'b1;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
        end
        boot_to_menu();
        if (uut.user_mode !== 1'b0 || uut.timer_en !== 1'b0) begin
            $display("FAIL depois do reinicio ainda havia um programa rodando");
            fails = fails + 1;
        end
        show_round("reinicio no meio: volta a boas-vindas e ao menu");

        /* Tres programas em sequencia de escolha. */
        $display("-- tres programas");
        round_base = fails;
        nprocs = 3;
        timer_must = 2;
        expect_outs = 3;
        max_guard = 2000000;
        race_enter = 0;
        nin[0] = 2; feed[0] = 2; feed[1] = 2;
        nin[1] = 7;
        for (n = 0; n < 6; n = n + 1)
            feed[16 + n] = n + 1;
        feed[16 + 6] = 3;
        nin[2] = 1; feed[32] = 1;
        for (n = 0; n < 10; n = n + 1)
            nexp[n] = 0;
        nexp[0] = 1; expv[0] = 2;
        nexp[1] = 1; expv[10] = 2;
        nexp[2] = 1; expv[20] = 1;
        choose_menu(1);
        wait_mode(7);
        pulse_key(2);
        pulse_key(2);
        @(posedge uut.clk_cpu);
        #1;
        repeat (20) @(posedge CLOCK_50);
        wait_line(2, ">03             ");
        pulse_key(1);
        open_root();
        step_list(3);
        pulse_key(1);
        open_root();
        step_list(3);
        step_list(3);
        pulse_key(1);
        open_root();
        step_list(3);
        step_list(3);
        step_list(3);
        pulse_key(1);
        service_round();
        if (idof[0] !== 0 || idof[1] !== 1 || idof[2] !== 2) begin
            $display("FAIL os tres programas nao ficaram na ordem escolhida");
            fails = fails + 1;
        end
        show_round("tres programas: cada um recebe os proprios numeros");

        /* Os dez, com entradas pequenas. O ordenador imprime dez vezes. */
        $display("-- dez programas");
        round_base = fails;
        nprocs = 10;
        timer_must = 1;
        expect_outs = 19;
        max_guard = 20000000;
        race_enter = 0;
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
        @(posedge uut.clk_cpu);
        #1;
        repeat (20) @(posedge CLOCK_50);
        wait_line(2, ">10             ");
        pulse_key(1);
        for (i = 0; i < 10; i = i + 1) begin
            open_root();
            for (hop = 0; hop < i + 1; hop = hop + 1)
                step_list(3);
            pulse_key(1);
        end
        service_round();
        ok = 1;
        for (n = 0; n < 10; n = n + 1)
            if (idof[n] !== n)
                ok = 0;
        if (!ok) begin
            $display("FAIL a ordem dos dez programas nao foi a da lista");
            fails = fails + 1;
        end
        show_round("dez programas: todos rodam e o menu volta");

        /* Apaga a area. NAO nao grava. SIM zera o ativo e a linha some. */
        $display("-- apagar programa");
        round_base = fails;
        begin : apaga_area
            integer x0, x1, w, a, slot0, id0, sz0, word0, poked;
            x0 = 0;
            for (w = 256; w < 31 * 256; w = w + 1)
                x0 = x0 ^ uut.HD.storage[w];
            slot0 = uut.HD.storage[21];
            id0 = uut.HD.storage[22];
            sz0 = uut.HD.storage[23];
            word0 = uut.HD.storage[84];
            choose_menu(2);
            wait_row(22, 0, 0, 0);
            pulse_key(2);
            wait_row(22, 1, 0, 1);
            pulse_key(1);
            wait_row(50, 0, 0, 0);
            list_idx = 0;
            step_list(3);
            pulse_key(1);
            wait_row(9, 0, 0, 0);
            pulse_key(2);
            pulse_key(2);
            wait_row(9, 2, 0, 0);
            repeat (30) @(posedge CLOCK_50);
            wait_line(2, ">APAGA          ");
            pulse_key(1);
            wait_row(11, 0, 0, 0);
            pulse_key(2);
            wait_row(11, 1, 0, 0);
            repeat (30) @(posedge CLOCK_50);
            wait_line(2, ">NAO            ");
            pulse_key(1);
            wait_row(22, 0, 0, 0);
            if (uut.HD.storage[20] !== 32'd1) begin
                $display("FAIL NAO gravou o ativo");
                fails = fails + 1;
            end
            pulse_key(2);
            wait_row(22, 1, 0, 1);
            pulse_key(1);
            wait_row(50, 0, 0, 0);
            list_idx = 0;
            step_list(3);
            pulse_key(1);
            wait_row(9, 0, 0, 0);
            pulse_key(2);
            pulse_key(2);
            wait_row(9, 2, 0, 0);
            pulse_key(1);
            wait_row(11, 0, 0, 0);
            repeat (30) @(posedge CLOCK_50);
            wait_line(2, ">SIM            ");
            pulse_key(1);
            wait_row(22, 0, 0, 0);
            x1 = 0;
            for (w = 256; w < 31 * 256; w = w + 1)
                x1 = x1 ^ uut.HD.storage[w];
            if (uut.HD.storage[20] !== 32'd0 || uut.HD.storage[21] !== slot0 ||
                uut.HD.storage[22] !== id0 || uut.HD.storage[23] !== sz0 ||
                uut.HD.storage[84] !== word0 || x1 !== x0) begin
                $display("FAIL ativo %0d id %0d codigo %0d",
                         uut.HD.storage[20], uut.HD.storage[22], x1 !== x0);
                fails = fails + 1;
            end
            pulse_key(2);
            wait_row(22, 1, 0, 1);
            pulse_key(1);
            wait_mode(49);
            if (uut.disp_nitems !== 5'd10 || uut.disp_sel !== 5'd0 ||
                uut.disp_pid !== 4'd0) begin
                $display("FAIL lista depois de apagar: modo %0d itens %0d",
                         uut.disp_mode, uut.disp_nitems);
                fails = fails + 1;
            end
            pulse_key(2);
            wait_row(49, 1, 1, 3);
            repeat (30) @(posedge CLOCK_50);
            wait_line(2, ">BUSCA          ");
            KEY[0] = 1'b0;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            KEY[0] = 1'b1;
            repeat (BTN_STABLE + 40) @(posedge CLOCK_50);
            boot_to_menu();
            if (uut.HD.storage[20] !== 32'd0) begin
                $display("FAIL o reset devolveu o programa");
                fails = fails + 1;
            end
            choose_menu(0);
            wait_row(20, 0, 0, 1);
            pulse_key(1);
            wait_row(49, 0, 0, 0);
            pulse_key(2);
            wait_row(49, 1, 1, 3);
            poked = 0;
            for (a = 12; a < 512; a = a + 1) begin
                if (uut.DRAM.mem[a] === 32'd0 &&
                    uut.DRAM.mem[a + 1] === 32'd2 &&
                    uut.DRAM.mem[a + 2] === 32'd3 &&
                    uut.DRAM.mem[a + 3] === 32'd4 &&
                    uut.DRAM.mem[a + 4] === 32'd5 &&
                    uut.DRAM.mem[a + 5] === 32'd6 &&
                    uut.DRAM.mem[a + 6] === 32'd7 &&
                    uut.DRAM.mem[a + 7] === 32'd8 &&
                    uut.DRAM.mem[a + 8] === 32'd9 &&
                    uut.DRAM.mem[a + 9] === 32'd10 &&
                    uut.DRAM.mem[a + 12] === 32'd0 &&
                    uut.DRAM.mem[a + 13] === 32'd1 &&
                    uut.DRAM.mem[a - 12] === 32'd0 &&
                    uut.DRAM.mem[a - 11] === 32'd3) begin
                    uut.DRAM.mem[a + 1] = 32'd1;
                    poked = 1;
                    a = 512;
                end
            end
            if (!poked) begin
                $display("FAIL nao achei o ID da linha para a rodada");
                fails = fails + 1;
            end
            pulse_key(1);
            wait_mode(5);
            repeat (30) @(posedge CLOCK_50);
            wait_line(1, "ERR             ");
            if (uut.user_mode !== 1'b0) begin
                $display("FAIL o ID apagado chegou a rodar");
                fails = fails + 1;
            end
            pulse_key(1);
            wait_mode(1);
        end
        show_round("apagar: ativo 0, some da lista, ID antigo da ERR, codigo igual");

        if (fails == 0)
            $display("PASS tb_borda");
        else
            $display("FAIL tb_borda (%0d)", fails);
        $finish;
    end
endmodule
