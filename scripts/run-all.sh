#!/usr/bin/env bash
# Roda as 15 execuções (3 apps x 5 configurações), uma de cada vez.
# Uso: ./run-all.sh        (dentro do tmux; leva cerca de 4 horas e meia). Ordem: cpu, io, memory.
# Pula as execuções que já têm fim.txt, então dá para rodar de novo para continuar.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CAPS="cpu:6.4 io:3.5 memory:1.4"
for item in $CAPS; do
  app="${item%%:*}"; cap="${item##*:}"
  for cfg in baseline h1 h2 v1 v2; do
    [ -f "results/$app/$cfg/fim.txt" ] && { echo "pulando $app / $cfg (já feito)"; continue; }
    echo "######## $app / $cfg  ($(date +%H:%M:%S))"
    ./scripts/run-experiment.sh "$app" "$cfg" "$cap" || echo "FALHOU: $app $cfg"
  done
done
echo "######## fim ($(date +%H:%M:%S))"
