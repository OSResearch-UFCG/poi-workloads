# poi-workloads

```bash
git clone --recurse-submodules https://github.com/OSResearch-UFCG/poi-workloads.git
```

- `backends/cpu-bound`: [cpu-bound-backend](https://github.com/OSResearch-UFCG/cpu-bound-backend)
- `backends/io-bound`: [io-bound-backend](https://github.com/OSResearch-UFCG/io-bound-backend)
- `backends/memory-bound`: [memory-bound-backend](https://github.com/OSResearch-UFCG/memory-bound-backend)
- `infra`: [poi-infra-artifacts](https://github.com/OSResearch-UFCG/poi-infra-artifacts)

## Experimentos HPA/VPA (Atividade 5.2)

- `load/load.js`: carga k6 (constant-arrival-rate) como múltiplo da capacidade de um pod.
- `scripts/`: `calibrate.sh` mede a capacidade, `run-all.sh` roda as 15 configurações (baseline, H1, H2, V1, V2 por app), `retry-failed.sh` repete as incompletas. `vpa-recommender.sh` ajusta as flags do recommender e do updater.
- `analysis/plots.R`: gera os gráficos a partir de `results/` (`Rscript analysis/plots.R results plots`).
- `results/`: saídas de cada execução. `results-extra/`: CPU-bound com V1 sem pré-aquecimento (evidência).
