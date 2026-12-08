# Teste dos programas do HD

Na imagem inicial os dez estão na RAIZ, nesta ordem: AREA, BUSCA, FAT, FIB, GCD, MEDIA, PRIMO, POT, DIG, SORT. A FPGA precisa estar configurada com `output_files/Processador_GUI_MIPS.sof`. KEY[0] zera o processador e volta às boas-vindas; o conteúdo do HD só volta ao original com uma nova configuração.

## Placa

- KEY[0] reinicia. KEY[1] confirma. KEY[2] avança a seta. KEY[3] recua. KEY[3] fica à direita de KEY[2].
- A entrada é SW[9:0]. SW[0] vale 1, SW[1] vale 2, SW[2] vale 4, e assim por diante até SW[9] = 512. O maior valor é 1023. LEDR[9:0] acende igual às chaves.
- Monte o número e só então aperte KEY[1]. Solte o botão.
- O visor HEX0–HEX6 mostra, em decimal, o resultado do PID que está na tela, enquanto a execução, a entrada ou a saída estão no ar. HEX0 é a unidade, HEX6 é o milhão. Se esse PID ainda não imprimiu, o visor fica apagado. Ao voltar para MENU o visor apaga, e a rodada seguinte começa apagada.
- Com `I` na coluna 15 da linha 1, o programa espera um número. Com `O`, o resultado já está no visor: leia e aperte KEY[1] para seguir. LEDR[17] fica aceso enquanto espera esse KEY[1].
- A divisão dos programas é inteira.

## Abrir um programa

- Ligue a placa ou aperte KEY[0]. O LCD mostra `Bem vindo ao` / `Guindows`.
- KEY[1]. O menu abre em `>1 RUN`.
- KEY[1] de novo. A tela `PASTA` mostra `>RAIZ`. KEY[1].
- A tela `PROG` abre em `>VOLTA`. KEY[2] até o nome. A contagem a partir de VOLTA: 1 AREA, 2 BUSCA, 3 FAT, 4 FIB, 5 GCD, 6 MEDIA, 7 PRIMO, 8 POT, 9 DIG, 10 SORT.
- KEY[1] no nome. A linha 1 fica `RUN` e a linha 2 mostra o nome e `PID 0`.
- No fim o menu volta sozinho. Para repetir o mesmo programa, confirme `>1 RUN` e refaça o caminho.
- `>VOLTA` e KEY[1] sobem para a RAIZ. KEY[0] recomeça nas boas-vindas.

## AREA

Área inteira de um triângulo: base × altura / 2. Duas entradas, uma saída.

- `I`: SW[1] e SW[2] (6). KEY[1].
- `I`: SW[0] e SW[2] (5). KEY[1].
- `O`: visor **15**. KEY[1]. O menu volta.
- Segunda passagem, para ver o corte da divisão: base 5 (SW[0] e SW[2]) e altura 5. O produto é 25 e o visor fica **12**.

## BUSCA

Lê seis números, lê o valor procurado e imprime o índice da última ocorrência. Índices de 0 a 5.

- Entre, um `I` por vez: 4, 8, 15, 8, 1, 6.
  - 4 = SW[2]
  - 8 = SW[3]
  - 15 = SW[0] a SW[3]
  - 8 de novo
  - 1 = SW[0]
  - 6 = SW[1] e SW[2]
- `I` do procurado: 8 (SW[3]). KEY[1].
- `O`: visor **3**. O 8 aparece nos índices 1 e 3; fica o último.
- Outra passagem com procurado 15: visor **2**.

## FAT

Fatorial. Uma entrada, uma saída. Com 0 o laço não roda e o resultado é 1.

- `I`: SW[0] e SW[2] (5). KEY[1].
- `O`: visor **120**. KEY[1].
- Segunda passagem com todas as chaves desligadas (0): visor **1**.
- 10 cabe no visor (3628800). A partir de 12 o produto passa de sete dígitos.

## FIB

Imprime os N primeiros números da sequência, começando em 0, 1, 1, 2, 3, 5. Uma entrada e N saídas. Cada `O` pede KEY[1].

- `I`: SW[1] e SW[2] (6). KEY[1].
- As saídas, nesta ordem: **0**, **1**, **1**, **2**, **3**, **5**.
- Com a chave em 1 (só SW[0]) sai apenas **0**. Com 0 não há `O` e o menu volta direto.

## GCD

Máximo divisor comum, dois números, uma saída.

- `I`: 15 (SW[0] a SW[3]). KEY[1].
- `I`: 25 (SW[0], SW[3] e SW[4]). KEY[1].
- `O`: visor **5**.
- Segunda passagem: 7 (SW[0] a SW[2]) e 0 (chaves desligadas). O visor fica **7**.

## MEDIA

Média inteira de cinco números. Cinco entradas, uma saída.

- Entre: 2, 4, 6, 8, 10.
  - 2 = SW[1]
  - 4 = SW[2]
  - 6 = SW[1] e SW[2]
  - 8 = SW[3]
  - 10 = SW[1] e SW[3]
- `O`: a soma é 30 e o visor fica **6**.
- Segunda passagem: 1, 1, 1, 1, 2. A soma é 6 e o visor fica **1**.

## PRIMO

Um número. Imprime 1 quando o laço não acha divisor, 0 quando acha.

- `I`: 7 (SW[0] a SW[2]). KEY[1]. `O`: visor **1**.
- De novo, `I`: 9 (SW[0] e SW[3]). KEY[1]. `O`: visor **0**.
- De novo, `I`: 4 (SW[2]). KEY[1]. `O`: visor **0**.
- 2 e 3 imprimem **1**. 0 e 1 também imprimem **1**: o primeiro divisor testado é 2 e o laço nem começa.

## POT

Base elevada ao expoente. O acumulador começa em 1, então expoente 0 imprime 1. Duas entradas, uma saída.

- `I`: base 2 (SW[1]). KEY[1].
- `I`: expoente 8 (SW[3]). KEY[1].
- `O`: visor **256**.
- Segunda passagem: base 3 (SW[0] e SW[1]), expoente 0. Visor **1**.
- 2 elevado a 10 cabe (1024). Expoente alto estoura os sete dígitos; 2^10 já confirma a conta.

## DIG

Soma dos algarismos decimais. Uma entrada, uma saída. 0 imprime 0.

- `I`: 58 (SW[1], SW[3], SW[4] e SW[5]). KEY[1].
- `O`: 5 + 8, visor **13**.
- Segunda passagem: 1023 (SW[0] a SW[9] ligadas). 1+0+2+3, visor **6**.

## SORT

Lê dez números e imprime os mesmos dez em ordem crescente. Cada saída pede KEY[1]. A conta em si é rápida; o tempo é o dos botões.

- Entre, nesta ordem: 3, 1, 4, 1, 5, 9, 2, 6, 5, 3.
  - 3 = SW[0] e SW[1]
  - 1 = SW[0]
  - 4 = SW[2]
  - 1 de novo
  - 5 = SW[0] e SW[2]
  - 9 = SW[0] e SW[3]
  - 2 = SW[1]
  - 6 = SW[1] e SW[2]
  - 5 de novo
  - 3 de novo
- As dez saídas: **1**, **1**, **2**, **3**, **3**, **4**, **5**, **5**, **6**, **9**.
- A linha 2 permanece `SORT PID 0` o tempo todo. No décimo KEY[1] o menu volta.
