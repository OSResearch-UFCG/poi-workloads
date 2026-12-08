#!/usr/bin/env bash
# Mede quanto um pod aguenta sozinho.
# Uso: ./calibrate.sh <cpu|io|memory> [parametro] [amostras]
# Rode com os deployments em 1 réplica e sem HPA/VPA.
set -eu

APP="${1:?uso: $0 <cpu|io|memory> [parametro] [amostras]}"
SAMPLES="${3:-10}"
HOST="${HOST:-$(minikube ip)}"

case "$APP" in
  cpu)    PORT=30081; QUERY="n=${2:-50000}" ;;
  io)     PORT=30082; QUERY="mb=${2:-10}" ;;
  memory) PORT=30083; QUERY="mb=${2:-200}" ;;
  *) echo "app inválido: $APP"; exit 1 ;;
esac

URL="http://$HOST:$PORT/?$QUERY"
echo "URL: $URL"

for i in $(seq "$SAMPLES"); do
  curl -s -o /dev/null -w '%{time_total}\n' "$URL"
done | awk '{ s += $1; if ($1 > m) m = $1; printf "  %s\n", $1 }
  END { avg = s / NR; printf "média: %.3f s, máxima: %.3f s\nCAP (req/s de um pod): %.1f\n", avg, m, 1 / avg }'
