# O computador como cérebro

O app usa o OpenUltron sem modificações. Estes passos são para deixá-lo em português e ligá-lo ao iPhone.

## Conectar

1. Instale o [OpenUltron](https://github.com/codeWithNitish01/OpenUltron) no computador.
2. Instale o [Tailscale](https://tailscale.com/download) no computador e no iPhone, com a mesma conta.
3. No OpenUltron: **Settings › Phone › Pair my phone**.
4. No iPhone: **Ajustes › Computador › Ler o QR Code**.

O QR Code contém a chave de acesso ao seu computador. Não mostre nem envie para ninguém. Se perder o iPhone, use **Unpair all phones** no computador.

## Português no computador

Defina estas variáveis de ambiente antes de abrir o OpenUltron:

```
ULTRON_STT_LANGUAGE=pt
ULTRON_REPLY_LANGUAGE=Brazilian Portuguese
ULTRON_VOICE=pt-BR-AntonioNeural
ULTRON_DESKTOP_STT=small
```

`pt.json` ensina o computador a entender “sim”, “cancela” e “lembra que”. **Opcional, e só para falar direto com o computador:** o iPhone não precisa dele.

O OpenUltron pede que uma pessoa que fala o idioma confira cada frase antes, porque um “sim” errado pode autorizar uma ação. Leia as linhas `yes`, `yes_and` e `no`, escreva seu nome em `checked_by` e copie o arquivo para `src/ultron/languages/`.
