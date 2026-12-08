#!/usr/bin/env bash
# Ajusta o VPA para experimentos curtos. Rode uma vez, antes das execuções com VPA.
#  - recommender: mínimo de memória recomendada de 250 MB para 64 MB
#  - updater: pode trocar um pod com mais de 1 min de vida mesmo que o request
#    ainda esteja dentro da faixa recomendada (padrão: só depois de 12 h)
set -eu

C=/spec/template/spec/containers/0

adiciona_flag() { # deployment flag
  local dep="$1" flag="$2" nome="${2%%=*}"
  if kubectl -n kube-system get deployment "$dep" -o yaml | grep -q -- "$nome"; then
    echo "$dep já ajustado ($nome)"
    return
  fi
  # o container pode não ter o campo args ainda
  local args
  args=$(kubectl -n kube-system get deployment "$dep" -o jsonpath='{.spec.template.spec.containers[0].args}')
  local patch
  if [ -z "$args" ]; then
    patch="[{\"op\":\"add\",\"path\":\"$C/args\",\"value\":[\"$flag\"]}]"
  else
    patch="[{\"op\":\"add\",\"path\":\"$C/args/-\",\"value\":\"$flag\"}]"
  fi
  kubectl -n kube-system patch deployment "$dep" --type=json -p "$patch"
  kubectl -n kube-system rollout status deployment "$dep" --timeout=120s
}

adiciona_flag vpa-recommender --pod-recommendation-min-memory-mb=64
adiciona_flag vpa-updater --in-recommendation-bounds-eviction-lifetime-threshold=1m
