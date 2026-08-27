<!-- README adaptado ao conteúdo do repositório. -->
# Custo Experimental e Valor Diagnóstico — Artefatos do estudo

Repositório com os artefatos, código e dados do trabalho "Custo Experimental e Valor Diagnóstico em Estratégias de Teste de Desempenho para Aplicações Web" (SAST 2026), participante do CBSoft 2026 Artifact Festival.

[📄 Artigo (camera-ready)](./34459_Camera-ready.pdf)

Principais objetivos:
- Tornar disponíveis código, dados brutos e scripts para reprodução das execuções experimentais.
- Documentar como replicar o ambiente (TPC-W sobre Tomcat + PostgreSQL) e o ecossistema de monitoramento (Prometheus + Grafana).

---

## Índice
- Visão geral
- Requisitos
- Passo a passo rápido
- Estrutura do repositório
- Como reproduzir os experimentos
- Resultados e análise
- Como citar
- Autores
- Licença

---

## Visão geral
O experimento cruza três perfis de carga (*browsing*, *shopping*, *ordering*) com duas configurações de monitoramento (*básico*, *estendido*) em uma loja eletrônica baseada no benchmark TPC-W (rework). Coletamos métricas de aplicação, sistema e consultas lentas para avaliar custo de preparação vs. valor diagnóstico.

## Requisitos
- Docker & Docker Compose
- k6 (para executar os scripts de carga)
- `node_exporter`, `postgres_exporter` e Prometheus (configurados em `monitoring/`)

Instalação rápida (exemplo):
```bash
# Instale Docker e Docker Compose conforme seu sistema operacional
# Instale k6: https://k6.io/docs/getting-started/installation/
```

## Passo a passo (Rápido)
1. Subir o ecossistema de monitoramento (Prometheus + Grafana + exporters):
```bash
docker compose -f monitoring/docker-compose.monitoring.yml up -d
```
2. Iniciar a aplicação TPC-W (Tomcat + PostgreSQL) conforme seu procedimento local. Se houver um `docker-compose.yml` para a aplicação, execute:
```bash
docker compose up -d
```
3. Executar um perfil de carga com k6 (exemplo — Ordering estendido):
```bash
k6 run scripts/e6_ordering_estendido.js
```
4. Para executar conjuntos automatizados de execuções:
```bash
bash scripts/run_basic.sh
bash scripts/run_extended.sh
```
5. Acompanhar métricas e dashboards no Grafana (ver `monitoring/docker-compose.monitoring.yml` para portas expostas).

Observação: os scripts k6 para cada cenário estão em `scripts/` (e1..e6, básico/estendido).

## Estrutura do repositório
- `34459_Camera-ready.pdf` — PDF do artigo (camera-ready).
- `scripts/` — cenários k6 e scripts de automação (`run_basic.sh`, `run_extended.sh`).
- `monitoring/` — `docker-compose.monitoring.yml`, `prometheus.yml` e configurações do Grafana/exporters.
- `results/raw/` — arquivos JSON/CSV e logs brutos (por execução).
- `results/processed/` — dados consolidados quando aplicável (`results/processed/consolidated_metrics.csv`).
- `analysis/` — scripts e notebooks de análise (ex.: `results/analysis/consolidate.py`).
- `docs/` — materiais suplementares e relatórios.

## Como reproduzir os experimentos (detalhado)
1. Ajuste portas e variáveis em `monitoring/docker-compose.monitoring.yml` se necessário.
2. Levante o monitoramento:
```bash
docker compose -f monitoring/docker-compose.monitoring.yml up -d
```
3. Garanta que a aplicação (Tomcat + PostgreSQL) esteja rodando.
4. Execute os scripts k6 de interesse:
```bash
k6 run scripts/e1_browsing_basico.js
k6 run scripts/e2_browsing_estendido.js
# ... outros scripts em scripts/
```
5. Saídas de cada execução são salvas em `results/raw/<cenario>/` (JSONs do k6, métricas Prometheus exportadas e slow query logs).

## Resultados e análise
- Dados brutos: `results/raw/` (JSONs do k6, métricas Prometheus e slow query logs).
- Dados processados: `results/processed/` (ex.: `consolidated_metrics.csv`).
- Scripts de consolidação: `results/analysis/consolidate.py`.
- Notebooks e gráficos: `docs/` e `analysis/`.

## Como citar
Por favor, cite o artigo principal ao utilizar estes artefatos. Referência completa no PDF `34459_Camera-ready.pdf`.

## Autores
- Eric Santos de Moraes (LESSE/UNIPAMPA)
- Luan Evander Pimentel Tavares (LESSE/UNIPAMPA)
- Elder de Macedo Rodrigues (LESSE/PPGES/UNIPAMPA)
- Anielle Andrade (LESSE/PPGES/UNIPAMPA)
- Maicon Bernardino (LESSE/PPGES/UNIPAMPA)

## Licença
Este repositório é disponibilizado sob a licença MIT. Veja o arquivo `LICENSE` na raiz para o texto completo.