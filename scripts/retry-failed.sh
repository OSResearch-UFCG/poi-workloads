#!/usr/bin/env bash
# Espera o run-all.sh terminar e repete (uma vez) as execuções que não fecharam.
# Uma execução fechou se tem fim.txt e um k6.csv com dados.
# Uso: ./retry-failed.sh        (em outra sessão do tmux)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

while pgrep -f scripts/run-all.sh >/dev/null; do sleep 30; done

CAPS="io:3.5 memory:1.4 cpu:6.4"
for item in $CAPS; do
  app="${item%%:*}"; cap="${item##*:}"
  for cfg in baseline h1 h2 v1 v2; do
    d="results/$app/$cfg"
    pre=ok; case "$cfg" in v1|v2) [ -f "$d/preaquecimento.txt" ] || pre=falta ;; esac
    if [ "$pre" = falta ] || [ ! -f "$d/fim.txt" ] || [ "$(wc -l < "$d/k6.csv" 2>/dev/null || echo 0)" -lt 1000 ]; then
      echo "######## repetindo $app / $cfg ($(date +%H:%M:%S))"
      ./scripts/run-experiment.sh "$app" "$cfg" "$cap" || echo "FALHOU DE NOVO: $app $cfg"
    fi
  done
done
echo "######## vigia terminou ($(date +%H:%M:%S))"
