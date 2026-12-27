# O que foi testado

Situação em 27 de dezembro de 2026.

## Testado de verdade

| O quê | Como |
|---|---|
| Comandos, datas em português, eco, interrupção, “sim/não” | Testes automáticos em Swift |
| Fluxo de voz: ouvir, enviar, falar por cima, parar, confirmar, “Ultron” | Testes automáticos, sem áudio real |
| Memória e histórico: gravar, editar, apagar, recusar segredos | Testes automáticos |
| Confirmação, conteúdo malicioso, bloqueio de rede local | Testes automáticos |
| Troca de provedor quando um falha | Testes automáticos com respostas simuladas |
| Pareamento, chave errada, histórico, confirmação de ação, queda e reconexão | Contra o **servidor OpenUltron real**, com uma IA simulada |
| Chave inválida no Google | Contra o serviço real |
| Aparência da esfera em cada estado | O código do shader, rodado fora do iPhone |
| Compilação do app para iPhone | GitHub, num Mac com o SDK do iOS 26.5 |
| Apresentação, início, conversa sem IA, memória, lembrete, confirmação, ajustes, reabrir | 6 testes que usam o app num **iPhone simulado**, com fotos conferidas a olho |

O resultado de cada versão fica na aba **Actions** do GitHub.

## Ainda não testado

| O quê | Por quê |
|---|---|
| Instalação com o seu Apple ID | Só você pode fazer |
| Agenda e contatos com dados reais | O iPhone simulado está vazio |
| Microfone, voz, cancelamento de eco, câmera, ligação, alarmes | Só em um iPhone de verdade |
| Modelo da Apple sem internet | Só em um iPhone com Apple Intelligence |
| Conversa com uma IA real | Exige a sua chave |
| Bateria e uso com a tela apagada | Só em um iPhone de verdade |
| Tailscale entre iPhone e computador | Só com os seus aparelhos |

## Roteiro no seu iPhone

1. Abrir, passar pela apresentação, testar a chave.
2. “Que horas são?”, “me lembre de beber água em 2 minutos”, “timer de 1 minuto”.
3. Pedir uma história longa e falar por cima. Depois, dizer “para”.
4. Repetir o 3 no alto-falante e no fone Bluetooth.
5. “Lembra que…”, fechar o app, abrir e perguntar.
6. “O que tenho amanhã?”, marcar algo, apagar: deve pedir confirmação.
7. Modo Avião: hora e lembrete funcionam; conversa livre explica o que falta.
8. Receber uma ligação enquanto ele fala.
9. Parear o computador, desligá-lo no meio e ligar de novo.
10. Anotar a bateria antes e depois de 15 minutos.

## Repetir os testes

```
swift test --package-path UltronCore
xcodebuild test -project ULTRON.xcodeproj -scheme ULTRON -destination 'platform=iOS Simulator,name=iPhone 17'
```

Os testes com servidor real só rodam com `ULTRON_PC_URL` e `ULTRON_PC_KEY`.
