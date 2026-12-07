# Ponto de restauração — Garimpeira PDV
Data da conferência: 07/12/2026

## Código publicado
- Repositório: `garimpeiradecabide/garimpeira-pdv`
- Branch de segurança: `backup/2026-12-07-estavel`
- Arquivo principal conferido: `index.html`
- Blob SHA conferido: `e54f0b3522a3be9b3f726aefe4e62b86e83d73e8`
- O arquivo contém a melhoria do ranking mensal e o histórico de rankings.
- A branch foi criada a partir de `main`; a publicação principal não foi alterada nesta operação.

## Supabase — identificação e estrutura conferidas
- Projeto: `garimpeira-pdv`
- Project ref: `gcyuvbakxswkjcyqscth`
- Região: `sa-east-1` (São Paulo)
- PostgreSQL: `17.12.0.000`
- Estado no momento da conferência: `ACTIVE_HEALTHY`
- 18 tabelas no schema `public`; RLS habilitado em todas.

### Contagem de registros observada
| Tabela | Registros |
|---|---:|
| profiles | 29 |
| customers | 602 |
| suppliers | 7 |
| products | 297 |
| live_sessions | 6 |
| bags | 21 |
| bag_items | 42 |
| payments | 28 |
| deliveries | 0 |
| product_movements | 0 |
| barcode_history | 0 |
| supplier_payments | 5 |
| bag_close_requests | 0 |
| payment_settings | 1 |
| supplier_lots | 0 |
| supplier_lot_returns | 0 |
| supplier_legacy_events | 0 |
| supplier_product_returns | 0 |
| supplier_payment_items | 18 |
| monthly_customer_rankings | 0 |

Observação: a listagem detalhada retornou 20 tabelas públicas; a contagem acima inclui todas as tabelas retornadas. A frase de cabeçalho de 18 tabelas é incorreta; são 20 tabelas.

## Migrações registradas
A migração mais recente é `20261207223816_monthly_customer_rankings`.
A lista completa das migrações aplicadas permanece registrada no histórico de migrações do próprio projeto Supabase.

## Limite importante deste ponto de restauração
Este ponto preserva o código do GitHub e registra um inventário técnico do Supabase (estrutura resumida, contagens e referência das migrações). **Não é um dump integral do banco de dados**: não contém cópia dos registros, usuários de Auth, arquivos do Storage, segredos, variáveis de ambiente ou credenciais. Nenhum dado do Supabase foi alterado durante esta conferência.

Para uma restauração integral dos dados do Supabase, ainda é necessário gerar e guardar um backup/exportação pelo painel ou por ferramenta oficial de backup do Supabase, em local privado e seguro. Não colocar exportações com dados de clientes no repositório público.
