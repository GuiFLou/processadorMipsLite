// hd_sim.v — HD simulado com transferencias de setor entre HD e RAM
//
// O armazenamento e linear internamente, mas a CPU seleciona um setor logico.
// Cada comando transfere SECTOR_SZ palavras pela porta B da RAM ou da IMEM.
//
// Registradores MMIO:
//   cmd    (4092): 1 = HD -> RAM, 2 = HD -> IMEM, 3 = RAM -> HD
//   sector (4093): setor logico
//   addr   (4094): endereco-base no destino/origem
//   status (4095): 0 = idle, 1 = busy, 2 = done, 3 = error

module hd_sim #(
    parameter TRACKS       = 8,
    parameter SPT          = 8,
    parameter SECTOR_SZ    = 256,
    parameter DATA_W       = 32,
    parameter RAM_ADDR_W    = 12,
    parameter RAM_MAX_ADDR  = 4087,
    parameter IMEM_ADDR_W   = 12,
    parameter IMEM_MAX_ADDR = 4095,
    /* Só a folha recebe código: um setor nunca alcança o kernel. */
    parameter IMEM_MIN_BASE = 3072,
    parameter IMEM_MAX_BASE = 3584,
    parameter HD_FILE      = "hd_image.txt"
)(
    input  wire                  clk,
    input  wire                  rst,

    input  wire [DATA_W-1:0]     reg_cmd_in,
    input  wire [DATA_W-1:0]     reg_sector_in,
    input  wire [DATA_W-1:0]     reg_addr_in,
    input  wire                  cmd_write,
    input  wire                  sector_write,
    input  wire                  addr_write,

    output wire [DATA_W-1:0]     reg_cmd_out,
    output wire [DATA_W-1:0]     reg_sector_out,
    output wire [DATA_W-1:0]     reg_addr_out,
    output wire [DATA_W-1:0]     reg_status_out,

    output wire [RAM_ADDR_W-1:0] ram_addr_b,
    output wire [DATA_W-1:0]     ram_wdata_b,
    input  wire [DATA_W-1:0]     ram_rdata_b,
    output wire                  ram_we_b,

    output wire [IMEM_ADDR_W-1:0] imem_addr_b,
    output wire [DATA_W-1:0]      imem_wdata_b,
    output wire                   imem_we_b,

    // cpu_stall segura o PC. cpu_freeze segura as escritas da CPU.
    // No ciclo que aceita o comando o PC já não avança, mas a escrita
    // do hd_cmd ainda entra. No ciclo da 256ª palavra o PC avança uma vez.
    output wire                   cpu_stall,
    output wire                   cpu_freeze
);
    localparam TOTAL_SECTORS = TRACKS * SPT;
    localparam TOTAL_WORDS   = TOTAL_SECTORS * SECTOR_SZ;
    localparam HD_ADDR_W     = (TOTAL_WORDS <= 2) ? 1 : $clog2(TOTAL_WORDS);
    localparam SECTOR_W      = (TOTAL_SECTORS <= 2) ? 1 : $clog2(TOTAL_SECTORS);
    localparam WORD_COUNT_W  = (SECTOR_SZ <= 2) ? 1 : $clog2(SECTOR_SZ);
    localparam MAX_RAM_BASE  = RAM_MAX_ADDR - (SECTOR_SZ - 1);

    localparam [DATA_W-1:0] CMD_HD_TO_RAM  = {{(DATA_W-1){1'b0}}, 1'b1};
    localparam [DATA_W-1:0] CMD_HD_TO_IMEM = {{(DATA_W-2){1'b0}}, 2'b10};
    localparam [DATA_W-1:0] CMD_RAM_TO_HD  = {{(DATA_W-2){1'b0}}, 2'b11};

    localparam [1:0] STATUS_IDLE  = 2'd0;
    localparam [1:0] STATUS_BUSY  = 2'd1;
    localparam [1:0] STATUS_DONE  = 2'd2;
    localparam [1:0] STATUS_ERROR = 2'd3;

    localparam [2:0] STATE_IDLE          = 3'd0;
    localparam [2:0] STATE_HD_TO_RAM     = 3'd1;
    localparam [2:0] STATE_HD_DRAIN      = 3'd2;
    localparam [2:0] STATE_RAM_TO_HD_PRIME  = 3'd3;
    localparam [2:0] STATE_RAM_TO_HD_STREAM = 3'd4;
    localparam [2:0] STATE_RAM_TO_HD_DRAIN  = 3'd5;

    (* ramstyle = "M9K" *) reg [DATA_W-1:0] storage [0:TOTAL_WORDS-1];

    initial begin
        if (HD_FILE != "")
            $readmemb(HD_FILE, storage);
    end

    // Registradores configurados pela CPU.
    reg [DATA_W-1:0] r_cmd;
    reg [DATA_W-1:0] r_sector;
    reg [DATA_W-1:0] r_addr;
    reg [1:0]        r_status;

    // Parametros ativos ficam congelados durante toda a transferencia.
    reg [SECTOR_W-1:0]    active_sector;
    reg [RAM_ADDR_W-1:0]  active_ram_base;
    reg                    active_dest_imem;
    reg [WORD_COUNT_W-1:0] word_count;
    reg [WORD_COUNT_W-1:0] ram_write_count;
    reg [2:0]              state;

    // O estado DRAIN mantem a ultima palavra valida ate a escrita na RAM.
    reg [DATA_W-1:0]     hd_read_data;
    reg [RAM_ADDR_W-1:0] hd_read_ram_addr;
    reg                  hd_read_valid;

    wire command_valid = (reg_cmd_in == CMD_HD_TO_RAM) ||
                         (reg_cmd_in == CMD_HD_TO_IMEM) ||
                         (reg_cmd_in == CMD_RAM_TO_HD);
    wire sector_valid  = (r_sector < TOTAL_SECTORS);
    wire address_valid = (reg_cmd_in == CMD_HD_TO_IMEM)
                       ? (r_addr >= IMEM_MIN_BASE && r_addr <= IMEM_MAX_BASE &&
                          r_addr <= IMEM_MAX_ADDR - (SECTOR_SZ - 1))
                       : (r_addr <= MAX_RAM_BASE);

    wire [HD_ADDR_W-1:0] hd_read_word_addr =
        (active_sector * SECTOR_SZ) + word_count;
    wire [HD_ADDR_W-1:0] hd_ram_write_addr =
        (active_sector * SECTOR_SZ) + ram_write_count;
    wire [RAM_ADDR_W-1:0] ram_word_addr =
        active_ram_base + word_count;

    assign reg_cmd_out    = r_cmd;
    assign reg_sector_out = r_sector;
    assign reg_addr_out   = r_addr;
    assign reg_status_out = {{(DATA_W-2){1'b0}}, r_status};

    assign ram_addr_b  = active_dest_imem ? {RAM_ADDR_W{1'b0}} :
                         ((state == STATE_RAM_TO_HD_PRIME) ||
                          (state == STATE_RAM_TO_HD_STREAM)) ? ram_word_addr
                                                            : hd_read_ram_addr;
    assign ram_wdata_b = active_dest_imem ? {DATA_W{1'b0}} : hd_read_data;
    assign ram_we_b    = hd_read_valid && !active_dest_imem;

    assign imem_addr_b  = hd_read_ram_addr;
    assign imem_wdata_b = hd_read_data;
    assign imem_we_b    = hd_read_valid && active_dest_imem;

    // O storage fica num bloco proprio, sem reset e com leitura sincrona,
    // para o Quartus inferir M9K.
    wire storage_rd = (state == STATE_HD_TO_RAM);
    wire storage_we = (state == STATE_RAM_TO_HD_STREAM) ||
                      (state == STATE_RAM_TO_HD_DRAIN);

    always @(posedge clk) begin
        if (storage_we)
            storage[hd_ram_write_addr] <= ram_rdata_b;
        if (storage_rd)
            hd_read_data <= storage[hd_read_word_addr];
    end

    wire accept = (state == STATE_IDLE) && cmd_write &&
                  command_valid && sector_valid && address_valid;
    wire retire = (state == STATE_HD_DRAIN) ||
                  (state == STATE_RAM_TO_HD_DRAIN);
    assign cpu_freeze = (state != STATE_IDLE);
    assign cpu_stall  = (cpu_freeze && !retire) || accept;

    always @(posedge clk) begin
        if (rst) begin
            r_cmd          <= {DATA_W{1'b0}};
            r_sector       <= {DATA_W{1'b0}};
            r_addr         <= {DATA_W{1'b0}};
            r_status       <= STATUS_IDLE;
            active_sector  <= {SECTOR_W{1'b0}};
            active_ram_base <= {RAM_ADDR_W{1'b0}};
            active_dest_imem <= 1'b0;
            word_count     <= {WORD_COUNT_W{1'b0}};
            ram_write_count <= {WORD_COUNT_W{1'b0}};
            state           <= STATE_IDLE;
            hd_read_ram_addr <= {RAM_ADDR_W{1'b0}};
            hd_read_valid   <= 1'b0;
        end else begin
            case (state)
                STATE_IDLE: begin
                    if (sector_write)
                        r_sector <= reg_sector_in;
                    if (addr_write)
                        r_addr <= reg_addr_in;

                    if (cmd_write) begin
                        r_cmd <= reg_cmd_in;
                        if (!command_valid || !sector_valid || !address_valid) begin
                            r_status <= STATUS_ERROR;
                        end else begin
                            active_sector    <= r_sector[SECTOR_W-1:0];
                            active_ram_base  <= r_addr[RAM_ADDR_W-1:0];
                            active_dest_imem <= (reg_cmd_in == CMD_HD_TO_IMEM);
                            word_count       <= {WORD_COUNT_W{1'b0}};
                            ram_write_count  <= {WORD_COUNT_W{1'b0}};
                            hd_read_valid    <= 1'b0;
                            r_status         <= STATUS_BUSY;
                            state            <= (reg_cmd_in == CMD_RAM_TO_HD)
                                              ? STATE_RAM_TO_HD_PRIME
                                              : STATE_HD_TO_RAM;
                        end
                    end
                end

                STATE_HD_TO_RAM: begin
                    hd_read_ram_addr <= ram_word_addr;
                    hd_read_valid    <= 1'b1;

                    if (word_count == SECTOR_SZ - 1) begin
                        word_count <= {WORD_COUNT_W{1'b0}};
                        state      <= STATE_HD_DRAIN;
                    end else begin
                        word_count <= word_count + 1'b1;
                    end
                end

                STATE_HD_DRAIN: begin
                    // we da RAM ou da IMEM ainda estava ativo nesta borda,
                    // gravando a ultima palavra antes de encerrar.
                    hd_read_valid <= 1'b0;
                    state         <= STATE_IDLE;
                    r_status      <= STATUS_DONE;
                end

                STATE_RAM_TO_HD_PRIME: begin
                    // A porta B da RAM e sincrona. Nesta borda ela captura
                    // o endereco da palavra 0; o dado so vale no ciclo seguinte.
                    hd_read_valid <= 1'b0;
                    ram_write_count <= word_count;
                    word_count <= word_count + 1'b1;
                    state <= STATE_RAM_TO_HD_STREAM;
                end

                STATE_RAM_TO_HD_STREAM: begin
                    // Grava a resposta anterior enquanto solicita a proxima.
                    if (word_count == SECTOR_SZ - 1) begin
                        ram_write_count <= word_count;
                        state <= STATE_RAM_TO_HD_DRAIN;
                    end else begin
                        ram_write_count <= word_count;
                        word_count <= word_count + 1'b1;
                    end
                end

                STATE_RAM_TO_HD_DRAIN: begin
                    // A palavra 255 ficou no registrador de saida da RAM.
                    word_count <= {WORD_COUNT_W{1'b0}};
                    ram_write_count <= {WORD_COUNT_W{1'b0}};
                    state <= STATE_IDLE;
                    r_status <= STATUS_DONE;
                end

                default: begin
                    state         <= STATE_IDLE;
                    r_status      <= STATUS_IDLE;
                    hd_read_valid <= 1'b0;
                end
            endcase
            // Estados nao-idle ignoram todas as escritas MMIO.
        end
    end
endmodule
