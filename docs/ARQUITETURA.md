# Arquitetura

```
App/            SwiftUI, microfone, voz, agenda, alarmes, Siri. Só compila em um Mac
UltronCore/     O cérebro, em Swift puro. Compila e é testado também no Linux
backend/        Português no servidor do computador
project.yml     Gera o ULTRON.xcodeproj (XcodeGen). O projeto já vem gerado
```

## O caminho de um pedido

1. `Listener` transcreve a fala. `VoiceFlow` decide quando você terminou.
2. `Assistant` tenta `Commands` primeiro: hora, alarme, lembrete e afins são feitos na hora, sem IA.
3. Se precisar de IA: computador, depois provedores de nuvem na sua ordem, depois o modelo da Apple. Um que falha descansa 1 minuto.
4. Toda ferramenta passa por `Assistant.execute`: risco, confirmação, execução, registro. Não há outro caminho.
5. `Speaker` fala frase por frase, enquanto a resposta ainda chega.

## Segurança

- **Chaves:** Keychain, só neste aparelho, fora de backup. Nenhuma no código.
- **Confirmação:** ligar, apagar, rodar Atalho e tudo que age no computador sempre perguntam. O texto da pergunta é escrito pelo código, não pela IA.
- **Conteúdo de fora** (páginas, notícias, convites, texto copiado, respostas do computador): entra marcado como informação. Depois dele, até ações comuns passam a pedir confirmação, por toque.
- **Leitura de páginas:** só endereços públicos. Rede local e redirecionamentos para ela são bloqueados.
- **Computador:** HTTPS pelo Tailscale, com chave de pareamento. O servidor só escuta em `127.0.0.1`; nada é aberto na internet.
- **Siri e Atalhos:** exigem iPhone desbloqueado. O que precisa de confirmação não é feito por ali.
- **Segredos:** senhas, cartões e chaves são recusados na memória e escondidos no histórico e no registro.

## Bateria

Esfera a 30 quadros por segundo parada, 60 em uso e 20 com pouca energia ou aparelho quente. O microfone desliga 7 segundos depois da última fala. O computador só é consultado com o app na tela.
