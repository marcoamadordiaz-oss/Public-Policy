# =============================================================================
# 05_panel_hospital_dia.R
# -----------------------------------------------------------------------------
# Construye el panel hospital-día 2012–2024 para el modelo Poisson.
#
# QUÉ HACE Y POR QUÉ (en orden)
#   1. PM2.5 diario por estación (RAMA). Promedio de 24 h con al menos 18 horas
#      válidas (75%, criterio de suficiencia de la NOM-025), el mismo criterio
#      que se aplica a la meteorología (04_).
#   2. Coordenadas de estaciones: catálogo oficial del SIMAT
#      (data/catalogos/estaciones_simat.csv). Estaciones sin coordenadas se
#      excluyen y se reportan.
#   3. Selección de hospitales:
#        PRINCIPAL  : hospitales con registro en >= 70% de los días de su
#                     periodo activo (de su primer a su último registro dentro de
#                     la ventana de análisis). Así entran todos los hospitales que
#                     reportan de forma regular, incluidos los que abrieron o
#                     cerraron a mitad del periodo, sin rellenar con ceros los
#                     años en que no existían.
#        BALANCEADO : (robustez) hospitales con >= 40% de días con registro en
#                     CADA año 2012–2019 y 2022–2024.
#      Para los subgrupos se pide además >= 5% de días con al menos una urgencia
#      del grupo (equivale a < 95% de días en cero); sin esto
#      entran hospitales pediátricos al modelo de mayores y viceversa.
#   4. Índice hospital-día con ceros, solo dentro del periodo activo de cada
#      hospital.
#   5. Exposición por hospital-día:
#      valor de la estación más cercana si tiene dato ese día; si no, IDW con las
#      3 estaciones más cercanas con dato (pesos 1/d²). Se aplica a PM2.5,
#      temperatura y humedad. La "más cercana" se recalcula entre estaciones que
#      existen en el periodo, porque la red pasó de 13 estaciones PM2.5 (2012) a 24.
#   6. MA5 = promedio de PM2.5 de t a t-4 (exige los 5 días); se escala por 10
#      para interpretar por cada 10 µg/m³.
#   7. Periodo COVID (mar-2020 a dic-2021) se marca; el modelo principal lo
#      excluye, la robustez lo incluye. Los rezagos de enero 2022 sí usan el PM2.5
#      de diciembre 2021 (la exposición existe aunque las urgencias no se usen).
#
# ENTRADAS
#   data/raw/rama/AAAAPM25.xls (2012–2024)                   (03_)
#   data/procesado/conteos_hospital_dia_2012_2026.csv.gz        (02_)
#   data/procesado/meteo_diaria_estacion.csv.gz                 (04_)
#   data/catalogos/clues_cdmx.csv, estaciones_simat.csv
# SALIDAS
#   data/intermedio/panel_hospital_dia_2012_2024.csv  (se regenera en segundos; no se sube)
#   output/diagnosticos/diag_seleccion_hospitales.csv
#   output/diagnosticos/diag_exposicion_por_anio.csv
#   output/figuras/05a_calidad_exposicion_por_anio.png
#   output/figuras/05b_seleccion_hospitales.png
# =============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(readxl)
  library(ggplot2)
})

source(here::here("R", "config.R"))

INI          <- FECHA_INI
FIN          <- FECHA_FIN
UMBRAL_DIAS  <- 70    # % de días con registro en el periodo activo (muestra principal)
UMBRAL_BAL   <- 40    # % mínimo en cada año (muestra balanceada)
UMBRAL_GRUPO <- 5     # % mínimo de días con >= 1 urgencia del subgrupo
MIN_HORAS    <- 18
N_IDW        <- 3

haversine <- function(lat1, lon1, lat2, lon2) {
  r <- pi / 180; R <- 6371
  dlat <- (lat2 - lat1) * r; dlon <- (lon2 - lon1) * r
  a <- sin(dlat / 2)^2 + cos(lat1 * r) * cos(lat2 * r) * sin(dlon / 2)^2
  2 * R * asin(pmin(1, sqrt(a)))
}

# -----------------------------------------------------------------------------
# 1. PM2.5 diario por estación (RAMA, horario -> 24 h)
# -----------------------------------------------------------------------------
leer_rama <- function(f) {
  d <- as.data.table(read_excel(f))
  setnames(d, 1:2, c("fecha", "hora"))
  d <- melt(d, id.vars = c("fecha", "hora"), variable.name = "id_station",
            value.name = "pm25", variable.factor = FALSE)
  d[, `:=`(fecha = as.Date(fecha), hora = as.integer(hora), pm25 = as.numeric(pm25))]
  d[pm25 < 0, pm25 := NA]                       # -99 = sin dato
  d
}
archivos_rama <- file.path(DIR_RAMA, sprintf("%dPM25.xls", year(INI):year(FIN)))
stopifnot("Falta algún archivo RAMA" = all(file.exists(archivos_rama)))
rama_h <- rbindlist(lapply(archivos_rama, leer_rama))
stopifnot("Horas RAMA fuera de 1–24" = all(rama_h$hora %in% 1:24))

pm_est <- rama_h[, .(pm25 = mean(pm25, na.rm = TRUE), n_horas = sum(!is.na(pm25))),
                 by = .(fecha, id_station)]
pm_est[n_horas < MIN_HORAS, pm25 := NA_real_]
pm_est <- pm_est[!is.na(pm25), .(fecha, id_station, valor = pm25)]
rm(rama_h); invisible(gc())

meteo <- fread(file.path(DIR_PROC, "meteo_diaria_estacion.csv.gz"))
meteo[, fecha := as.Date(fecha)]
tmp_est <- meteo[!is.na(temp),    .(fecha, id_station, valor = temp)]
hum_est <- meteo[!is.na(humedad), .(fecha, id_station, valor = humedad)]

# -----------------------------------------------------------------------------
# 2. Coordenadas de estaciones
# -----------------------------------------------------------------------------
# Catálogo oficial de estaciones del SIMAT (ver data/catalogos/LEEME.md)
coords_est <- fread(file.path(DIR_CAT, "estaciones_simat.csv"))[, .(id_station, lat, lon)]

for (nm in c("PM2.5", "Temperatura", "Humedad")) {
  est <- unique(switch(nm, "PM2.5" = pm_est, "Temperatura" = tmp_est, "Humedad" = hum_est)$id_station)
  falt <- setdiff(est, coords_est$id_station)
  if (length(falt)) cat(nm, "- estaciones sin coordenadas (se excluyen):", falt, "\n")
}

# -----------------------------------------------------------------------------
# 3. Selección de hospitales
# -----------------------------------------------------------------------------
cont <- fread(file.path(DIR_PROC, "conteos_hospital_dia_2012_2026.csv.gz"))
cont[, fecha := as.Date(fecha)]
cont <- cont[fecha >= INI & fecha <= FIN]

ventana <- data.table(fecha = seq(INI, FIN, by = "day"))
ventana[, covid := fecha >= COVID_INI & fecha <= COVID_FIN]
dias_validos <- ventana[covid == FALSE, fecha]

c_v <- cont[fecha %in% dias_validos]
sel <- c_v[, .(primer = min(fecha), ultimo = max(fecha), dias_reg = .N,
               dias_ninos = sum(n_ninos > 0), dias_mayores = sum(n_mayores > 0),
               urgencias = sum(n_total)), by = CLUES_std]
sel[, dias_activos := sapply(seq_len(.N), function(i)
  sum(dias_validos >= primer[i] & dias_validos <= ultimo[i]))]
sel[, `:=`(pct_activo  = 100 * dias_reg / dias_activos,
           pct_ninos   = 100 * dias_ninos / dias_activos,
           pct_mayores = 100 * dias_mayores / dias_activos)]

# Balanceado: >= 40% en cada año 2012–2019 y 2022–2024
anios_bal <- setdiff(year(INI):year(FIN), 2020:2021)
cob_anual <- c_v[year(fecha) %in% anios_bal, .(dias = .N), by = .(CLUES_std, anio = year(fecha))]
cob_anual[, pct := 100 * dias / fifelse(anio %% 4 == 0, 366, 365)]
bal <- cob_anual[pct >= UMBRAL_BAL, .(n_anios = .N), by = CLUES_std][n_anios == length(anios_bal), CLUES_std]

sel[, `:=`(m_principal  = pct_activo >= UMBRAL_DIAS,
           m_balanceado = CLUES_std %in% bal)]
sel[, `:=`(g_ninos   = pct_ninos   >= UMBRAL_GRUPO,
           g_mayores = pct_mayores >= UMBRAL_GRUPO)]
setorder(sel, -pct_activo)
fwrite(sel, file.path(DIR_DIAG, "diag_seleccion_hospitales.csv"))

cat("\n=== SELECCIÓN DE HOSPITALES (ventana 2012–2024 sin COVID) ===\n")
cat("Hospitales con algún registro:", nrow(sel), "\n")
for (m in c("m_principal", "m_balanceado")) {
  s <- sel[get(m) == TRUE]
  cat(sprintf("%-13s total: %2d hosp (%.1f%% de urgencias) | niños: %2d | mayores: %2d\n",
              m, nrow(s), 100 * sum(s$urgencias) / sum(sel$urgencias),
              s[g_ninos == TRUE, .N], s[g_mayores == TRUE, .N]))
}
cat("Entran a la principal pero no a la balanceada:",
    sel[m_principal & !m_balanceado, paste0(CLUES_std, " (", primer, "–", ultimo, ")")], sep = "\n  ")

hosp <- sel[m_principal | m_balanceado]

# -----------------------------------------------------------------------------
# 4. Índice hospital-día (periodo activo de cada hospital, incluye días COVID)
#    El periodo activo se mide con todos los días 2012–2024 para no cortar a un
#    hospital que reporta durante COVID; los días COVID se marcan aparte.
# -----------------------------------------------------------------------------
act_full <- cont[CLUES_std %in% hosp$CLUES_std, .(primer = min(fecha), ultimo = max(fecha)),
                 by = CLUES_std]
idx <- act_full[, .(fecha = seq(primer, ultimo, by = "day")), by = CLUES_std]

# -----------------------------------------------------------------------------
# 5. Exposición: estación más cercana con dato; si no tiene, IDW de 3 vecinas
#    Se calcula para TODOS los días 2012–2024 (necesario para los rezagos).
# -----------------------------------------------------------------------------
coord_h <- fread(file.path(DIR_CAT, "clues_cdmx.csv"), colClasses = "character", encoding = "UTF-8")
coord_h <- unique(coord_h[CLUES %in% hosp$CLUES_std,
                          .(CLUES_std = CLUES, lat_h = as.numeric(LATITUD), lon_h = as.numeric(LONGITUD))],
                  by = "CLUES_std")
stopifnot("Hospitales sin coordenadas" = all(hosp$CLUES_std %in% coord_h$CLUES_std))

exposicion <- function(est_dia, nombre) {
  est_dia <- est_dia[id_station %in% coords_est$id_station]
  # distancias hospital-estación
  d <- CJ(CLUES_std = coord_h$CLUES_std, id_station = unique(est_dia$id_station))
  d <- coord_h[d, on = "CLUES_std"][coords_est, on = "id_station", nomatch = 0]
  d[, dist := haversine(lat_h, lon_h, lat, lon)]
  # Estación asignada = la más cercana entre las que operan ese año
  est_anio <- unique(est_dia[, .(id_station, anio = year(fecha))])
  asign <- d[est_anio, on = "id_station", allow.cartesian = TRUE][
    order(dist), .SD[1], by = .(CLUES_std, anio)][, .(CLUES_std, anio, est_asignada = id_station)]
  # Vecinas con dato cada día, ordenadas por distancia
  x <- est_dia[d[, .(CLUES_std, id_station, dist)], on = "id_station", allow.cartesian = TRUE]
  setorder(x, CLUES_std, fecha, dist)
  x[, rango := seq_len(.N), by = .(CLUES_std, fecha)]
  x[, anio := year(fecha)]
  x <- asign[x, on = .(CLUES_std, anio)]
  res <- x[, {
    i <- which(id_station == est_asignada[1])
    if (length(i)) list(v = valor[i], fuente = "estacion", dist_km = dist[i], n_est = 1L)
    else { k <- rango <= N_IDW
           list(v = sum(valor[k] / dist[k]^2) / sum(1 / dist[k]^2), fuente = "idw",
                dist_km = mean(dist[k]), n_est = sum(k)) }
  }, by = .(CLUES_std, fecha)]
  setnames(res, c("v", "fuente", "dist_km", "n_est"),
           paste0(c("", "fuente_", "dist_km_", "n_est_"), nombre))
  res
}
cat("\nCalculando exposición (PM2.5, temperatura, humedad)...\n")
e_pm  <- exposicion(pm_est,  "pm25")
e_tmp <- exposicion(tmp_est, "temp")
e_hum <- exposicion(hum_est, "humedad")

expo <- CJ(CLUES_std = hosp$CLUES_std, fecha = seq(INI, FIN, by = "day"))
expo <- e_pm[expo, on = .(CLUES_std, fecha)]
expo <- e_tmp[expo, on = .(CLUES_std, fecha)]
expo <- e_hum[expo, on = .(CLUES_std, fecha)]
setorder(expo, CLUES_std, fecha)

# -----------------------------------------------------------------------------
# 6. MA5 de PM2.5 (t, t-1, ..., t-4), escalado por 10 µg/m³
# -----------------------------------------------------------------------------
expo[, pm25_ma5 := frollmean(pm25, 5, align = "right"), by = CLUES_std]   # NA si falta alguno
expo[, pm25_ma5_10 := pm25_ma5 / 10]

# -----------------------------------------------------------------------------
# 7. Panel final
# -----------------------------------------------------------------------------
panel <- cont[idx, on = .(CLUES_std, fecha)]
for (v in c("n_total", "n_ninos", "n_mayores", "n_edad_desc")) panel[is.na(get(v)), (v) := 0L]
panel <- expo[panel, on = .(CLUES_std, fecha)]
panel <- ventana[panel, on = "fecha"]
panel <- hosp[, .(CLUES_std, m_principal, m_balanceado, g_ninos, g_mayores)][panel, on = "CLUES_std"]
panel[, `:=`(anio = year(fecha), mes = month(fecha),
             anio_mes = format(fecha, "%Y-%m"),
             dia_semana = as.integer(format(fecha, "%u")))]   # 1 = lunes
stopifnot("Duplicados hospital-día en el panel" = !anyDuplicated(panel, by = c("CLUES_std", "fecha")))
stopifnot("Se perdieron urgencias al construir el panel" =
            panel[, sum(n_total)] == cont[CLUES_std %in% hosp$CLUES_std, sum(n_total)])

setcolorder(panel, c("CLUES_std", "fecha", "anio", "mes", "anio_mes", "dia_semana", "covid",
                     "n_total", "n_ninos", "n_mayores", "n_edad_desc",
                     "pm25", "pm25_ma5", "pm25_ma5_10", "temp", "humedad"))
fwrite(panel, file.path(DIR_INT, "panel_hospital_dia_2012_2024.csv"))

pp <- panel[m_principal == TRUE & covid == FALSE]
cat("\n=== PANEL PRINCIPAL (sin COVID) ===\n")
cat("Hospital-días:", format(nrow(pp), big.mark = ","), "| hospitales:", uniqueN(pp$CLUES_std), "\n")
cat("Cobertura MA5:", round(100 * mean(!is.na(pp$pm25_ma5)), 1), "% | temperatura:",
    round(100 * mean(!is.na(pp$temp)), 1), "% | humedad:", round(100 * mean(!is.na(pp$humedad)), 1), "%\n")
cat("Muestra estimable (MA5 + clima):",
    format(pp[!is.na(pm25_ma5) & !is.na(temp) & !is.na(humedad), .N], big.mark = ","), "\n")

# -----------------------------------------------------------------------------
# 8. Diagnóstico de la exposición por año y gráficas
# -----------------------------------------------------------------------------
diag_e <- expo[CLUES_std %in% sel[m_principal == TRUE, CLUES_std], .(
  estaciones_pm25    = NA_real_,
  pm25_media         = round(mean(pm25, na.rm = TRUE), 1),
  pct_dias_pm25      = round(100 * mean(!is.na(pm25)), 1),
  pct_idw_pm25       = round(100 * mean(fuente_pm25 == "idw", na.rm = TRUE), 1),
  dist_media_pm25_km = round(mean(dist_km_pm25, na.rm = TRUE), 1),
  pct_idw_temp       = round(100 * mean(fuente_temp == "idw", na.rm = TRUE), 1),
  pct_dias_temp      = round(100 * mean(!is.na(temp)), 1)
), by = .(anio = year(fecha))]
diag_e[pm_est[, .(n = uniqueN(id_station)), by = .(anio = year(fecha))], on = "anio",
       estaciones_pm25 := i.n]
fwrite(diag_e, file.path(DIR_DIAG, "diag_exposicion_por_anio.csv"))
cat("\n=== CALIDAD DE LA EXPOSICIÓN (hospitales de la muestra principal) ===\n"); print(diag_e)

dl <- melt(diag_e, id.vars = "anio",
           measure.vars = c("estaciones_pm25", "pct_idw_pm25", "dist_media_pm25_km", "pm25_media"))
dl[, variable := factor(variable, levels = c("estaciones_pm25", "pct_idw_pm25", "dist_media_pm25_km", "pm25_media"),
       labels = c("Estaciones RAMA con PM2.5", "% de hospital-días imputados por IDW",
                  "Distancia media a la(s) estación(es) usada(s), km", "PM2.5 promedio asignado, µg/m³"))]
gA <- ggplot(dl, aes(anio, value)) +
  annotate("rect", xmin = 2019.5, xmax = 2021.5, ymin = -Inf, ymax = Inf, alpha = 0.12, fill = "firebrick") +
  geom_line(colour = "#1f4e79") + geom_point(colour = "#1f4e79", size = 1.8) +
  facet_wrap(~variable, scales = "free_y", ncol = 2) +
  scale_x_continuous(breaks = 2012:2024) +
  labs(title = "Calidad de la exposición a PM2.5 asignada a los hospitales, 2012–2024",
       subtitle = "Regla: estación más cercana si tiene dato; si no, IDW con 3 estaciones. Sombreado: años COVID.",
       x = NULL, y = NULL, caption = "Fuente: SIMAT, RAMA. Elaboración propia.") +
  theme_minimal(base_size = 11) +
  theme(strip.text = element_text(face = "bold", hjust = 0), axis.text.x = element_text(angle = 45, hjust = 1))
ggsave(file.path(DIR_FIG, "05a_calidad_exposicion_por_anio.png"), gA, width = 11, height = 7, dpi = 150)

sl <- copy(sel)[, muestra := fifelse(m_principal & m_balanceado, "Principal y balanceada",
                              fifelse(m_principal, "Solo principal",
                              fifelse(m_balanceado, "Solo balanceada", "Excluido")))]
gB <- ggplot(sl, aes(reorder(CLUES_std, pct_activo), pct_activo, fill = muestra)) +
  geom_col() + geom_hline(yintercept = UMBRAL_DIAS, linetype = "dashed") + coord_flip() +
  scale_fill_manual(values = c("Principal y balanceada" = "#1f4e79", "Solo principal" = "#6a9fd4",
                               "Solo balanceada" = "#e0a030", "Excluido" = "grey80")) +
  labs(title = "Selección de hospitales",
       subtitle = sprintf("%% de días con registro dentro del periodo activo de cada hospital (línea: %d%%)", UMBRAL_DIAS),
       x = NULL, y = "% de días con al menos una urgencia respiratoria", fill = NULL) +
  theme_minimal(base_size = 10) + theme(axis.text.y = element_text(size = 6), legend.position = "bottom")
ggsave(file.path(DIR_FIG, "05b_seleccion_hospitales.png"), gB, width = 8, height = 9, dpi = 150)

cat("\nListo. Panel en:", file.path(DIR_INT, "panel_hospital_dia_2012_2024.csv"), "\n")
