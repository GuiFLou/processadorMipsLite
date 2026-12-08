# Memórias e registradores do processador

Arquitetura Harvard, endereçamento **por palavra**. Identificador de registrador: 6 bits (0–63).

---

## 1. Registradores reservados

Registradores de propósito especial. O compilador e o hardware dependem destes números.

| Nome | Número | Binário | Propósito |
|------|--------|---------|-----------|
| `$zero` | 0 | `000000` | Sempre zero. Leituras retornam 0; escritas são ignoradas. |
| `$v0` | 2 | `000010` | Valor de retorno de funções. |
| `$gp` | 28 | `011100` | Ponteiro global. Base das variáveis em `$gp + offset`. Reset: `0`. |
| `$sp` | 29 | `011101` | Ponteiro de pilha. Cresce para baixo. Reset do hardware: `1023`. O prólogo do kernel põe `$sp = 1015`. O programa despachado usa `$sp = 2303`. |
| `$fp` | 30 | `011110` | Ponteiro de frame. Locais em offsets negativos; parâmetros em offsets positivos. |
| `$ra` | 31 | `011111` | Endereço de retorno. Escrito automaticamente por `JAL` com `PC + 1`. |
| `$lo` | 61 | `111101` | Parte baixa de `MULT` / quociente de `DIV`. |
| `$hi` | 62 | `111110` | Parte alta de `MULT` / resto de `DIV`. |

### Temporários do compilador (não reservados no hardware)

| Nome | Número | Propósito |
|------|--------|-----------|
| `$t0`–`$t9` | 8–17 | Temporários. Mapeamento circular dos `tN` do intermediário. |

Os demais números do banco (1, 3–7, 18–27, 32–60, 63) existem no hardware e ficam livres.

---

## 2. Estruturas de memória

### 2.1 Banco de registradores — `regfile64.v`

| | |
|--|--|
| Tamanho | 64 × 32 bits |
| Endereços | 0–63 |
| Portas | 2 leituras combinacionais + 1 escrita síncrona (borda do `clk_cpu`) |
| Reset | síncrono; zera todos; `$sp` ← 1023 |

`$hi` e `$lo` são endereçáveis neste mapa (61 e 62), mas o datapath atual guarda o valor real em registradores separados (`hi_reg` / `lo_reg`) e faz bypass na leitura.

### 2.2 Memória de instrução — `inst_mem_rw.v`

| | |
|--|--|
| Tamanho | 4096 × 32 bits (`ADDR_W = 12`) |
| Endereços | 0–4095 (word address = `pc[11:0]`) |
| Porta A | fetch pelo PC, leitura síncrona na borda (`rdata_a <= mem[addr_a]`), `(* ramstyle = "M9K" *)` |
| Porta B | escrita síncrona do DMA do HD (`hd_cmd` 2) |
| Init | zeros e depois `$readmemb` de `so.txt` |

Cada posição contém uma instrução completa de 32 bits. O PC avança de 1 em 1. O reset (KEY[0]) não recarrega a IMEM: o conteúdo de `so.txt` só entra na configuração da FPGA.

`single_port_rom.v` é o módulo antigo (1024 × 32, somente leitura, `gcd.txt` por padrão). Ficou fora do top-level e do `.qsf`.

### 2.3 RAM de dados — `data_ram.v`

| | |
|--|--|
| Tamanho | 4096 × 32 bits (`ADDR_W = 12`) |
| Endereços | 0–4095; a porta A da CPU só usa 0–4087 |
| Acesso | `LW` / `SW` com endereço efetivo `RS + signext(Imm)` |
| Portas | A = CPU; B = DMA do HD. Leitura síncrona (`rdata_a <= mem[addr_a]`), `(* ramstyle = "M9K" *)`; escritas em `always` separados |
| Init | zeros; o reset não limpa a RAM |

Layout dos programas C‑ gerados pelo compilador:

```
alvo padrão   $gp = 0 (valor do reset)      globais em $gp + memloc
              $sp = 1015 (prólogo)          pilha e frames com $fp, crescendo para baixo
os-user       $gp = 1536, $sp = 2303        mesma organização dentro da janela 1536–2303
```

Os locais e os parâmetros ficam no frame da função, em offsets de `$fp`; só as globais usam `$gp`. O reset do hardware põe `$sp` em **1023**, topo dos dados do kernel, e o prólogo do alvo padrão o troca por 1015. O MMIO fica em 4088–4095, então `LW`/`SW` da CPU não passam de 4087.

**Risco de síntese.** O fonte pede M9K com leitura síncrona: `inst_mem_rw` e `data_ram` têm `(* ramstyle = "M9K" *)` e `rdata_a <= mem[addr_a]` na borda; `hd_sim` também pede `(* ramstyle = "M9K" *)`. Sem o relatório de síntese (`.rpt`) não se confirma a inferência de M9K. `output_files/` contém só `Processador_GUI_MIPS.sof`, de 2 de dezembro de 2026, e a execução na placa não foi feita.

### 2.4 Outros registradores do datapath (fora do banco)

Não fazem parte do banco de 64, mas armazenam estado:

| Nome | Tamanho | Propósito |
|------|---------|-----------|
| `pc` | 32 bits | Program counter. Reset: 0. Endereça a IMEM com `pc[11:0]`. |
| `hi_reg` / `lo_reg` | 32 bits cada | Resultado de `MULT`/`DIV`. Lidos quando RS/RT é 61 ou 62. |
| `out_reg` | 32 bits | Último `OUT` privilegiado. Os testes leem este registrador. Os HEX leem o slot do PID, não este valor. |
| `pid_out[0:9]`, `pid_out_valid` | 32 bits × 10 e 10 bits | Resultado de cada PID e a marca de quem já imprimiu. Os HEX mostram o slot nos modos 3, 14 e 15. O modo 1 zera as marcas e o reset zera marcas e valores. |
| `user_mode` | 1 bit | Modo usuário. O reset entra privilegiado; o `SW` em 4088 desce e toda trap sobe. |
| `epc` | 32 bits | PC de retomada gravado na trap. Lido em 4088. |
| `cause_reg` | 32 bits | Causa da última trap, lida em 4089: 2 `HLT`, 3 `IN`, 4 `OUT`, 5 timer. |
| `timer_en` | 1 bit | Bit 0 do `ctrl` (4090). |
| `quantum` | 6 bits | Saldo de instruções de usuário até a trap de timer. Recarrega em 50. |
| `disp_mode`, `disp_id`, `disp_pid`, `disp_sel`, `disp_ack` | 8, 10, 4, 5 e 1 bits | Campos de `display_ctx` (4091). |
| `disp_seen` | 1 bit | Um `LW` de 4091 já leu o ack em 1; só então o `SW` no mesmo modo zera o ack. |

Todos voltam ao valor inicial no reset (KEY[0]); `disp_pid` volta para 15.

---

## 3. Mapa decidido para o SO — 4096 palavras

Decisão de 2026-10-13: IMEM e RAM têm **4096 × 32 bits**. Kernel, com a rotina de trap nas palavras 3–44, e folha da vez co-residem na IMEM. O código do kernel não é descarregado para um programa executar.

O Verilog do topo usa `ADDR_W = 12`. `display_ctx` está em 4091 e o HD em 4092–4095. O reset entra em modo privilegiado. Um `SW` privilegiado em 4088 com valor em 3072–3839 e o HD descongelado põe o PC no valor e desce para usuário na mesma borda; fora da folha a escrita é ignorada, e o sentinela 99 do `tb_lcd` continua. Em modo usuário, `HLT` (causa 2), `IN` (3), `OUT` (4) e o fim da 50ª instrução concluída com o timer ligado (5) gravam a causa em 4089 e o PC de retomada em `epc`, sobem para privilegiado e põem o PC em 3. `IN` e `OUT` de usuário não esperam KEY[1], não escrevem registrador e não tocam o 7-seg. Em modo usuário, `LW` e `SW` só alcançam 1536–2303: fora disso a escrita some e a leitura dá 0, inclusive no MMIO. `ctrl` (4090) só é escrito em privilegiado: o bit 0 liga o timer, o bit 1 recarrega o saldo em 50; a leitura dá 0. Em privilegiado, `HLT` congela o PC e acende LEDR[16]. O contrato completo está em `../../so/docs/CONTEXT.md`, seção "Contrato da fase 2". Passa em simulação (`tb_trap`, `tb_menu`) e ainda não foi validado na placa.

### 3.1 Memória de instrução — co-residência

`J` e `JAL` usam endereço absoluto. O kernel permanece em 0, então o reset e os saltos dele não mudam. Um programa carregado na folha da vez precisa receber a base **3072** em cada `J` e `JAL`. Os desvios condicionais são relativos ao PC.

| Endereços | Tamanho | Uso |
|-----------|---------|-----|
| 0–3071 | 3072 palavras, 12 setores | kernel residente |
| 3072–3839 | 768 palavras, 3 setores | folha da vez: um programa |
| 3840–4095 | 256 palavras | livre, em zero. A trap fica no kernel, nas palavras 3–44 |

O maior binário atual é o `sort` e cabe nas 768 palavras da folha, gravado a partir de 3072. O endereço 3071 é o salto de guarda do kernel.

### 3.2 RAM de dados — kernel residente e janela do programa

| Endereços | Uso |
|-----------|-----|
| 0–1023 | dados e pilha do kernel (`$gp = 0`, prólogo `$sp = 1015`) |
| 1024–1279 | mailbox do kernel: contexto do usuário, ponto de volta e registradores do kernel |
| 1280–1535 | buffer de um setor |
| 1536–2303 | janela de dados do programa (`$gp = 1536`, `$sp = 2303`) |
| 2304–4087 | reservado |
| 4088–4095 | MMIO |

Na troca, a janela 1536–2303 volta ao HD. Os dados do kernel e o código em 0–3071 permanecem.

**Mailbox (1024–1279)**

| Endereços | Conteúdo |
|-----------|----------|
| 1024–1041 | contexto de usuário (18 palavras) |
| 1042 | ponto de volta do kernel, gravado por `_resume` |
| 1043–1059 | registradores do kernel, gravados por `dispatch()` |
| 1060–1279 | reservados |

Ordem de cada contexto: PC, `$v0`, `$t0`–`$t9`, `$gp`, `$sp`, `$fp`, `$ra`, `$hi`, `$lo`. A rotina `_trap` grava os 17 registradores do usuário em 1025–1041 e o `epc` em 1024; `_resume` faz o caminho inverso e desce com `SW` em 4088. Só o hardware conhece a causa e o saldo do quantum. O `LW` de volta escreve `hi_reg` e `lo_reg`.

### 3.3 HD simulado — `hd_sim`

Armazenamento persistente fora da RAM/ROM, já instanciado no top-level. Acesso via MMIO, não via `LW`/`SW` direto no array. Durante as 256 palavras o PC e as escritas da CPU ficam parados; o PC avança uma vez junto com a última palavra. Na síntese, `CPU_DIV` é 5000, cerca de 5 kHz, `BTN_STABLE` é 1000000 e o LCD usa os tempos reais. O `tb_menu` encurta isso só na simulação. O Quartus lê `so.txt` e `hd_image.txt` do diretório do processador (`MISC_FILE` no `.qsf`).

A imagem em `hd_image.txt` segue o layout abaixo. Os dez programas ocupam trios a partir do LBA `1 + 3×posição` e não vêm de `compilador/exemplos/`. As janelas dos PIDs 0–9 começam em `31 + 3×PID` e estão zeradas. A IMEM de reset é `so.txt`, com 4096 palavras: o kernel compilado nas palavras 0–3016 (rotina de trap em 3–44), NOP em 3017–3070, `J 3071` na palavra 3071 e zero em 3072–4095. O HD só aceita base de IMEM entre 3072 e 3584.

| | |
|--|--|
| Geometria | 8 trilhas × 8 setores × 256 palavras |
| Capacidade | 64 setores = 16.384 palavras |

| Setores | Conteúdo |
|---------|----------|
| 0 | diretório |
| 1–30 | dez executáveis, três setores cada, primeiro LBA `1 + 3×posição` |
| 31–60 | janelas dos PIDs 0–9, três setores cada, primeiro LBA `31 + 3×PID` |
| 61–63 | reservados |

### 3.4 MMIO — endereços 4088–4095 da RAM

`LW`/`SW` nesses endereços não acessam a RAM de dados. O decode compara o endereço completo, então 8187 não é alias de 4091. `display_ctx` está em **4091**. `pc_load`, `cause` e `ctrl` estão em 4088, 4089 e 4090. Em modo usuário, nenhum endereço MMIO responde.

**CSRs (4088–4091)**

| Endereço | Nome | Propósito |
|----------|------|-----------|
| 4088 | `pc_load` | Escrita privilegiada com destino 3072–3839 e HD descongelado carrega o PC e desce para usuário. Fora da folha a escrita é ignorada. Leitura devolve `epc`. |
| 4089 | `cause` | A trap grava 2 (`HLT`), 3 (`IN`), 4 (`OUT`) ou 5 (timer). Escrita ignorada. |
| 4090 | `ctrl` | Escrita privilegiada: bit 0 liga o timer, bit 1 recarrega o saldo em 50. Leitura devolve 0. |
| 4091 | `display_ctx` | Modo do LCD, ID, PID. Leitura inclui índice e ack. O catálogo já existe no Verilog. |

Campos de `display_ctx`: escrita `[7:0]` modo, `[17:8]` ID, `[21:18]` PID. A escrita zera o ack, exceto no mesmo modo quando nenhum `LW` o leu em 1. Leitura: `[27]` ack, `[26:22]` índice, e os mesmos campos da escrita. KEY[1] liga o ack quando a CPU não está em IN/OUT. KEY[2]/KEY[3] andam o índice só em modo com mais de um item. Modos: 1 MENU (3), 2 BEM-VINDO, 3 RUN, 4 OK, 5 ERR, 6 PROG (10), 7 QUANTOS (10), 8 ARQUIVOS.

**HD (4092–4095)**

| Endereço | Nome | Propósito |
|----------|------|-----------|
| 4092 | `hd_cmd` | Comando: 0 nop, 1 setor→RAM, 2 setor→IMEM, 3 RAM→setor. |
| 4093 | `hd_sector` | Setor lógico (LBA 0–63). |
| 4094 | `hd_addr` | Endereço-base de origem/destino. |
| 4095 | `hd_status` | 0 idle, 1 busy, 2 done, 3 erro. |

Não há comando IMEM→HD. O código da folha da vez é descartado; a cópia persistente permanece no HD.

---

## 4. Resumo rápido

```
Banco de regs   64 × 32       0–63
IMEM          4096 × 32       0–3071 kernel | 3072–3839 folha | 3840–4095 livre
RAM           4096 × 32       0–1023 kernel | 1024–1279 mailbox | 1280–1535 buffer
                              1536–2303 janela do programa | 4088–4095 MMIO
HD sim         16384 × 32     setores 0–63; programas nos setores 1–30
IMEM de reset   so.txt         4096 palavras; kernel em 0–3016; NOP 3017–3070; J 3071; resto zero
Verilog       4096 × 32       MMIO em 4088–4095; display_ctx em 4091; CPU_DIV 5000
PC / hi / lo / out            fora do banco
```
