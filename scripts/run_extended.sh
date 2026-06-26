#!/bin/bash
# run_extended.sh
# Executa E2, E4, E6 (monitoramento estendido) com 10 repetições cada
# PREREQUISITO: monitoramento deve estar rodando (monitoring/docker-compose.monitoring.yml)
# Uso: ./run_extended.sh [--dry-run]

set -uo pipefail

DRY_RUN=false
if [ "${1:-}" = "--dry-run" ]; then
  DRY_RUN=true
fi

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RESULTS_DIR="$BASE_DIR/results/raw"
LOG_DIR="$BASE_DIR/logs"

STRATEGIES=("e2:scripts/e2_browsing_estendido.js" "e4:scripts/e4_shopping_estendido.js" "e6:scripts/e6_ordering_estendido.js")
REPS=10

RESET_DB_SQL="
TRUNCATE TABLE order_line CASCADE;
TRUNCATE TABLE orders CASCADE;
TRUNCATE TABLE shopping_cart CASCADE;
"

# Habilitar slow query logging no PostgreSQL (persiste entre restarts)
enable_pg_logging() {
  docker exec tpcw-db psql -U tpcwuser -d tpcw \
    -c "ALTER SYSTEM SET logging_collector = on;" 2>/dev/null || true
  docker exec tpcw-db psql -U tpcwuser -d tpcw \
    -c "ALTER SYSTEM SET log_min_duration_statement = 200;" 2>/dev/null || true
}

echo "=========================================="
echo "  EXECUÇÃO: Estratégias Estendidas"
echo "  Data: $(date '+%Y-%m-%d %H:%M')"
echo "  Diretório: $BASE_DIR"
echo "  Repetições por estratégia: $REPS"
echo "  Total de execuções: $((3 * REPS))"
echo "=========================================="

# Verificar monitoramento
if ! $DRY_RUN; then
  PROM_STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:9090/api/v1/targets 2>/dev/null || echo "000")
  if [ "$PROM_STATUS" != "200" ]; then
    echo "ERRO: Prometheus não está acessível (HTTP $PROM_STATUS)."
    echo "Rode primeiro: cd monitoring/ && docker-compose -f docker-compose.monitoring.yml up -d"
    exit 1
  fi
  echo "Prometheus OK."

  NODE_STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:9100/metrics 2>/dev/null || echo "000")
  if [ "$NODE_STATUS" != "200" ]; then
    echo "AVISO: node-exporter não acessível. Métricas de CPU/memória não serão coletadas."
  else
    echo "node-exporter OK."
  fi

  PG_STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:9187/metrics 2>/dev/null || echo "000")
  if [ "$PG_STATUS" != "200" ]; then
    echo "AVISO: postgres-exporter não acessível. Métricas do banco não serão coletadas."
  else
    echo "postgres-exporter OK."
  fi

  # Configurar slow query log ANTES do primeiro restart (persiste em postgresql.auto.conf)
  echo "Configurando PostgreSQL logging_collector..."
  enable_pg_logging
fi

for entry in "${STRATEGIES[@]}"; do
  IFS=':' read -r STRAT SCRIPT_REL <<< "$entry"
  SCRIPT="$BASE_DIR/$SCRIPT_REL"

  echo ""
  echo "=========================================="
  echo "  ESTRATÉGIA: $STRAT (monitoramento estendido)"
  echo "  Script: $SCRIPT"
  echo "=========================================="

  $DRY_RUN || mkdir -p "$RESULTS_DIR/$STRAT" "$LOG_DIR"

  for i in $(seq -w 1 $REPS); do
    echo ""
    echo "--- $STRAT / Repetição $i de $REPS ---"

    if $DRY_RUN; then
      echo "  [DRY-RUN] docker restart tpcw-app && docker restart tpcw-db"
      echo "  [DRY-RUN] warm-up: k6 run --vus 50 --duration 30s $SCRIPT"
      echo "  [DRY-RUN] k6 run --out json=$RESULTS_DIR/$STRAT/${STRAT}_run${i}.json"
      echo "  [DRY-RUN]   + coleta Prometheus (CPU, mem, pg_conn)"
      echo "  [DRY-RUN]   + slow query log"
      continue
    fi

    # Reiniciar app e banco (logging_collector ativa após restart)
    echo "  Reiniciando tpcw-app e tpcw-db..."
    docker restart tpcw-app > /dev/null 2>&1
    docker restart tpcw-db > /dev/null 2>&1

    # Aguardar app + db responderem
    echo "  Aguardando serviços iniciarem..."
    APP_READY=false
    for attempt in 1 2 3 4 5; do
      sleep 10
      STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/tpcw/TPCW_home_interaction 2>/dev/null || echo "000")
      DB_OK=$(docker exec tpcw-db psql -U tpcwuser -d tpcw -c "SELECT 1;" 2>/dev/null || echo "0")
      if [ "$STATUS" = "200" ] && echo "$DB_OK" | grep -q "1"; then
        APP_READY=true
        echo "  App + DB OK (tentativa $attempt)."
        break
      fi
      echo "  Tentativa $attempt: HTTP $STATUS, DB=$DB_OK"
    done

    if [ "$APP_READY" = false ]; then
      echo "  ERRO: serviços não responderam após 50s. Pulando repetição."
      continue
    fi

    # Resetar dados transacionais (AGORA o banco está pronto)
    echo "  Resetando dados de compras no banco..."
    docker exec tpcw-db psql -U tpcwuser -d tpcw -c "$RESET_DB_SQL" > /dev/null 2>&1 || \
      echo "  AVISO: reset SQL falhou."

    # Warm-up
    echo "  Warm-up (30s, 50 VUs)..."
    k6 run --vus 50 --duration 30s "$SCRIPT" > /dev/null 2>&1 || true
    sleep 5

    # Registrar timestamp de início (APÓS warm-up)
    START_TS=$(date +%s)

    # Execução real
    echo "  Executando teste..."
    EXIT_CODE=0
    k6 run \
      --out json="$RESULTS_DIR/$STRAT/${STRAT}_run${i}.json" \
      --summary-export="$RESULTS_DIR/$STRAT/${STRAT}_run${i}_summary.json" \
      "$SCRIPT" 2>&1 | tee -a "$LOG_DIR/${STRAT}_run${i}.log" || EXIT_CODE=${PIPESTATUS[0]}

    if [ "$EXIT_CODE" -ne 0 ]; then
      echo "  AVISO: k6 retornou código $EXIT_CODE. Verificar logs."
    fi

    # Registrar timestamp de fim
    END_TS=$(date +%s)
    DURATION=$((END_TS - START_TS))
    [ "$DURATION" -lt 30 ] && DURATION=30

    # Coletar métricas do Prometheus
    echo "  Coletando métricas de infraestrutura..."

    # CPU
    curl -s -g "http://localhost:9090/api/v1/query_range?query=rate(node_cpu_seconds_total{mode!=\"idle\"}[${DURATION}s])&start=${START_TS}&end=${END_TS}&step=5s" \
      > "$RESULTS_DIR/$STRAT/${STRAT}_run${i}_prom_cpu.json" 2>/dev/null
    echo "    CPU: $RESULTS_DIR/$STRAT/${STRAT}_run${i}_prom_cpu.json"

    # Memória
    curl -s "http://localhost:9090/api/v1/query_range?query=node_memory_MemAvailable_bytes&start=${START_TS}&end=${END_TS}&step=5s" \
      > "$RESULTS_DIR/$STRAT/${STRAT}_run${i}_prom_mem.json" 2>/dev/null
    echo "    Memória: $RESULTS_DIR/$STRAT/${STRAT}_run${i}_prom_mem.json"

    # Conexões PostgreSQL
    curl -s "http://localhost:9090/api/v1/query_range?query=pg_stat_activity_count&start=${START_TS}&end=${END_TS}&step=5s" \
      > "$RESULTS_DIR/$STRAT/${STRAT}_run${i}_prom_pg_conn.json" 2>/dev/null
    echo "    PG conexões: $RESULTS_DIR/$STRAT/${STRAT}_run${i}_prom_pg_conn.json"

    # Slow query log
    PG_LOG_DIR="/var/lib/postgresql/data/log"
    LOG_FILES=$(docker exec tpcw-db bash -c "ls ${PG_LOG_DIR}/*.log 2>/dev/null" 2>/dev/null || echo "")
    if [ -n "$LOG_FILES" ]; then
      docker exec tpcw-db bash -c "cat ${PG_LOG_DIR}/*.log" \
        > "$RESULTS_DIR/$STRAT/${STRAT}_run${i}_slow_queries.log" 2>/dev/null || true
      echo "    Slow queries: $RESULTS_DIR/$STRAT/${STRAT}_run${i}_slow_queries.log"
      # Limpar log para próxima execução
      docker exec tpcw-db bash -c "truncate -s 0 ${PG_LOG_DIR}/*.log" 2>/dev/null || true
    else
      echo "    AVISO: nenhum .log em ${PG_LOG_DIR}. logging_collector pode estar inativo."
      : > "$RESULTS_DIR/$STRAT/${STRAT}_run${i}_slow_queries.log"
    fi

    echo "  Repetição $i concluída."
    sleep 10
  done

  echo ""
  echo "  $STRAT finalizada ($REPS repetições)."
done

echo ""
echo "=========================================="
echo "  TODAS AS ESTRATÉGIAS ESTENDIDAS FINALIZADAS"
echo "  Data: $(date '+%Y-%m-%d %H:%M')"
echo "  Total: $((3 * REPS)) execuções"
echo "=========================================="
