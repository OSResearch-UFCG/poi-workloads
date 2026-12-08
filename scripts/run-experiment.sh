#!/usr/bin/env bash
# Roda uma execução: app + configuração.
# Uso: ./run-experiment.sh <cpu|io|memory> <baseline|h1|h2|v1|v2> <CAP> [parametro]
# Saída em results/<app>/<config>/
set -eu

APP="${1:?uso: $0 <cpu|io|memory> <baseline|h1|h2|v1|v2> <CAP> [parametro]}"
CONFIG="${2:?informe a configuração}"
CAP="${3:?informe o CAP (veja calibrate.sh)}"
PARAM="${4:-}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
case "$APP" in
  cpu) DEPLOY=cpu-bound ;;
  io) DEPLOY=io-bound ;;
  memory) DEPLOY=memory-bound ;;
  *) echo "app inválido: $APP"; exit 1 ;;
esac

OUT="$ROOT/results/$APP/$CONFIG"
mkdir -p "$OUT"

echo "== Reiniciando o cenário"
kubectl delete hpa --all --ignore-not-found
kubectl delete vpa --all --ignore-not-found
kubectl scale deployment "$DEPLOY" --replicas=1
kubectl rollout restart deployment "$DEPLOY"
kubectl rollout status deployment "$DEPLOY" --timeout=180s
sleep 30

case "$CONFIG" in
  baseline) ;;
  h1|h2) kubectl apply -f "$ROOT/infra/hpa/hpa-$DEPLOY-$CONFIG.yaml" ;;
  v1|v2)
    kubectl apply -f "$ROOT/infra/vpa/vpa-$DEPLOY-$CONFIG.yaml"
    # O VPA só troca o pod depois de acumular histórico. Antes da medição,
    # damos 4 min de carga moderada e esperamos o pod ser recriado.
    echo "== Pré-aquecimento do VPA (4 min)"
    k6 run -q -e APP="$APP" -e CAP="$CAP" -e PRE=1 ${PARAM:+-e PARAM="$PARAM"} \
      "$ROOT/load/load.js" > "$OUT/preaquecimento.txt" 2>&1 || true
    kubectl rollout status deployment "$DEPLOY" --timeout=180s
    kubectl get pods -l app="$DEPLOY" -o wide > "$OUT/preaquecimento-pods.txt" 2>&1 || true
    sleep 30
    ;;
  *) echo "configuração inválida: $CONFIG"; exit 1 ;;
esac

echo "== Coletando métricas em $OUT"
"$ROOT/scripts/collect.sh" "$OUT" 15 &
COLLECT_PID=$!
trap 'kill -TERM $COLLECT_PID 2>/dev/null' EXIT

date -Iseconds > "$OUT/inicio.txt"
echo "== Rodando o k6"
k6 run \
  -e APP="$APP" -e CAP="$CAP" ${PARAM:+-e PARAM="$PARAM"} ${SCALE:+-e SCALE="$SCALE"} \
  --out csv="$OUT/k6.csv" \
  --summary-export "$OUT/k6-resumo.json" \
  "$ROOT/load/load.js" | tee "$OUT/k6.txt"
date -Iseconds > "$OUT/fim.txt"

kill -TERM "$COLLECT_PID" 2>/dev/null || true
wait "$COLLECT_PID" 2>/dev/null || true
trap - EXIT

kubectl get pods -o wide > "$OUT/pods-final.txt"
kubectl get hpa,vpa -o yaml > "$OUT/politicas-final.yaml" 2>/dev/null || true
echo "== Terminou: $OUT"
