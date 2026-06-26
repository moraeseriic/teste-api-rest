#!/bin/bash
# run_basic.sh
# Executa E1, E3, E5 (monitoramento básico) com 10 repetições cada
# Uso: ./run_basic.sh [--dry-run]

set -uo pipefail

DRY_RUN=false
if [ "${1:-}" = "--dry-run" ]; then
  DRY_RUN=true
fi

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RESULTS_DIR="$BASE_DIR/results/raw"
LOG_DIR="$BASE_DIR/logs"

STRATEGIES=("e1:scripts/e1_browsing_basico.js" "e3:scripts/e3_shopping_basico.js" "e5:scripts/e5_ordering_basico.js")
REPS=10

RESET_DB_SQL="
TRUNCATE TABLE order_line CASCADE;
TRUNCATE TABLE orders CASCADE;
TRUNCATE TABLE shopping_cart CASCADE;
"

# Habilitar logging_collector no PostgreSQL (requer restart, feito abaixo)
enable_pg_logging() {
  docker exec tpcw-db psql -U tpcwuser -d tpcw \
    -c "ALTER SYSTEM SET logging_collector = on;" 2>/dev/null
  docker exec tpcw-db psql -U tpcwuser -d tpcw \
    -c "ALTER SYSTEM SET log_min_duration_statement = 200;" 2>/dev/null
}

echo "=========================================="
echo "  EXECUÇÃO: Estratégias Básicas"
echo "  Data: $(date '+%Y-%m-%d %H:%M')"
echo "  Diretório: $BASE_DIR"
echo "  Repetições por estratégia: $REPS"
echo "  Total de execuções: $((3 * REPS))"
echo "=========================================="

if $DRY_RUN; then
  echo ""
  echo "  *** MODO DRY-RUN ***"
  echo "  Nenhum teste será executado."
  echo ""
fi

# Configurar slow query log antes do primeiro restart
if ! $DRY_RUN; then
  echo "Configurando PostgreSQL logging_collector..."
  enable_pg_logging
fi

for entry in "${STRATEGIES[@]}"; do
  IFS=':' read -r STRAT SCRIPT_REL <<< "$entry"
  SCRIPT="$BASE_DIR/$SCRIPT_REL"

  echo ""
  echo "=========================================="
  echo "  ESTRATÉGIA: $STRAT"
  echo "  Script: $SCRIPT"
  echo "=========================================="

  $DRY_RUN || mkdir -p "$RESULTS_DIR/$STRAT" "$LOG_DIR"

  if $DRY_RUN; then
    echo "  [DRY-RUN] mkdir -p $RESULTS_DIR/$STRAT"
  fi

  for i in $(seq -w 1 $REPS); do
    echo ""
    echo "--- $STRAT / Repetição $i de $REPS ---"

    if $DRY_RUN; then
      echo "  [DRY-RUN] docker restart tpcw-app && docker restart tpcw-db"
      echo "  [DRY-RUN] warm-up: k6 run --vus 50 --duration 30s $SCRIPT"
      echo "  [DRY-RUN] k6 run --out json=$RESULTS_DIR/$STRAT/${STRAT}_run${i}.json"
      echo "  [DRY-RUN]   --summary-export=$RESULTS_DIR/$STRAT/${STRAT}_run${i}_summary.json"
      continue
    fi

    # Reiniciar app e banco para estado limpo (logging_collector ativa após restart)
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

    # Warm-up (descartado)
    echo "  Warm-up (30s, 50 VUs)..."
    k6 run --vus 50 --duration 30s "$SCRIPT" > /dev/null 2>&1 || true
    sleep 5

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

    echo "  Summary: $RESULTS_DIR/$STRAT/${STRAT}_run${i}_summary.json"
    echo "  Repetição $i concluída."
    sleep 10
  done

  echo ""
  echo "  $STRAT finalizada ($REPS repetições)."
done

echo ""
echo "=========================================="
echo "  TODAS AS ESTRATÉGIAS BÁSICAS FINALIZADAS"
echo "  Data: $(date '+%Y-%m-%d %H:%M')"
echo "  Total: $((3 * REPS)) execuções"
echo "=========================================="
