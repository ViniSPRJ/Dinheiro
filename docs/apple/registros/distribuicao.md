# G04 · Distribuição da consulta

**Bloqueada.** O [aceite B12](aceite-consulta.md) ainda está pendente. A rodada 6 registra testes no Mac e nos simuladores de iPad e iPhone. As evidências valem para a revisão testada. Ainda não há SHA homologado para distribuição.

O [projeto](../../../apps/ios/Dinheiro.xcodeproj/project.pbxproj) usa `local.dinheiro.Dinheiro`, versão 1.0, build 1, macOS 14 e iOS/iPadOS 17 como referências locais. Produto deve confirmar identificador, versões mínimas, equipe e canal. Este plano não cria certificados, assina arquivos ou envia builds.

## Critérios de liberação

| Responsável | Evidência obrigatória antes de avançar |
|---|---|
| Produto e revisão independente | Fixar escopo de consulta, SHA completo, versão e número de build. Registrar parecer, defeitos resolvidos e aprovação de B12. Repetir os cenários afetados por mudanças. |
| Backend | Em homologação isolada, verificar restauração do backup e compatibilidade da API anterior. Aplicar as [migrações](../../../apps/api/prisma/migrations) de moeda de aquisição e sessão de renovação, gerar o cliente Prisma e validar a API antes do app. Testar HTTPS confiável pelo app original, cookie Secure, expiração, renovação concorrente e saída. |
| QA Apple | No Mac, iPad e iPhone, registrar dispositivo, sistema, Xcode, builds, testes e evidências sanitizadas por SHA. Repetir a [matriz do PRD](../PRD.md), inclusive autenticação do proprietário, VoiceOver falado, teclado, texto ampliado, perda de conexão e falha isolada do M1. Medir dez entradas e atualizações por destino, mediana e pior caso. |
| QA de produto | Validar Planejamento, detalhes da carteira e menu Consultar no Mac. Confirmar separação BRL/USD, indisponibilidade sem base comparável, manutenção das demais seções após falha parcial e ausência de gravações financeiras ou inferência real nas simulações. |
| Privacidade | Inventariar dados coletados e destinos, revisar avisos, permissões, registros, capturas e política publicada. Testar [cache opcional](../../../apps/ios/Dinheiro/Core/CachePolicy.swift) com agregados da sessão, bloqueio, expiração, troca de usuário e servidor, revogação e descarte da chave. Sem extensão de widget ou envio de carteira para IA. |
| Responsável pela distribuição | Após autorização específica, conferir assinatura, perfis e capacidades mínimas por destino, validar o arquivo Release e registrar checksum e referência do artefato anterior. Se o canal aprovado for TestFlight, começar com grupo interno restrito, dados sintéticos e critérios de interrupção. |
| Produto e distribuição | Antes de revisão externa, conferir notas, privacidade, acessibilidade, conta de demonstração isolada e instruções para revisão. Registrar autorização separada para submeter e publicar. |

## Suspensão e reversão

Interromper os convites e a distribuição diante de dados entre sessões, divergência monetária sem explicação, escrita ou envio externo indevido, falha de autenticação, perda de acesso à consulta ou defeito bloqueador. Registrar SHA, destino e evidências sem dados pessoais. Produto coordena a suspensão e comunica os testadores.

Distribuição retira o build de teste afetado e orienta os testadores sobre a última versão aprovada, se disponível. Uma versão instalada pode continuar em uso. Backend preserva as colunas e os dados existentes, verifica compatibilidade antes de reverter a API e evita reativar a falha de renovação. Sem versão segura anterior, manter distribuição suspensa até corrigir, repetir B12 e obter nova aprovação.
