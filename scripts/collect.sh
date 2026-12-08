#!/usr/bin/env bash
# Coleta métricas durante um teste.
# Uso: ./collect.sh <pasta-de-saida> [intervalo-em-segundos]
# Para parar: Ctrl+C
set -u

OUT="${1:?uso: $0 <pasta-de-saida> [intervalo]}"
INTERVAL="${2:-15}"

mkdir -p "$OUT"

echo "timestamp,pod,cpu,memoria" > "$OUT/pods.csv"
echo "timestamp,deployment,replicas,prontas" > "$OUT/replicas.csv"
echo "timestamp,hpa,atuais,desejadas,min,max" > "$OUT/hpa.csv"
echo "timestamp,vpa,cpu_recomendada,memoria_recomendada" > "$OUT/vpa.csv"

# CPU e memória da VM, uma amostra por segundo
LC_ALL=C sar -u -r 1 > "$OUT/sar.txt" &
SAR_PID=$!
trap 'kill $SAR_PID 2>/dev/null; exit 0' INT TERM

while true; do
  TS=$(date +%Y-%m-%dT%H:%M:%S)

  kubectl top pods --no-headers 2>/dev/null \
    | awk -v ts="$TS" '{print ts "," $1 "," $2 "," $3}' >> "$OUT/pods.csv"

  kubectl get deployments --no-headers \
    -o custom-columns=N:.metadata.name,R:.status.replicas,P:.status.readyReplicas 2>/dev/null \
    | awk -v ts="$TS" '{print ts "," $1 "," $2 "," $3}' >> "$OUT/replicas.csv"

  kubectl get hpa --no-headers \
    -o custom-columns=N:.metadata.name,C:.status.currentReplicas,D:.status.desiredReplicas,MIN:.spec.minReplicas,MAX:.spec.maxReplicas 2>/dev/null \
    | awk -v ts="$TS" '{print ts "," $1 "," $2 "," $3 "," $4 "," $5}' >> "$OUT/hpa.csv"

  kubectl get vpa --no-headers \
    -o custom-columns=N:.metadata.name,C:.status.recommendation.containerRecommendations[0].target.cpu,M:.status.recommendation.containerRecommendations[0].target.memory 2>/dev/null \
    | awk -v ts="$TS" '{print ts "," $1 "," $2 "," $3}' >> "$OUT/vpa.csv"

  sleep "$INTERVAL"
done
