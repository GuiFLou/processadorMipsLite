# Processador MIPS-Lite

Processador monociclo de 32 bits, endereçado por palavra, para a DE2-115
(Cyclone IV E, `EP4CE115F29C7`). Executa os binários do compilador C- e
hospeda o hardware do SO: memória de instrução gravável, HD simulado, LCD,
modo usuário com trap para o kernel, timer de quantum e proteção da janela
de dados.

A referência do mapa de memória, do MMIO e do estado do projeto é
[`../so/docs/CONTEXT.md`](../so/docs/CONTEXT.md). Os detalhes da ISA estão em
[`context/CONTEXTO_PROCESSADOR.md`](context/CONTEXTO_PROCESSADOR.md) e o
resumo das memórias em [`context/MEMORIAS.md`](context/MEMORIAS.md).

## Estrutura

| Arquivo | Papel |
|---------|-------|
| `Processador_GUI_MIPS.v` | Top-level: PC, datapath, modo usuário, traps, quantum, decode do MMIO 4088–4095, `display_ctx`, `pc_load`/`cause`/`ctrl`, LEDs e 7-seg. |
| `control_unit.v`, `alu.v`, `sign_extend.v` | Decodificação do opcode, ULA e extensão do imediato de 14 bits. |
| `regfile64.v` | Banco de 64 × 32 bits. Leitura combinacional, escrita síncrona. O reset zera o banco e põe `$sp` em 1023. |
| `inst_mem_rw.v` | IMEM de 4096 × 32. Porta A: fetch pelo PC. Porta B: escrita do HD. Carrega `so.txt`. |
| `data_ram.v` | RAM de 4096 × 32. Porta A: `LW`/`SW` da CPU em 0–4087. Porta B: DMA do HD. |
| `hd_sim.v` | HD de 64 setores × 256 palavras, MMIO em 4092–4095. Base de IMEM só em 3072–3584. Carrega `hd_image.txt`. |
| `lcd_controller.v` | LCD 16×2 no domínio de 50 MHz. Desenha as telas fixas escolhidas por `display_ctx`. |
| `divisor_freq.v`, `debounce.v` | Geração do `clk_cpu` e debounce dos KEY. |
| `bin32_to_bcd7.v`, `hex7seg.v` | `OUT` do PID na tela, em decimal, nos HEX0–HEX6. Só nos modos 3, 14 e 15, e só se esse PID já imprimiu. Entrar no modo 1 apaga e esquece os dez resultados. |
| `single_port_rom.v` | ROM antiga de 1024 palavras. Fora do top-level e do `.qsf`. |
| `tb_*.v`, `tb_*.txt` | Testbenches e os programas que eles carregam. `tb_trap.cms` é a fonte de `tb_trap.txt`. |
| `Processador_GUI_MIPS.qpf/.qsf/.sdc` | Projeto do Quartus. |
| `context/` | Documentação do processador. |

## Imagens de memória

- `so.txt`: imagem de reset da IMEM, com 4096 linhas, lida também pelo
  `tb_menu`. As palavras 0–3016 são o kernel compilado (iguais a
  `../so/src/so.txt`), 3017–3070 são NOP, a 3071 é `J 3071` e 3072–4095
  ficam em zero. Nenhum script do repositório monta
  esse arquivo. A receita de shell que gera o arquivo atual, byte a byte, está
  em `../so/docs/CONTEXT.md`, na seção "Construção das imagens iniciais".
- `hd_image.txt`: imagem inicial do HD, com 16.384 linhas (64 setores × 256).
  Setor 0: catálogo (assinatura `20261013`). Setores 1–30: os dez programas
  do alvo `os-user`, três setores cada, primeiro LBA `1 + 3×posição`.
  Setores 31–60: janelas dos PIDs 0–9, zeradas. O resto fica em zero.
  `../compilador/reset_tests.sh --target=os-user` regrava esses trios e zera
  as janelas.
- `../so/src/so.txt`: o kernel sozinho, 3017 palavras, origem das palavras
  0–3016 de `so.txt`. As palavras 3–44 são a rotina de trap (`_trap` e
  `_resume`) que o compilador emite porque o kernel usa `dispatch()`. É gerado pelo compilador e ignorado pelo git do
  repositório `so/`:

  ```bash
  cd ../so/src
  ../../compilador/compilador --txt so.cms
  ```

O Quartus lê `so.txt` e `hd_image.txt` deste diretório (`MISC_FILE` no
`.qsf`). As duas imagens só entram na configuração da FPGA: KEY[0] zera o PC,
os registradores e os CSRs, mas não recarrega a IMEM, a RAM nem o HD.

## Parâmetros do top-level

| Parâmetro | Síntese | Testbenches | Efeito |
|-----------|---------|-------------|--------|
| `CPU_DIV` | 5000 | 1 | `clk_cpu` = 50 MHz / (2 · `CPU_DIV`), cerca de 5 kHz na placa. |
| `BTN_STABLE` | 1000000 | 3 | Ciclos de 50 MHz estáveis para o debounce dos KEY (cerca de 20 ms). |
| `ROM_FILE` | `so.txt` | arquivo do teste | Imagem da IMEM. |
| `HD_FILE` | `hd_image.txt` | `hd_image.txt` | Imagem do HD. |
| `LCD_T_*` | tempos reais do HD44780 | poucos ciclos | Esperas do controlador do LCD. |

No `.sdc`, o `clk_cpu` é um clock gerado a partir do `CLOCK_50`. O valor
correto do `-divide_by` é 10000, isto é, 2 · `CPU_DIV`; se `CPU_DIV` mudar,
esse número muda junto.

Na placa: SW[9:0] é a entrada do `IN`; LEDR[9:0] ecoa os switches; LEDR[16]
acende quando a instrução atual é `HLT` em modo privilegiado; LEDR[17] acende
enquanto `IN` ou `OUT` do kernel esperam KEY[1]. Em modo usuário, `HLT`,
`IN` e `OUT` viram trap e não acendem nenhum dos dois. KEY[1] confirma, KEY[2] e KEY[3] andam no menu do LCD,
KEY[0] é o reset.

## Simulação

Os testes usam o Icarus Verilog. Rode o `vvp` a partir deste diretório: os
`$readmemb` usam caminhos relativos (`hd_image.txt`, `tb_*.txt`, `gcd.txt` e
`so.txt`). Os executáveis podem ficar em `/tmp`; os `sim_*` antigos
desta pasta são ignorados pelo git.

O `tb_hd_map` instancia só o HD e as memórias:

```bash
cd processador
iverilog -o /tmp/tb_hd_map tb_hd_map.v hd_sim.v data_ram.v inst_mem_rw.v
vvp -n /tmp/tb_hd_map
```

Os outros onze instanciam o top-level inteiro e precisam das mesmas fontes:

```bash
cd processador
for tb in tb_lcd tb_fecha tb_hd_stall tb_trap tb_menu tb_exec tb_borda tb_dez tb_fase3 tb_uso tb_falta; do
  iverilog -o /tmp/$tb $tb.v Processador_GUI_MIPS.v alu.v bin32_to_bcd7.v \
    control_unit.v data_ram.v debounce.v divisor_freq.v hd_sim.v hex7seg.v \
    inst_mem_rw.v lcd_controller.v regfile64.v sign_extend.v && vvp -n /tmp/$tb
done
```

Cada teste imprime uma linha `PASS` ou `FAIL` por verificação e termina com
`PASS <nome>` quando tudo passa.

| Teste | Programa | O que confere |
|-------|----------|---------------|
| `tb_hd_map` | `so.txt` na IMEM | Assinatura do catálogo no `hd_image.txt`; base 3833 recusada para RAM; bases 0 e 3840 recusadas para IMEM; setor 1 copiado para a IMEM em 3072. |
| `tb_hd_stall` | `tb_hd_stall.txt` | O `SW` em `hd_cmd` segura o PC durante a transferência, o PC avança uma vez e o setor 1 chega à folha. |
| `tb_lcd` | `tb_lcd_mmio.txt` | `display_ctx` em 4091: escrita e leitura, KEY[2]/KEY[3], ack do KEY[1], o Enter de um `IN` sem ack, telas do catálogo e as telas 9–13, 20–29 e 40–50; o mesmo modo conserva a seta e a troca de faixa zera; o modo 3 com índice 0 e PID 0 desenha AREA; os modos 14 e 15 repetem esse desenho com I ou O na coluna 15; `SW` de um sentinela em 4088 fora da folha não desvia e lê 0; 8187 não é alias de 4091. |
| `tb_fecha` | `so.txt` | O que o catálogo anterior não distinguia. PID acima de 9 vira traço e o 9 continua dígito. O modo 29 desenha PASTA, tem 10 itens e abre em VOLTA; o 40 desenha PROG. Os modos 14 e 15 repetem nome e PID, com I ou O, e a seta não anda. Cada PID guarda o próprio OUT. Os modos 3, 14 e 15 mostram o resultado desse PID, ou ficam apagados se ele ainda não imprimiu. O modo 1 apaga e zera as marcas; `out_reg` continua com o último OUT. RUN, MLT e mover abrem a pasta em RAIZ. Confirmar VOLTA na opção 3 volta ao menu sem gravar o disco. |
| `tb_trap` | `tb_trap.txt` | Kernel com `dispatch()`. Uma folha montada pelo teste em 3584 roda com o timer desligado: escrita fora de 1536–2303 some, leitura fora dá 0, `SW` em 4090 e em 4088 é ignorado e o `HLT` dá causa 2 com `epc` no próprio `HLT`. Depois o `sort` do setor 28 roda em 3072 com o timer ligado: 10 traps de `IN` e 10 de `OUT` sem stall nem 7-seg, todas as traps de timer depois de exatamente 50 instruções e a saída ordenada. |
| `tb_menu` | `so.txt` | Imagem de reset real: boas-vindas, menu, opção 1 com a área (dois `IN` em trap, contexto salvo em 1024–1041, `OUT` 12), volta ao menu com `$gp` 0, opção 2 com dois fatoriais (saídas 120 e 6, PID alternando, janelas 31–33 e 34–36 diferentes) e um segundo programa na folha. Um Enter no ciclo do `SW` que redesenha a lista, ou entre o último `LW` do ack e esse `SW`, vale; um Enter no `SW` que troca RUN por MENU não confirma o MENU. |
| `tb_exec` | `so.txt` | Sessão pelo menu. Cada saída é conferida: área 12, soma dos dígitos 13, área 8, área 20 com soma 10, fatoriais 120 e 6, soma 7. Fase 1: um processo com o timer desligado, volta na lista, janela limpa na rodada seguinte. Fase 2: quantidade 1 com o timer desligado; dois programas, o `IN` não troca o PID; preempção com janelas distintas no disco e o último processo seguindo sozinho. Setas durante RUN e durante o `IN` não andam. |
| `tb_borda` | `so.txt` | Textos do LCD, mudança de ideia no menu, opção de arquivos sem mexer no disco, lista e quantidade que só saem com Enter, visor estável, chave repetida, valor acima de 1023 cortado em 10 bits (a soma dos dígitos de 58 dá 13), Enter na volta ao menu, reset no meio de um `IN`. Área 4×4 dá 8. Três programas: área 2, busca no índice 2, fatorial 1. Os dez: cada saída conferida, inclusive as dez do ordenador. |
| `tb_fase3` | `so.txt` | Imagem limpa: cria a pasta LAB e ela abre só com VOLTA; move BUSCA e a opção 1 roda o ID 2; renomear para SORT mantém o ID 2; a pasta vira NOTA; apagar cheia dá ERR sem gravar; devolver à raiz e apagar a pasta vazia; a oitava pasta dá ERR e a raiz não abre o menu de pasta. Os setores de código não mudam. Para na tela RUN. |
| `tb_uso` | `so.txt` | Sessão pelo LCD. O resultado de cada programa é conferido nos 7 segmentos (fatorial 120, 6 e 24, área 12). Cria LAB, move o fatorial, pasta cheia dá ERR, NAO conserva a área. A opção 1 acha o fatorial na pasta com o timer desligado. A opção 2 escolhe esse fatorial duas vezes: o corte acontece, a memória de um não fica com o outro, a volta cai na instrução interrompida e o último segue sozinho. Renomear para SORT mantém o ID 3. Apagar tira o programa e a pasta vazia. A oitava pasta dá ERR. |
| `tb_falta` | `so.txt` | O que a sessão anterior não olhou. Textos inteiros do menu, do erro e da confirmação. A seta dá a volta na lista longa. Setas na segunda entrada e na saída. Reset no meio da conta, da entrada e da saída. NAO ao apagar pasta vazia; pasta cheia dá ERR e continua. Renomear a pasta. Devolver o fatorial à raiz e executá-lo (120). Fibonacci e fatorial na mesma rodada, com memória separada, volta na instrução e resultados. Multitarefa com 1 e com 3 a 10 fatoriais, cada um com resultado 120. Depois de mover e apagar, busca, máximo divisor, média, primo, potência e dígitos continuam legíveis. |
| `tb_dez` | `so.txt` | Os dez programas numa rodada, cada saída conferida (área 2, busca 5, fatorial 1, Fibonacci 0, máximo divisor 2, média 2, primo 1, potência 2, dígitos 9, ordenador dez vezes 1), e o décimo sozinho pela opção 1 imprimindo 0 a 9. |
| `tb_rom` | parâmetro `ROM` | Uma ROM solta do alvo padrão roda até o `HLT`. Cada `IN` recebe o próximo `+INk` nos switches e cada `OUT` é comparado com `+OUTk`; `+NOUT` confere a quantidade. Os programas de prova estão em `../compilador/testes/`, com o comando no README do compilador. |

## Estado e riscos

- A Fase 1 e a Fase 2 passam em simulação. Ainda não foram validadas na placa.
- O fonte pede M9K com leitura síncrona: `inst_mem_rw` e `data_ram` têm
  `(* ramstyle = "M9K" *)` e `rdata_a <= mem[addr_a]` na borda; `hd_sim`
  também pede `(* ramstyle = "M9K" *)`. Sem o relatório de síntese (`.rpt`)
  não se confirma a inferência de M9K. `output_files/` contém só
  `Processador_GUI_MIPS.sof`, de 2 de dezembro de 2026 (19:19:03,
  3541771 bytes). A execução na placa não foi feita.
- O hardware da Fase 2 está no top-level. O kernel despacha até dez processos
  em round-robin; com um só pronto o timer fica desligado. A execução na
  placa continua pendente.
