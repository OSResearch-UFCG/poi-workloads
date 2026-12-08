# Gráficos e tabelas dos experimentos.
# Uso: Rscript plots.R [pasta-results] [pasta-saida]
# Pacotes: ggplot2, dplyr, readr, scales
suppressPackageStartupMessages({
  library(ggplot2)
  library(dplyr)
  library(readr)
  library(scales)
})

args <- commandArgs(trailingOnly = TRUE)
res <- if (length(args) >= 1) args[1] else "results"
out <- if (length(args) >= 2) args[2] else "plots"

apps <- c(cpu = "cpu-bound", io = "io-bound", memory = "memory-bound")
nomes_app <- c(cpu = "CPU-bound", io = "IO-bound", memory = "Memory-bound")

configs <- c(
  baseline = "Sem política",
  h1       = "HPA 1 (CPU 70%)",
  h2       = "HPA 2 (CPU 40%)",
  v1       = "VPA 1 (Recreate)",
  v2       = "VPA 2 (InPlaceOrRecreate)"
)
cores <- c(
  "Sem política"              = "#555555",
  "HPA 1 (CPU 70%)"           = "#0072B2",
  "HPA 2 (CPU 40%)"           = "#009E73",
  "VPA 1 (Recreate)"          = "#D55E00",
  "VPA 2 (InPlaceOrRecreate)" = "#CC79A7"
)

etapas_nomes <- c(aquecimento = "Aquecimento", baixa = "Baixa", media = "Média",
                  alta = "Alta", descida = "Descida")

tema <- function() {
  theme_bw(base_size = 12) +
    theme(legend.position = "bottom", legend.title = element_blank(), panel.grid.minor = element_blank(),
          plot.title = element_text(face = "bold"))
}

# ---------- leitura ----------
parse_cpu <- function(x) {
  v <- suppressWarnings(as.numeric(sub("[a-zA-Z]+$", "", x)))
  u <- sub("^[0-9.]+", "", x)
  case_when(u == "m" ~ v, u == "n" ~ v / 1e6, u == "" ~ v * 1000, TRUE ~ NA_real_)
}

parse_mem <- function(x) { # resultado em MiB
  v <- suppressWarnings(as.numeric(sub("[a-zA-Z]+$", "", x)))
  u <- sub("^[0-9.]+", "", x)
  mult <- c(1 / 1024, 1, 1024, 1000 / 2^20, 1000 / 2^20, 1e6 / 2^20, 1e9 / 2^20)
  names(mult) <- c("Ki", "Mi", "Gi", "k", "K", "M", "G")
  fator <- ifelse(u == "", 1 / 2^20, unname(mult[u])) # sem sufixo = bytes
  v * fator
}

iso_epoch <- function(x) {
  x <- sub("([+-][0-9]{2}):([0-9]{2})$", "\\1\\2", x)
  as.numeric(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%S%z", tz = "UTC"))
}

naive_epoch <- function(x) {
  as.numeric(as.POSIXct(substr(x, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC"))
}

ler_csv <- function(f) {
  if (!file.exists(f)) return(NULL)
  d <- suppressWarnings(read_csv(f, show_col_types = FALSE, col_types = cols(.default = "c")))
  if (nrow(d) == 0) NULL else d
}

ler_k6 <- function(dir, t0_epoch) {
  f <- file.path(dir, "k6.csv")
  if (!file.exists(f)) return(NULL)
  d <- read_csv(f, show_col_types = FALSE,
                col_types = cols_only(metric_name = "c", timestamp = "d",
                                      metric_value = "d", scenario = "c", status = "c"))
  d <- d |> filter(metric_name %in% c("http_req_duration", "http_req_failed", "http_reqs"),
                   scenario %in% names(etapas_nomes))
  t0 <- if (is.na(t0_epoch)) min(d$timestamp) else t0_epoch
  d |> mutate(t = timestamp - t0,
              etapa = factor(etapas_nomes[scenario], levels = etapas_nomes))
}

ler_sar <- function(f, t0_naive) {
  if (!file.exists(f)) return(NULL)
  linhas <- strsplit(trimws(readLines(f)), "\\s+")
  linhas <- Filter(function(p) length(p) >= 3 && grepl("^[0-9]{2}:[0-9]{2}:[0-9]{2}$", p[1]), linhas)
  seg <- function(h) {
    p <- as.integer(strsplit(h, ":")[[1]]); p[1] * 3600 + p[2] * 60 + p[3]
  }
  ini <- t0_naive %% 86400
  linhas_cpu <- Filter(function(p) p[2] == "all", linhas)
  linhas_mem <- Filter(function(p) length(p) >= 5 && grepl("^[0-9]+$", p[2]), linhas)
  rel <- function(h) { t <- seg(h) - ini; ifelse(t < -3600, t + 86400, t) }
  cpu <- tibble(t = sapply(linhas_cpu, function(p) rel(p[1])),
                valor = sapply(linhas_cpu, function(p) 100 - as.numeric(p[length(p)])),
                metrica = "cpu")
  mem <- tibble(t = sapply(linhas_mem, function(p) rel(p[1])),
                valor = sapply(linhas_mem, function(p) as.numeric(p[5])),
                metrica = "mem")
  bind_rows(cpu, mem)
}

# ---------- camadas das etapas ----------
base_plot <- function(et, ymin = -Inf, ymax = Inf) {
  ggplot() +
    geom_rect(data = et |> filter(idx %% 2 == 0),
              aes(xmin = ini, xmax = fim, ymin = ymin, ymax = ymax),
              fill = "grey85", alpha = 0.6) +
    geom_text(data = et, aes(x = (ini + fim) / 2, y = ymax, label = etapa),
              vjust = 1.5, size = 3, colour = "grey30") +
    scale_colour_manual(values = cores) +
    scale_x_continuous(breaks = seq(0, 3600, 120)) +
    labs(x = "Tempo de teste (s)") +
    tema()
}

salvar <- function(p, pasta, nome, larg = 9, alt = 5) {
  dir.create(pasta, recursive = TRUE, showWarnings = FALSE)
  ggsave(file.path(pasta, paste0(nome, ".png")), p, width = larg, height = alt, dpi = 200)
}

# ---------- por aplicação ----------
for (app in names(apps)) {
  dep <- apps[[app]]
  saida <- file.path(out, app)
  k6 <- list(); pods <- list(); reps <- list(); sar <- list(); vpa <- list()

  for (cfg in names(configs)) {
    dir <- file.path(res, app, cfg)
    if (!file.exists(file.path(dir, "k6.csv"))) next
    nome <- configs[[cfg]]
    ini_f <- file.path(dir, "inicio.txt")
    ini <- if (file.exists(ini_f)) readLines(ini_f, n = 1) else NA
    t0_epoch <- if (is.na(ini)) NA_real_ else iso_epoch(ini)
    t0_naive <- if (is.na(ini)) NA_real_ else naive_epoch(ini)

    k <- ler_k6(dir, t0_epoch)
    k$config <- nome
    k6[[cfg]] <- k
    t0n <- if (is.na(t0_naive)) NA_real_ else t0_naive
    elapsed <- function(ts) naive_epoch(ts) - t0n

    p <- ler_csv(file.path(dir, "pods.csv"))
    if (!is.null(p) && !is.na(t0n)) {
      pods[[cfg]] <- p |>
        filter(startsWith(pod, dep)) |>
        mutate(t = elapsed(timestamp), cpu = parse_cpu(cpu), mem = parse_mem(memoria)) |>
        group_by(t) |>
        summarise(cpu = sum(cpu, na.rm = TRUE), mem = sum(mem, na.rm = TRUE), .groups = "drop") |>
        mutate(config = nome)
    }
    r <- ler_csv(file.path(dir, "replicas.csv"))
    if (!is.null(r) && !is.na(t0n)) {
      reps[[cfg]] <- r |>
        filter(deployment == dep) |>
        mutate(t = elapsed(timestamp), replicas = as.numeric(replicas)) |>
        select(t, replicas) |> mutate(config = nome)
    }
    if (!is.na(t0n)) {
      s <- ler_sar(file.path(dir, "sar.txt"), t0n)
      if (!is.null(s) && nrow(s) > 0) sar[[cfg]] <- mutate(s, config = nome)
    }
    v <- ler_csv(file.path(dir, "vpa.csv"))
    if (!is.null(v) && cfg %in% c("v1", "v2") && !is.na(t0n)) {
      vpa[[cfg]] <- v |>
        mutate(t = elapsed(timestamp), cpu = parse_cpu(cpu_recomendada),
               mem = parse_mem(memoria_recomendada)) |>
        select(t, cpu, mem) |> mutate(config = nome)
    }
  }

  if (length(k6) == 0) { message("sem dados para ", app); next }
  k6 <- bind_rows(k6)
  k6$config <- factor(k6$config, levels = configs)
  message("gerando gráficos de ", nomes_app[[app]])

  et <- k6 |>
    group_by(config, etapa) |> summarise(ini = min(t), fim = max(t), .groups = "drop") |>
    group_by(etapa) |> summarise(ini = median(ini), fim = median(fim), .groups = "drop") |>
    mutate(idx = as.integer(etapa)) |> arrange(idx)
  duracao <- max(et$fim)
  janela <- 15

  # tabela por etapa
  # tempos só das respostas com sucesso (requisições que falharam não têm tempo útil)
  dur <- k6 |> filter(metric_name == "http_req_duration", status == "200")
  fal <- k6 |> filter(metric_name == "http_req_failed")
  tab <- fal |>
    group_by(config, etapa) |>
    summarise(requisicoes = n(), falhas_pct = 100 * mean(metric_value), .groups = "drop") |>
    mutate(respostas_ok = round(requisicoes * (1 - falhas_pct / 100))) |>
    left_join(dur |> group_by(config, etapa) |>
                summarise(mediana_ms = median(metric_value),
                          p95_ms = quantile(metric_value, 0.95), .groups = "drop"),
              by = c("config", "etapa")) |>
    mutate(across(c(mediana_ms, p95_ms, falhas_pct), ~ round(.x, 1))) |>
    select(configuracao = config, etapa, requisicoes, respostas_ok, falhas_pct, mediana_ms, p95_ms) |>
    arrange(configuracao, etapa)
  dir.create(file.path(saida, "tabelas"), recursive = TRUE, showWarnings = FALSE)
  write_csv(tab, file.path(saida, "tabelas", "tabela-etapas.csv"))

  # tempo de resposta (mediana e p95 por janela)
  tr <- dur |>
    mutate(bin = floor(t / janela) * janela + janela / 2) |>
    group_by(config, bin) |>
    summarise(Mediana = median(metric_value), P95 = quantile(metric_value, 0.95),
              .groups = "drop")
  tr <- bind_rows(
    tr |> transmute(config, bin, estat = "Mediana", ms = Mediana),
    tr |> transmute(config, bin, estat = "Percentil 95", ms = P95)
  )
  p <- base_plot(et, ymin = min(tr$ms) * 0.8, ymax = max(tr$ms) * 1.2) +
    geom_line(data = tr, aes(bin, ms, colour = config), linewidth = 0.8) +
    scale_y_log10(labels = label_number(big.mark = ".", decimal.mark = ",")) +
    facet_wrap(~estat, ncol = 1) +
    labs(y = "Tempo de resposta (ms, escala log)",
         title = paste0("Tempo de resposta – ", nomes_app[[app]]),
         subtitle = paste0("Respostas com sucesso; mediana e percentil 95 a cada ", janela, " s"))
  salvar(p, file.path(saida, "tempo-resposta"), "tempo-resposta", alt = 6.5)

  # vazão (respostas 200 por segundo)
  vz <- k6 |>
    filter(metric_name == "http_reqs", status == "200") |>
    mutate(bin = floor(t / janela) * janela + janela / 2) |>
    count(config, bin) |>
    mutate(vazao = n / janela)
  p <- base_plot(et) +
    geom_line(data = vz, aes(bin, vazao, colour = config), linewidth = 0.8) +
    labs(y = "Respostas com sucesso (req/s)",
         title = paste0("Vazão – ", nomes_app[[app]]),
         subtitle = paste0("Média a cada ", janela, " s"))
  salvar(p, file.path(saida, "vazao"), "vazao")

  # falhas por etapa
  fl <- tab |> mutate(configuracao = factor(configuracao, levels = configs))
  p <- ggplot(fl, aes(etapa, falhas_pct, fill = configuracao)) +
    geom_col(position = position_dodge(width = 0.85), width = 0.8) +
    scale_fill_manual(values = cores) +
    labs(x = "Etapa da carga", y = "Requisições com falha (%)",
         title = paste0("Taxa de falhas – ", nomes_app[[app]])) +
    tema()
  salvar(p, file.path(saida, "falhas"), "falhas-por-etapa")

  # réplicas
  if (length(reps) > 0) {
    rp <- bind_rows(reps); rp$config <- factor(rp$config, levels = configs)
    p <- base_plot(et) +
      geom_step(data = rp |> filter(t <= duracao + 30),
                aes(t, replicas, colour = config), linewidth = 0.9) +
      scale_y_continuous(breaks = 0:10) +
      labs(y = "Réplicas", title = paste0("Número de réplicas – ", nomes_app[[app]]))
    salvar(p, file.path(saida, "replicas"), "replicas")
  }

  # CPU e memória dos pods
  if (length(pods) > 0) {
    pd <- bind_rows(pods); pd$config <- factor(pd$config, levels = configs)
    pd <- pd |> filter(t <= duracao + 30)
    p <- base_plot(et) +
      geom_line(data = pd, aes(t, cpu, colour = config), linewidth = 0.8) +
      labs(y = "CPU dos pods (milicores, soma)",
           title = paste0("Uso de CPU dos pods – ", nomes_app[[app]]))
    salvar(p, file.path(saida, "recursos"), "cpu-pods")
    p <- base_plot(et) +
      geom_line(data = pd, aes(t, mem, colour = config), linewidth = 0.8) +
      labs(y = "Memória dos pods (MiB, soma)",
           title = paste0("Uso de memória dos pods – ", nomes_app[[app]]))
    salvar(p, file.path(saida, "recursos"), "memoria-pods")
  }

  # CPU e memória da VM (sar)
  if (length(sar) > 0) {
    sr <- bind_rows(sar); sr$config <- factor(sr$config, levels = configs)
    sr <- sr |> filter(t >= 0, t <= duracao + 30) |>
      mutate(bin = floor(t / 5) * 5 + 2.5) |>
      group_by(config, metrica, bin) |> summarise(valor = mean(valor), .groups = "drop")
    p <- base_plot(et) +
      geom_line(data = sr |> filter(metrica == "cpu"), aes(bin, valor, colour = config), linewidth = 0.8) +
      scale_y_continuous(limits = c(0, 100)) +
      labs(y = "CPU da VM (%)", title = paste0("Uso de CPU da VM – ", nomes_app[[app]]),
           subtitle = "Média a cada 5 s (sar)")
    salvar(p, file.path(saida, "recursos"), "cpu-vm")
    p <- base_plot(et) +
      geom_line(data = sr |> filter(metrica == "mem"), aes(bin, valor, colour = config), linewidth = 0.8) +
      scale_y_continuous(limits = c(0, 100)) +
      labs(y = "Memória da VM (%)", title = paste0("Uso de memória da VM – ", nomes_app[[app]]),
           subtitle = "Média a cada 5 s (sar)")
    salvar(p, file.path(saida, "recursos"), "memoria-vm")
  }

  # recomendações do VPA
  if (length(vpa) > 0) {
    vp <- bind_rows(vpa); vp$config <- factor(vp$config, levels = configs)
    vp <- vp |> filter(t >= 0, t <= duracao + 30)
    p <- base_plot(et) +
      geom_step(data = vp |> filter(!is.na(cpu)), aes(t, cpu, colour = config), linewidth = 0.9) +
      scale_y_continuous(limits = c(0, NA)) +
      labs(y = "CPU recomendada (milicores)",
           title = paste0("Recomendação de CPU do VPA – ", nomes_app[[app]]))
    salvar(p, file.path(saida, "vpa"), "recomendacao-cpu")
    p <- base_plot(et) +
      geom_step(data = vp |> filter(!is.na(mem)), aes(t, mem, colour = config), linewidth = 0.9) +
      scale_y_continuous(limits = c(0, NA)) +
      labs(y = "Memória recomendada (MiB)",
           title = paste0("Recomendação de memória do VPA – ", nomes_app[[app]]))
    salvar(p, file.path(saida, "vpa"), "recomendacao-memoria")
  }
}
message("pronto: ", normalizePath(out))
