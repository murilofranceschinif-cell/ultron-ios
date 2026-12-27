# Auditoria do OpenUltron

Versão estudada: commit `4b0a0aa`, licença Apache 2.0. O README original diz que não existe versão para iPhone.

## O que é

| Parte | Tecnologia | No iPhone |
|---|---|---|
| Servidor no computador | Python, FastAPI | **Reutilizado como está.** O app conversa com ele |
| Interface | React dentro do Tauri | Refeita em SwiftUI. A esfera foi portada de WebGL para Metal |
| App Android | WebView do Tauri com plugins em Kotlin | Não roda no iOS. Os plugins foram trocados por APIs da Apple |
| Pilot (toca na tela de outros apps) | Acessibilidade do Android | Impossível no iOS. Veja [LIMITES.md](LIMITES.md) |

## O que foi aproveitado

| Original | Aqui (`UltronCore`) |
|---|---|
| `brain.ts`, `ultron_brain.py`: provedores e troca quando um falha | `Providers.swift`, `Assistant.swift` |
| `phone_link.py`, `PhoneLink.tsx`: pareamento por QR Code | `PCLink.swift`, mesmo protocolo |
| `echo.ts`, `utterance.ts`: eco, interrupção e fim de frase | `Speech.swift`, `VoiceFlow.swift`, adaptados ao português |
| Comandos rápidos sem IA | `Commands.swift`, `PTDate.swift`, reescritos em português |
| `systemPrompt` | `Persona`, em português |
| Memória e histórico | `Memory.swift`, com sincronização do histórico |
| `neuralOrb.ts`, `orbStates.ts` | `Orb.swift`, `OrbShader.swift` |

## O que ficou no computador

E-mail, arquivos, navegador, programas e demais conectores do OpenUltron continuam lá. O iPhone os usa pela ferramenta `ask_pc`, sempre com a sua confirmação antes de agir.

## O que não veio, e por quê

- **Pilot:** o iOS não permite.
- **Modelo Gemma de 2,5 GB no aparelho:** trocado pelo modelo da Apple (iOS 26 com Apple Intelligence), que já vem no iPhone e não ocupa espaço do app.
- **Identificação da voz do dono e cabeça 3D:** não incluídas nesta versão.
- **Escuta permanente em segundo plano:** o iOS não permite. A Siri faz esse papel.
