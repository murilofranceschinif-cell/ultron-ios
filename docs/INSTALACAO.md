# Instalar no seu iPhone

A Apple só deixa abrir apps assinados com um Apple ID. Essa assinatura precisa ser feita por você. Escolha um caminho:

| | Precisa de | Custo | Vale por |
|---|---|---|---|
| **A. Mac com Xcode** | Mac com Xcode 26 | Grátis | 7 dias; depois, repetir o passo 5 |
| **B. Computador Windows ou Mac, sem Xcode** | Sideloadly ou AltStore | Grátis | 7 dias; renova pelo mesmo programa |
| **C. TestFlight** | Conta Apple Developer | US$ 99 por ano | 90 dias por versão |

Renovar não apaga conversas nem memórias, desde que você não remova o app.

## A. Com um Mac

1. Instale o Xcode pela App Store e abra `ULTRON.xcodeproj`.
2. Em **Xcode › Settings › Accounts**, entre com seu Apple ID.
3. Clique em **ULTRON** (ícone azul), alvo **ULTRON**, aba **Signing & Capabilities**. Em **Team**, escolha seu nome. Se aparecer erro no **Bundle Identifier**, troque `br.ultron.app` por algo só seu, como `br.seunome.ultron`.
4. No iPhone, ligue **Ajustes › Privacidade e Segurança › Modo de Desenvolvedor**. Ele reinicia. A opção só aparece depois de conectar o iPhone ao Xcode.
5. Conecte o iPhone pelo cabo, escolha-o no alto da janela e aperte **▶**.
6. No iPhone, em **Ajustes › Geral › VPN e Gerenciamento de Dispositivo**, toque no seu Apple ID e em **Confiar**.

## B. Sem Mac

1. No computador, baixe `ULTRON-sem-assinatura.ipa` em [Releases](https://github.com/murilofranceschinif-cell/ultron-ios/releases/tag/teste).
2. No Windows, instale o iTunes e o iCloud baixados do site da Apple, não os da Microsoft Store.
3. Instale o [Sideloadly](https://sideloadly.io). O [AltStore](https://altstore.io) também serve. São programas de terceiros, não da Apple: se preferir, crie um Apple ID só para isso.
4. Conecte o iPhone pelo cabo e toque em **Confiar** neste computador.
5. Arraste o `.ipa` para o Sideloadly, escreva o Apple ID e clique em **Start**.
6. No iPhone, em **Ajustes › Geral › VPN e Gerenciamento de Dispositivo**, toque no seu Apple ID e em **Confiar**.
7. Ligue **Ajustes › Privacidade e Segurança › Modo de Desenvolvedor**. O iPhone reinicia. Abra o ULTRON.

O `.ipa` do GitHub não tem assinatura. Ele não abre no iPhone sem o passo 5.

## C. TestFlight

1. Entre no [Apple Developer Program](https://developer.apple.com/programs/).
2. Crie o app no App Store Connect com o mesmo Bundle Identifier.
3. No Xcode: **Product › Archive**, depois **Distribute App › TestFlight Internal Only**.
4. No iPhone, instale o TestFlight e abra o convite.

## Na primeira abertura

O app guia tudo: chave gratuita de IA, computador (opcional), microfone, permissões e memória.

Para uma voz mais natural, baixe uma Premium em **Ajustes › Acessibilidade › Ler e Falar › Vozes › Português (Brasil)**.

Para chamar com um botão: **Ajustes › Botão de Ação › Atalho › Falar com o ULTRON**, ou **Acessibilidade › Toque › Tocar Atrás**.
