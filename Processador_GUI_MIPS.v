// Processador_GUI_MIPS.v – TOP-LEVEL com suporte a JAL, JR e HLT
//  • JAL grava PC+1 no registrador-link ($ra = 31)
//  • JR salta para endereço contido em RS
//  • HLT congela o PC em modo privilegiado; em modo usuário vira trap
//  • Modo usuário: HLT, IN, OUT e o quantum de 50 levam o PC à palavra 3
//
// ===================================================================
//  Estratégia de clock (dois clocks reais)
// ===================================================================
//  Há DOIS domínios de clock no projeto:
//
//    • CLOCK_50  (50 MHz, vindo do oscilador da DE2-115):
//        Divisor, debounce dos KEY e o lcd_controller (tempos do
//        HD44780 em µs/ms; não cabem no clk_cpu).
//
//    • clk_cpu  (~5 kHz com CPU_DIV=5_000):
//        Núcleo — PC, RegFile, RAM, porta B da IMEM e o CSR display_ctx.
//        clk_cpu ≈ 50 MHz / (2·DIV). DIV maior → mais lento.
//
//  CDC (Clock Domain Crossing):
//    CLOCK_50 → clk_cpu: rst_db e os KEY[1..3] debounced entram
//    por 2–3 FFs no clk_cpu; KEY vira pulso de 1 ciclo.
//    clk_cpu → CLOCK_50: mode/id/pid/sel do display_ctx; o LCD
//    sincroniza com 2 FFs e só usa o segundo no catálogo.
// ===================================================================

module Processador_GUI_MIPS #(
    parameter CPU_DIV      = 5_000,         // ~5 kHz em CLOCK_50 (50 MHz / (2·5000))
    parameter BTN_STABLE   = 1_000_000,   // debounce @ 50 MHz; reduzir no testbench
    parameter ROM_FILE     = "so.txt",
    parameter HD_FILE      = "hd_image.txt",
    parameter LCD_T_POWER  = 2_000_000,
    parameter LCD_T_INIT1  = 220_000,
    parameter LCD_T_INIT2  = 6_000,
    parameter LCD_T_CLEAR  = 100_000,
    parameter LCD_T_CMD    = 2_000,
    parameter LCD_T_SETUP  = 3,
    parameter LCD_T_EN     = 20
) (
    input  wire        CLOCK_50,
    input  wire [17:0] SW,
    input  wire [3:0]  KEY,
    output wire [6:0]  HEX0,
    output wire [6:0]  HEX1,
    output wire [6:0]  HEX2,
    output wire [6:0]  HEX3,
    output wire [6:0]  HEX4,
    output wire [6:0]  HEX5,
    output wire [6:0]  HEX6,
    output wire [17:0] LEDR,
    output wire [7:0]  LCD_DATA,
    output wire        LCD_EN,
    output wire        LCD_RS,
    output wire        LCD_RW,
    output wire        LCD_ON,
    output wire        LCD_BLON
);
    /* ========================= GERAÇÃO DO clk_cpu ======================== */
    // clk_cpu ≈ 50 MHz / (2·DIV). Referência rápida:
    //   DIV=12_500_000 → ~2 Hz   | DIV=  5_000 → ~5 kHz
    //   DIV= 1_250_000 → ~20 Hz  | DIV=    1   → metade de CLOCK_50
    // Aumente DIV para clock mais lento, diminua para mais rápido.
    wire clk_cpu;
    divisor_Freq #(.DIV(CPU_DIV)) u_div (
        .clk_in (CLOCK_50),
        .clk_out(clk_cpu)
    );

    /* ========================= RESET ===================================== */
    // 1) Debounce do KEY[0] no domínio rápido (CLOCK_50). Sem isso, o
    //    rebote mecânico do botão geraria múltiplos resets.
    wire rst_raw = ~KEY[0];                 // KEY ativo-baixo
    wire rst_db;
    Debounce #(.STABLE_CNT(BTN_STABLE)) u_rst_db (
        .clk(CLOCK_50), .btn_in(rst_raw), .btn_out(rst_db)
    );

    // 2) Sincronizador de 2 FFs para trazer rst_db (CLOCK_50) ao
    //    domínio do clk_cpu. Evita metaestabilidade na CDC.
    reg rst_sync_0, rst_sync_1;
    always @(posedge clk_cpu) begin
        rst_sync_0 <= rst_db;
        rst_sync_1 <= rst_sync_0;
    end

    // 3) Ao ligar a placa, 15 ciclos de clk_cpu em reset, como um KEY[0].
    reg  [3:0] por_cnt = 4'd0;
    wire       por     = ~&por_cnt;
    always @(posedge clk_cpu)
        if (por)
            por_cnt <= por_cnt + 4'd1;

    wire rst = rst_sync_1 | por;

    /* ========================= BOTÃO "ENTER" (KEY[1]) =================== */
    // Em modo privilegiado, o IN pausa o PC até o usuário apertar KEY[1].
    // O fluxo é:
    //   1) debounce no domínio rápido (CLOCK_50)
    //   2) sincronização de 2 FFs no domínio clk_cpu
    //   3) detector de borda → pulso de EXATAMENTE 1 ciclo de clk_cpu
    // Assim, dois IN consecutivos exigem dois apertos distintos.
    wire enter_raw = ~KEY[1];               // KEY ativo-baixo
    wire enter_db;
    Debounce #(.STABLE_CNT(BTN_STABLE)) u_enter_db (
        .clk(CLOCK_50), .btn_in(enter_raw), .btn_out(enter_db)
    );
    reg enter_s0, enter_s1, enter_s2;
    always @(posedge clk_cpu) begin
        enter_s0 <= enter_db;
        enter_s1 <= enter_s0;
        enter_s2 <= enter_s1;
    end
    wire enter_pulse = enter_s1 & ~enter_s2;

    /* ========================= KEY[2]/KEY[3] (menu LCD) ================= */
    // Mesmo caminho de KEY[1]: debounce @50 MHz, sync e borda em clk_cpu.
    // Durante stall_io as setas são ignoradas. O ciclo do Enter também:
    // nele o stall cai, e uma seta no mesmo pulso moveria o sel.
    // Na placa KEY[3] fica à direita de KEY[2]. KEY[2] avança e KEY[3] recua.
    wire left_raw  = ~KEY[2];
    wire right_raw = ~KEY[3];
    wire left_db, right_db;
    Debounce #(.STABLE_CNT(BTN_STABLE)) u_left_db (
        .clk(CLOCK_50), .btn_in(left_raw), .btn_out(left_db)
    );
    Debounce #(.STABLE_CNT(BTN_STABLE)) u_right_db (
        .clk(CLOCK_50), .btn_in(right_raw), .btn_out(right_db)
    );
    reg left_s0, left_s1, left_s2;
    reg right_s0, right_s1, right_s2;
    always @(posedge clk_cpu) begin
        left_s0  <= left_db;
        left_s1  <= left_s0;
        left_s2  <= left_s1;
        right_s0 <= right_db;
        right_s1 <= right_s0;
        right_s2 <= right_s1;
    end
    wire left_pulse  = left_s1  & ~left_s2;
    wire right_pulse = right_s1 & ~right_s2;

    /* Reset do LCD no domínio CLOCK_50 (independente do rst do CPU). */
    reg rst50_s0, rst50_s1;
    always @(posedge CLOCK_50) begin
        rst50_s0 <= rst_db;
        rst50_s1 <= rst50_s0;
    end
    wire rst_lcd = rst50_s1;

    /* ========================= PROGRAM COUNTER =========================== */
    reg  [31:0] pc;
    wire [31:0] pc_d;
    wire [31:0] pc_plus4 = pc + 32'd1;

    /* ========================= INSTRUCTION MEMORY ======================== */
    wire [31:0] instr;
    wire [11:0] dma_imem_addr;
    wire [31:0] dma_imem_wdata;
    wire        dma_imem_we;
    inst_mem_rw #(.ADDR_W(12), .FILENAME(ROM_FILE)) IMEM (
        .clk     (clk_cpu),
        .addr_a  (pc_d[11:0]),
        .rdata_a (instr),
        .addr_b  (dma_imem_addr),
        .wdata_b (dma_imem_wdata),
        .we_b    (dma_imem_we)
    );

    /* ======== CAMPOS DA INSTRUÇÃO (MIPS-Lite) ================= */
    wire [5:0]  opcode = instr[31:26];
    wire [5:0]  rs     = instr[25:20];
    wire [5:0]  rt     = instr[19:14];
    wire [5:0]  rd     = instr[13:8];
    wire [13:0] imm14  = instr[13:0];
    wire [25:0] jaddr  = instr[25:0];
    wire [7:0]  shamt  = instr[7:0];

    /* ========================= UNIDADE DE CONTROLE ======================= */
    wire regDst, aluSrc, memToReg, regWrite, memWrite;
    wire branchEq, branchNe, jump, jal, jr, halt;
    wire is_in, is_out, isMultDiv;
    wire [3:0] aluOp;
    control_unit CU (
        .opcode(opcode),
        .regDst(regDst), .aluSrc(aluSrc), .memToReg(memToReg),
        .regWrite(regWrite), .memWrite(memWrite),
        .branchEq(branchEq), .branchNe(branchNe),
        .jump(jump), .jal(jal), .jr(jr),
        .halt(halt),
        .is_in(is_in), .is_out(is_out), .isMultDiv(isMultDiv),
        .aluOp(aluOp)
    );

    /* ========================= EXTENSÃO DO IMEDIATO ======================
       Imediatos aritméticos/endereço usam sinal; ANDI/ORI usam máscara
       lógica, então precisam completar os bits altos com zero. */
    wire [31:0] immExt;
    sign_extend #(.IN_W(14)) SE (
        .in (imm14),
        .out(immExt)
    );
    wire        is_logic_imm = (opcode == 6'b001001) || (opcode == 6'b001011);
    wire [31:0] immZeroExt  = {18'b0, imm14};
    wire [31:0] aluImmExt   = is_logic_imm ? immZeroExt : immExt;

    /* ========================= STALL DE I/O ============================== */
    // Em modo privilegiado, IN e OUT congelam o PC até o usuário pulsar KEY[1].
    // IN só escreve no regfile no ciclo do pulso; OUT já atualiza o display
    // enquanto aguarda a confirmação. Em modo usuário, os dois viram trap e
    // não tocam o periférico: quem espera o KEY[1] é o kernel.
    reg         user_mode;
    wire        priv       = !user_mode;
    wire        stall_in   = is_in  & ~enter_pulse & priv;
    wire        stall_out  = is_out & ~enter_pulse & priv;
    wire        stall_io   = stall_in | stall_out;
    wire        hd_stall;
    wire        hd_freeze;
    wire [31:0] in_data    = {22'b0, SW[9:0]};

    /* ========================= REGFILE E SIGN-EXT ======================== */
    localparam [5:0] LO_REG = 6'd61;
    localparam [5:0] HI_REG = 6'd62;

    // Leituras do banco: F1 usa RS/RT; F2 usa RS em rt e, em SW/BEQ/BNE, lê também o campo [25:20].
    // OUT (FI) precisa ler o registrador no campo [25:20] (= 'rs') por rd1.
    wire [5:0] rf_rs1 = (regDst | jr | branchEq | branchNe | is_out) ? rs : rt;
    wire [5:0] rf_rs2 = regDst ? rt : (memWrite ? rs : rt);

    // Destino de escrita: JAL → $ra (31); F1 → RD[13:8]; F2/FI → campo [25:20].
    wire [5:0] writeReg = jal ? 6'd31 : (regDst ? rd : rs);

    // Saídas brutas do banco (rd1/rd2) e versões já com bypass de $hi/$lo.
    // Declaração explícita evita que o Verilog crie wires de 1 bit por
    // inferência implícita.
    wire [31:0] rf_a_raw, rf_b_raw;
    wire [31:0] rf_a, rf_b;
    wire [31:0] rf_wd;
    wire [31:0] data_rd;

    // A DRAM usa leitura sincrona. Um LW da RAM segura o PC por um ciclo
    // e conserva o contexto necessario para o write-back seguinte.
    reg         load_pending;
    reg  [5:0]  load_dst;
    reg  [31:0] load_pc_next;
    wire        load_from_ram;
    wire        in_writeEn = is_in & enter_pulse & !load_pending & priv;

    regfile64 RF (
        .clk (clk_cpu), .rst(rst),
        .we  (!hd_freeze &&
              (load_pending || (regWrite && !load_from_ram) || in_writeEn)),
        .rs1 (rf_rs1),
        .rs2 (rf_rs2),
        .rd  (load_pending ? load_dst : writeReg),
        .wd  (rf_wd),
        .rd1 (rf_a_raw),
        .rd2 (rf_b_raw)
    );

    reg [31:0] hi_reg, lo_reg;
    assign rf_a = (rf_rs1 == LO_REG) ? lo_reg :
                  (rf_rs1 == HI_REG) ? hi_reg :
                                        rf_a_raw;
    assign rf_b = (rf_rs2 == LO_REG) ? lo_reg :
                  (rf_rs2 == HI_REG) ? hi_reg :
                                        rf_b_raw;

    /* ========================= ALU ======================================= */
    wire [31:0] alu_in_b = aluSrc ? aluImmExt : rf_b;
    wire [31:0] alu_y;
    wire [31:0] alu_hi, alu_lo;
    wire        alu_zero;
    alu ALU (
        .a(rf_a), .b(alu_in_b), .op(aluOp), .shamt(shamt),
        .y(alu_y), .hi_out(alu_hi), .lo_out(alu_lo), .zero(alu_zero)
    );

    /* O banco grava 61/62 no ciclo de load_pending (destino load_dst).
     * A leitura de $lo/$hi continua saindo de lo_reg/hi_reg. */
    wire        gpr_commit = !hd_freeze &&
                             (load_pending || (regWrite && !load_from_ram) || in_writeEn);
    wire [5:0]  gpr_dst = load_pending ? load_dst : writeReg;

    always @(posedge clk_cpu) begin
        if (rst) begin
            hi_reg <= 32'd0;
            lo_reg <= 32'd0;
        end else if (isMultDiv && !hd_freeze && !load_pending) begin
            hi_reg <= alu_hi;
            lo_reg <= alu_lo;
        end else if (gpr_commit && gpr_dst == LO_REG) begin
            lo_reg <= rf_wd;
        end else if (gpr_commit && gpr_dst == HI_REG) begin
            hi_reg <= rf_wd;
        end
    end

    /* ========================= HD MMIO 4092–4095 ======================== */
    // Endereço completo: 8188 não pode aliasar 4092. Em modo usuário, LW e SW
    // só alcançam a janela: fora dela a escrita some e a leitura dá 0.
    wire in_window  = (alu_y >= 32'd1536) && (alu_y <= 32'd2303);
    wire is_hd_mmio = priv && (alu_y >= 32'd4092) && (alu_y <= 32'd4095);
    wire is_ram     = (alu_y <= 32'd4087) && (priv || in_window);
    assign load_from_ram = memToReg && is_ram;

    always @(posedge clk_cpu) begin
        if (rst) begin
            load_pending <= 1'b0;
            load_dst     <= 6'd0;
            load_pc_next <= 32'd0;
        end else if (load_pending) begin
            // data_rd ja contem a palavra solicitada no ciclo anterior.
            load_pending <= 1'b0;
        end else if (load_from_ram && !hd_freeze) begin
            load_pending <= 1'b1;
            load_dst     <= writeReg;
            load_pc_next <= pc_plus4;
        end
    end

    /* SW em 4088 desce para usuário: o PC vai para o valor e o modo muda na
     * mesma borda. Só vale com destino na folha; o tb_lcd grava um sentinela
     * nesse endereço e precisa continuar na instrução seguinte. */
    wire pc_load_leaf = (rf_b >= 32'd3072) && (rf_b <= 32'd3839);
    wire pc_load_we = memWrite && priv && (alu_y == 32'd4088) && !hd_freeze &&
                      !load_pending && pc_load_leaf;
    wire is_cause   = priv && (alu_y == 32'd4089);

    wire hd_cmd_write    = memWrite && is_hd_mmio && (alu_y == 32'd4092) && !load_pending;
    wire hd_sector_write = memWrite && is_hd_mmio && (alu_y == 32'd4093) && !load_pending;
    wire hd_addr_write   = memWrite && is_hd_mmio && (alu_y == 32'd4094) && !load_pending;

    wire [31:0] hd_cmd_out;
    wire [31:0] hd_sector_out;
    wire [31:0] hd_addr_out;
    wire [31:0] hd_status_out;

    wire [11:0] dma_ram_addr;
    wire [31:0] dma_ram_wdata;
    wire [31:0] dma_ram_rdata;
    wire        dma_ram_we;

    hd_sim #(
        .HD_FILE(HD_FILE),
        .RAM_ADDR_W(12),
        .RAM_MAX_ADDR(4087),
        .IMEM_ADDR_W(12),
        .IMEM_MAX_ADDR(4095)
    ) HD (
        .clk           (clk_cpu),
        .rst           (rst),
        .reg_cmd_in    (rf_b),
        .reg_sector_in (rf_b),
        .reg_addr_in   (rf_b),
        .cmd_write     (hd_cmd_write),
        .sector_write  (hd_sector_write),
        .addr_write    (hd_addr_write),
        .reg_cmd_out   (hd_cmd_out),
        .reg_sector_out(hd_sector_out),
        .reg_addr_out  (hd_addr_out),
        .reg_status_out(hd_status_out),
        .ram_addr_b    (dma_ram_addr),
        .ram_wdata_b   (dma_ram_wdata),
        .ram_rdata_b   (dma_ram_rdata),
        .ram_we_b      (dma_ram_we),
        .imem_addr_b   (dma_imem_addr),
        .imem_wdata_b  (dma_imem_wdata),
        .imem_we_b     (dma_imem_we),
        .cpu_stall     (hd_stall),
        .cpu_freeze    (hd_freeze)
    );

    wire [31:0] hd_mmio_read =
        (alu_y == 32'd4092) ? hd_cmd_out    :
        (alu_y == 32'd4093) ? hd_sector_out :
        (alu_y == 32'd4094) ? hd_addr_out   :
                              hd_status_out;

    /* ========================= DISPLAY_CTX 4091 ========================= */
    // 4088 desce para usuário e devolve o epc; 4089 lê a causa; 4090 é o ctrl.
    wire is_disp_ctx = priv && (alu_y == 32'd4091);
    wire is_pc_load  = priv && (alu_y == 32'd4088);

    /* ========================= TRAP E QUANTUM ============================ */
    // Em modo usuário, HLT (2), IN (3), OUT (4) e o fim da 50ª instrução
    // concluída (5) sobem para privilegiado e levam o PC à palavra 3, o _trap
    // que o compilador emite no kernel. HLT, IN e OUT não contam como
    // concluídas, então duas causas nunca chegam no mesmo ciclo.
    localparam [31:0] TRAP_VEC = 32'd3;
    localparam [5:0]  QUANTUM  = 6'd50;

    reg  [31:0] epc;
    reg  [31:0] cause_reg;
    reg         timer_en;
    reg  [5:0]  quantum;
    wire        user_ready  = user_mode && !hd_freeze && !hd_stall;
    wire        trap_hlt    = user_ready && halt   && !load_pending;
    wire        trap_in     = user_ready && is_in  && !load_pending;
    wire        trap_out    = user_ready && is_out && !load_pending;
    /* O LW conclui no ciclo de load_pending. */
    wire        user_commit = user_ready &&
                              (load_pending ||
                               (!load_from_ram && !halt && !is_in && !is_out));
    wire        trap_timer  = user_commit && timer_en && (quantum == 6'd1);
    wire        trap        = trap_hlt || trap_in || trap_out || trap_timer;
    wire [31:0] pc_next;
    wire [31:0] commit_next = load_pending ? load_pc_next : pc_next;
    /* ctrl: bit 0 liga o timer, bit 1 recarrega o saldo. */
    wire        ctrl_write  = memWrite && priv && (alu_y == 32'd4090) &&
                              !hd_freeze && !load_pending;

    always @(posedge clk_cpu) begin
        if (rst) begin
            user_mode <= 1'b0;
            epc       <= 32'd0;
            cause_reg <= 32'd0;
            timer_en  <= 1'b0;
            quantum   <= QUANTUM;
        end else begin
            if (pc_load_we)
                user_mode <= 1'b1;
            else if (trap) begin
                user_mode <= 1'b0;
                cause_reg <= trap_hlt ? 32'd2 :
                             trap_in  ? 32'd3 :
                             trap_out ? 32'd4 : 32'd5;
                epc       <= trap_hlt               ? pc :
                             (trap_in || trap_out)  ? pc_plus4 :
                                                      commit_next;
            end

            if (ctrl_write) begin
                timer_en <= rf_b[0];
                if (rf_b[1])
                    quantum <= QUANTUM;
            end else if (trap_timer)
                quantum <= QUANTUM;
            else if (user_commit && timer_en)
                quantum <= quantum - 6'd1;
        end
    end

    /* ========================= DATA MEMORY =============================== */
    data_ram #(.ADDR_W(12)) DRAM (
        .clk     (clk_cpu),
        .addr_a  (alu_y[11:0]),
        .wdata_a (rf_b),
        .rdata_a (data_rd),
        .we_a    (memWrite && is_ram && !hd_freeze && !load_pending),
        .addr_b  (dma_ram_addr),
        .wdata_b (dma_ram_wdata),
        .rdata_b (dma_ram_rdata),
        .we_b    (dma_ram_we)
    );

    reg  [7:0] disp_mode;
    reg  [9:0] disp_id;
    reg  [3:0] disp_pid;
    reg  [4:0] disp_sel;
    reg        disp_ack;
    reg        disp_seen;   // um LW de 4091 já leu o ack em 1
    /* 1 MENU=3, 6 PROG=10, 7 QUANTOS=10.
     * 9 ação de programa=3, 10 ação de pasta=3, 11 SIM/NAO=2,
     * 12 palavra de programa=10, 13 palavra de pasta=8.
     * 20–29 pastas: quantidade = modo−19. 40–50 programas: modo−39.
     * As outras telas têm um item. O modo 3 não entra aqui. */
    wire [4:0] disp_nitems =
        (disp_mode == 8'd1)  ? 5'd3  :
        (disp_mode == 8'd6)  ? 5'd10 :
        (disp_mode == 8'd7)  ? 5'd10 :
        (disp_mode == 8'd9)  ? 5'd3  :
        (disp_mode == 8'd10) ? 5'd3  :
        (disp_mode == 8'd11) ? 5'd2  :
        (disp_mode == 8'd12) ? 5'd10 :
        (disp_mode == 8'd13) ? 5'd8  :
        (disp_mode >= 8'd20 && disp_mode <= 8'd29) ? (disp_mode - 8'd19) :
        (disp_mode >= 8'd40 && disp_mode <= 8'd50) ? (disp_mode - 8'd39) :
                                                     5'd1;
    /* [27] ack, [26:22] sel, [21:18] pid, [17:8] id, [7:0] mode. */
    wire [31:0] disp_ctx_rd = {4'b0, disp_ack, disp_sel, disp_pid, disp_id, disp_mode};

    always @(posedge clk_cpu) begin
        if (rst) begin
            disp_mode <= 8'd0;
            disp_id   <= 10'd0;
            disp_pid  <= 4'd15;
            disp_sel  <= 5'd0;
            disp_ack  <= 1'b0;
        end else if (memWrite && is_disp_ctx && !hd_freeze && !load_pending) begin
            disp_mode <= rf_b[7:0];
            disp_id   <= rf_b[17:8];
            disp_pid  <= rf_b[21:18];
            /* No mesmo modo, um Enter que nenhum LW leu ainda vale para a
             * tela redesenhada. Troca de modo sempre zera o ack. */
            disp_ack  <= (rf_b[7:0] == disp_mode) &&
                         (enter_pulse || (disp_ack && !disp_seen));
            if (rf_b[7:0] != disp_mode)
                disp_sel <= 5'd0;
        end else if (enter_pulse) begin
            /* KEY[1] confirma a tela. No ciclo em que solta IN/OUT, is_in/is_out
             * ainda valem 1, então esse Enter não liga o ack. Em modo usuário
             * o botão é ignorado. O ramo inteiro fica na frente das setas:
             * stall_io cai nesse ciclo. */
            if (!is_in && !is_out && priv)
                disp_ack <= 1'b1;
        end else if (!stall_io && (disp_nitems > 5'd1)) begin
            if (left_pulse) begin
                disp_sel <= (disp_sel + 5'd1 >= disp_nitems) ? 5'd0
                                                            : (disp_sel + 5'd1);
            end else if (right_pulse) begin
                disp_sel <= (disp_sel == 5'd0) ? (disp_nitems - 5'd1)
                                               : (disp_sel - 5'd1);
            end
        end
    end

    always @(posedge clk_cpu) begin
        if (rst || (memWrite && is_disp_ctx && !hd_freeze && !load_pending) ||
            (enter_pulse && !is_in && !is_out && priv))
            disp_seen <= 1'b0;
        else if (memToReg && is_disp_ctx && disp_ack && !load_pending)
            disp_seen <= 1'b1;
    end

    lcd_controller #(
        .T_POWER(LCD_T_POWER),
        .T_INIT1(LCD_T_INIT1),
        .T_INIT2(LCD_T_INIT2),
        .T_CLEAR(LCD_T_CLEAR),
        .T_CMD  (LCD_T_CMD),
        .T_SETUP(LCD_T_SETUP),
        .T_EN   (LCD_T_EN)
    ) u_lcd (
        .clk    (CLOCK_50),
        .rst    (rst_lcd),
        .mode   (disp_mode),
        .prog_id(disp_id),
        .pid    (disp_pid),
        .sel    (disp_sel),
        .LCD_DATA(LCD_DATA),
        .LCD_EN (LCD_EN),
        .LCD_RS (LCD_RS),
        .LCD_RW (LCD_RW),
        .LCD_ON (LCD_ON),
        .LCD_BLON(LCD_BLON)
    );

    /* ========================= WRITE-BACK MUX ============================ */
    wire [31:0] mem_read_value = is_disp_ctx ? disp_ctx_rd :
                                 is_hd_mmio  ? hd_mmio_read :
                                 is_pc_load  ? epc :
                                 is_cause    ? cause_reg :
                                 is_ram      ? data_rd :
                                               32'd0;
    wire [31:0] wb_core = memToReg ? mem_read_value : alu_y;
    assign rf_wd = load_pending ? data_rd :
                   is_in        ? in_data :
                   jal          ? pc_plus4 :
                                  wb_core;

    /* ========================= LÓGICA DE DESVIO ========================== */
    wire        branch_taken  = (branchEq &&  alu_zero) ||
                                (branchNe && ~alu_zero);
    wire [31:0] branch_target = pc_plus4 + immExt;
    wire [31:0] jump_target   = {6'b0, jaddr};
    wire [31:0] jr_target     = rf_a;

    assign pc_next      = (halt | stall_io | hd_stall) ? pc :
                          pc_load_we        ? rf_b :
                          jr                ? jr_target  :
                          jump              ? jump_target :
                          branch_taken      ? branch_target :
                                              pc_plus4;

    /* ========================= PC REGISTER ============================== */
    // pc_d também endereça a IMEM, que lê na mesma borda.
    assign pc_d = rst                         ? 32'd0 :
                  trap                        ? TRAP_VEC :
                  load_pending                ? load_pc_next :
                  (load_from_ram && !hd_freeze) ? pc :
                                                pc_next;

    always @(posedge clk_cpu)
        pc <= pc_d;

    /* ========================= REGISTRADOR DE OUT ======================= */
    // Captura o operando do OUT (FI – campo Reg = bits 25:20 → rf_a) no
    // mesmo ciclo em que a instrução é decodificada. out_reg continua sendo
    // o último OUT privilegiado: os testes leem esse registrador direto.
    reg [31:0] out_reg;
    /* Um resultado por PID (0–9). A marca separa “nunca imprimiu” do valor 0.
     * O show_pid do kernel já gravou disp_pid antes do OUT. */
    reg [31:0] pid_out [0:9];
    reg [9:0]  pid_out_valid;
    integer    pi;
    always @(posedge clk_cpu) begin
        if (rst)         out_reg <= 32'd0;
        else if (is_out && priv && !hd_freeze && !load_pending) out_reg <= rf_a;
    end
    always @(posedge clk_cpu) begin
        if (rst) begin
            pid_out_valid <= 10'b0;
            for (pi = 0; pi < 10; pi = pi + 1)
                pid_out[pi] <= 32'd0;
        end else if (is_out && priv && !hd_freeze && !load_pending) begin
            if (disp_pid <= 4'd9) begin
                pid_out[disp_pid] <= rf_a;
                pid_out_valid[disp_pid] <= 1'b1;
            end
        end else if (memWrite && is_disp_ctx && !hd_freeze && !load_pending &&
                     rf_b[7:0] == 8'd1 && disp_mode != 8'd1) begin
            pid_out_valid <= 10'b0;
        end
    end

    /* ========================= I/O VISUAL =============================== */
    // LEDR fornece feedback visual do estado da máquina:
    //   [9:0]  – eco dos switches (o que será lido pelo próximo IN)
    //   [16]   – HALT  (HLT em modo privilegiado)
    //   [17]   – WAIT  (executando IN ou OUT, aguardando KEY[1])
    assign LEDR[9:0]  = SW[9:0];
    assign LEDR[15:10] = 6'b0;
    assign LEDR[16]   = halt && priv;
    assign LEDR[17]   = stall_io;

    // HEX0..HEX6 mostram o OUT daquele PID, em decimal (BCD):
    // HEX0 = unidade, HEX1 = dezena, ... HEX6 = milhão.
    // Só nos modos 3, 14 e 15, e só se esse PID já imprimiu.
    // Fora desses modos, ou sem marca, os segmentos ficam apagados.
    // Entrar no modo 1 zera as dez marcas e não mexe em out_reg.
    wire [3:0]  hex_slot   = (disp_pid <= 4'd9) ? disp_pid : 4'd0;
    wire        hex_marked = (disp_pid <= 4'd9) && pid_out_valid[hex_slot];
    wire        hex_follow = (disp_mode == 8'd3) || (disp_mode == 8'd14) ||
                             (disp_mode == 8'd15);
    wire        hex_blank  = !(hex_follow && hex_marked);
    wire [31:0] hex_bin    = hex_marked ? pid_out[hex_slot] : 32'd0;
    wire [27:0] out_bcd;
    wire [6:0]  seg0, seg1, seg2, seg3, seg4, seg5, seg6;
    bin32_to_bcd7 u_out_bcd (
        .bin(hex_bin),
        .bcd(out_bcd)
    );
    hex7seg h0 (.hex(out_bcd[ 3: 0]), .seg(seg0));
    hex7seg h1 (.hex(out_bcd[ 7: 4]), .seg(seg1));
    hex7seg h2 (.hex(out_bcd[11: 8]), .seg(seg2));
    hex7seg h3 (.hex(out_bcd[15:12]), .seg(seg3));
    hex7seg h4 (.hex(out_bcd[19:16]), .seg(seg4));
    hex7seg h5 (.hex(out_bcd[23:20]), .seg(seg5));
    hex7seg h6 (.hex(out_bcd[27:24]), .seg(seg6));
    assign HEX0 = hex_blank ? 7'b1111111 : seg0;
    assign HEX1 = hex_blank ? 7'b1111111 : seg1;
    assign HEX2 = hex_blank ? 7'b1111111 : seg2;
    assign HEX3 = hex_blank ? 7'b1111111 : seg3;
    assign HEX4 = hex_blank ? 7'b1111111 : seg4;
    assign HEX5 = hex_blank ? 7'b1111111 : seg5;
    assign HEX6 = hex_blank ? 7'b1111111 : seg6;
endmodule
