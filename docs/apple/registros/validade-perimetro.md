# V2-01 e V2-03 · Validade por classe de fonte e mudança de perímetro no Mac

## Entrada no Mac

Em **Visão geral → Painel semanal → Cobertura e perímetro** (`⇧⌘V`), o exemplo sintético em memória demonstra:

- a política de validade por classe de fonte;
- a contagem de cobertura em fração (`válidas/declaradas`);
- o bloqueio por mudança de perímetro entre dois fechamentos;
- o ensaio literal de divergências compensatórias (+R$ 10 no caixa e +R$ 10 na dívida).

Fechar descarta todas as escolhas. Nada é gravado nem enviado.

## Classes de fonte do exemplo sintético

| Classe | Prazo no exemplo | Observação |
|---|---|---|
| Conta bancária | 1 dia civil | Expira após 1 dia civil da data da fonte |
| Posição em corretora | 1 dia civil | Mesmo prazo das contas |
| Passivo / dívida | 1 dia civil | Dívida entra positiva e é subtraída uma vez |
| Bem físico / estimativa | 30 dias civis | Permanece válido no passo de avanço de data |
| Referência fiscal histórica | Nunca aceita | Não serve como preço corrente; sempre pendente |
| Sem classe definida | Nunca aceita | Classe sem critério na política; sempre pendente |

Esses prazos servem apenas ao ensaio sintético. A política definitiva por classe de fonte real continua pendente de decisão do titular antes do piloto.

## Regras verificadas

- Datas civis ISO (`AAAA-MM-DD`) com calendário gregoriano puro, inclusive anos bissextos.
- `validThrough` explícito mais restritivo prevalece sobre o prazo da classe.
- Data futura fica fora da soma.
- Fontes vencidas, futuras, inválidas ou sem critério ficam fora do subtotal conhecido e bloqueiam o total completo.
- Fontes parciais (`missingCount > 0`) mantêm o subtotal conhecido e bloqueiam o total completo.
- A cobertura aparece como fração de fontes (`válidas/declaradas`) e nunca é convertida em percentual de patrimônio.
- Moedas `BRL` e `USD` permanecem separadas em cada fechamento.
- Inclusão de conta antiga, remoção de bem ou reclassificação de fonte (moeda, tipo ou classe) bloqueiam a variação econômica (`blockedByPerimeterChange`). Os dois fechamentos individuais são preservados. A visualização consultiva da base comum considera somente fontes presentes nos dois fechamentos e não altera os fechamentos oficiais.
- Injetar +R$ 10 no caixa e +R$ 10 na dívida mantém o patrimônio líquido inalterado, mas reprova a conciliação. Ela aponta as duas fontes divergentes (`+R$ 10,00` e `−R$ 10,00`) e bloqueia a comparação (`blockedByReconciliation`).

## Roteiro de verificação no Mac

| Ação | Resultado esperado | Resultado observado |
|---|---|---|
| 1. Estado inicial completo: abrir o exemplo com todas as fontes válidas | Cobertura em fração `válidas/declaradas`, total completo liberado e moedas separadas | 5/5 fontes válidas, BRL e USD separados (conferência AppKit em 18/12/2026). |
| 2. Avançar a data do fechamento | A conta de D+1 expira; o bem físico de D+30 permanece válido e continua no subtotal | D+2 expira D+1, sobra 1/5 com o bem físico de D+30 válido e o total bloqueado por `blockedByCoverage` (conferência AppKit em 18/12/2026). |
| 3. Remover o critério da classe Bem físico (`missingPolicy`) | A fonte fica pendente, sai do subtotal conhecido e bloqueia o total completo | Gera `missingPolicy` e bloqueia o total completo (conferência AppKit em 18/12/2026). |
| 4. Incluir uma referência fiscal histórica (`missingPolicy`) | A fonte fica pendente e nunca é usada como preço corrente | Gera `missingPolicy`; fonte pendente (conferência AppKit em 18/12/2026). |
| 5. Incluir uma conta antiga no fechamento final | Bloqueio por mudança de perímetro (`blockedByPerimeterChange`); fechamentos individuais preservados; base comum apenas consultiva | `blockedByPerimeterChange`, com base comum consultiva e fechamentos individuais preservados (conferência AppKit em 18/12/2026). |
| 6. Simular +R$ 10 no caixa e +R$ 10 na dívida | Patrimônio líquido inalterado; duas divergências (`+R$ 10,00` e `−R$ 10,00`) bloqueiam a comparação (`blockedByReconciliation`) | `blockedByReconciliation` com duas divergências, −1000 e +1000 centavos (conferência AppKit em 18/12/2026). |
| 7. Restaurar o exemplo | Volta ao estado do passo 1, com valores, fração e bloqueios originais | Estado inicial restaurado exatamente (conferência AppKit em 18/12/2026). |
| 8. Fechar e reabrir o painel | Escolhas descartadas; nada gravado nem enviado | `ScopeValidityPanel` renderizado em `NSHostingView` 820×680 sobre estado local em memória (conferência AppKit em 18/12/2026); fechamento e reabertura visual na GUI pendentes. |

## Limites preservados

- Sem dados reais.
- Sem persistência.
- Sem política definitiva de validade por classe aprovada para produção.
- Sem ensaio manual de VoiceOver.
- Pendentes: B12 e o piloto de seis semanas do [PRD 2.0](../PRD-2.0.md#6-validação-e-decisão-de-continuidade).

## Resultados automatizados no Mac em 18/12/2026

Sobre a base `6f1b2a4`, passaram **647 testes SwiftPM em 21 suítes** (incluindo 30 casos novos distribuídos em três suítes de `SourceValidityTests.swift`: `Política de validade por classe`, `Perímetro entre fechamentos` e `Exemplo sintético de validade e perímetro`), **737 testes no Xcode para Mac arm64 em 26 suítes** (incluindo 3 casos em `ScopeValidityPanelTests.swift` cobrindo renderização em `NSHostingView`, transições do roteiro e inicialização do `WeeklyPanel`) e a compilação **Release arm64 sem assinatura** (`CODE_SIGNING_ALLOWED=NO`).

Os testes automatizados cobriram aritmética de datas civis gregorianas AD (incluindo ano bissexto, limite `9999-12-31` com `validThrough` restritivo e rejeição de `2026-02-29` e datas anteriores a `1994-07-01`), prazos por classe de fonte (`D+1` e `D+30`), `validThrough` mais restritivo, prioridade de `missingPolicy` sobre data futura, fonte futura, moeda fora de BRL/USD, carteira parcial, bloqueio de classe sem critério e de referência fiscal histórica (`missingPolicy`), inconsistência entre classe `.debt` e `kind`, contradição de passivos, overflow em `Int64`, divergências compensatórias (+R$ 10 no caixa e +R$ 10 na dívida) e `referenceCurrency` separada, bloqueio por mudança de perímetro (inclusão, remoção e reclassificação) com base comum consultiva e combinação simultânea de perímetro + cobertura/divergência.

A coluna **Resultado observado** do roteiro acima registra a conferência automatizada de 18/12/2026. Permanecem pendentes a abertura pelo atalho `⇧⌘V`, o clique manual, a alternância visual dos controles e a escuta do VoiceOver. Não houve persistência, dados reais nem início do piloto.

### Conferência AppKit em 18/12/2026

Os passos 1 a 7 rodaram em memória sobre `ScopeValidityExample`, sem chamadas ao servidor HTTPS, na mesma bateria macOS (`roteiroValidadePerimetroOitoPassosERender()`, com `ScopeValidityPanel` renderizado em `NSHostingView` 820×680).

**Validado:** automação AppKit dos passos 1 a 7 em memória e renderização de `ScopeValidityPanel` em `NSHostingView`.

**Pendente:** atalho físico `⇧⌘V`, clique manual, escuta do VoiceOver falado, iPhone e iPad em aparelho físico, política definitiva de validade por classe de fonte real, decisões de produto, assinatura Apple Developer e as seis semanas reais de piloto. Esta nota não libera o piloto, dados reais nem a homologação B12 (ver [PRD 2.0, seção 6](../PRD-2.0.md#6-validação-e-decisão-de-continuidade)).
