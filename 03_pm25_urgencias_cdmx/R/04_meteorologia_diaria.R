# =============================================================================
# 04_meteorologia_diaria.R
# -----------------------------------------------------------------------------
# QUÉ HACE
#   1. Lee los archivos REDMET descargados por 03_descargar_aire.R (anuales
#      .csv.gz y, si existen, Excel AAAATMP.xls / AAAARH.xls).
#   2. Convierte temperatura (TMP) y humedad relativa (RH) horarias a promedio
#      diario por estación.
#   3. Reporta la cobertura por estación y año, y grafica.
#
# POR QUÉ
#   - Los archivos no vienen todos igual:
#       * 2012–2022: .gz real, fecha "dd/mm/aaaa hh:mm", horas 01:00–24:00.
#       * 2023–2024: en realidad son .zip (aunque digan .csv.gz), con comillas,
#         fecha "aaaa-mm-dd hh:mm:ss" y la hora 24 escrita como la medianoche del
#         día siguiente ("2023-01-02", sin hora).
#     El script detecta el formato solo. La hora 24 se asigna al día que termina
#     (igual que en RAMA, donde HORA va de 1 a 24). Tomar solo los primeros 10
#     caracteres de la fecha mandaría la medianoche de 2023–2024 al día siguiente.
#   - Un día-estación cuenta solo si tiene al menos 18 de 24 horas válidas (75%,
#     el criterio de suficiencia que usa la NOM-025 para promedios de 24 h).
#     Sin umbral, una estación que solo midió unas horas de la tarde sesgaría
#     la temperatura del día hacia arriba.
#   - Se excluyen CUT y VIF (fuera de la CDMX).
#   - RH > 100 (hay valores 101–102) se recorta a 100.
#
# SALIDAS
#   data/procesado/meteo_diaria_estacion.csv.gz   fecha, id_station, temp, humedad, n_horas (se sube)
#   output/diagnosticos/diag_cobertura_meteo_estacion_anio.csv
#   output/figuras/04a_cobertura_redmet.png
#   output/figuras/04b_temp_humedad_mensual.png
# =============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(ggplot2)
})

source(here::here("R", "config.R"))

dir_redmet <- DIR_REDMET
MIN_HORAS  <- 18
EXCLUIR    <- c("CUT", "VIF")

# -----------------------------------------------------------------------------
# 1. Lectores
# -----------------------------------------------------------------------------
# Formato largo anual (2012–2024): .gz o .zip
leer_anual <- function(f) {
  magia <- readBin(f, "raw", 2)
  con <- if (identical(magia, as.raw(c(0x50, 0x4b)))) {          # "PK" = zip
    unz(f, unzip(f, list = TRUE)$Name[1])
  } else gzfile(f)
  lin <- readLines(con, warn = FALSE, encoding = "latin1"); close(con)
  k <- grep('^"?date"?,"?id_station', lin)[1]
  d <- fread(text = lin[k:length(lin)], colClasses = "character")
  d <- d[id_parameter %in% c("TMP", "RH")]
  d[, value := suppressWarnings(as.numeric(value))]

  # Fecha y hora con la convención 1–24
  if (grepl("^\\d{2}/\\d{2}/\\d{4}", d$date[1])) {               # dd/mm/aaaa hh:mm
    d[, `:=`(fecha = as.Date(substr(date, 1, 10), "%d/%m/%Y"),
             hora  = as.integer(substr(date, 12, 13)))]
  } else {                                                       # aaaa-mm-dd [hh:mm:ss]
    d[, `:=`(fecha = as.Date(substr(date, 1, 10)),
             hora  = fifelse(nchar(date) >= 13, as.integer(substr(date, 12, 13)), 0L))]
  }
  d[hora == 0L, `:=`(fecha = fecha - 1L, hora = 24L)]            # medianoche = hora 24
  d[, .(fecha, hora, id_station, id_parameter, value)]
}

# Formato Excel ancho (como RAMA): FECHA, HORA, una columna por estación, -99 = NA
leer_excel <- function(f, parametro) {
  suppressPackageStartupMessages(library(readxl))
  d <- as.data.table(read_excel(f))
  setnames(d, 1:2, c("fecha", "hora"))
  d <- melt(d, id.vars = c("fecha", "hora"), variable.name = "id_station",
            value.name = "value", variable.factor = FALSE)
  d[, `:=`(fecha = as.Date(fecha), hora = as.integer(hora),
           value = fifelse(as.numeric(value) == -99, NA_real_, as.numeric(value)),
           id_parameter = parametro)]
  d[, .(fecha, hora, id_station, id_parameter, value)]
}

archivos_anuales <- list.files(dir_redmet, "^meteorologia_\\d{4}\\.csv\\.gz$", full.names = TRUE)
archivos_excel   <- list.files(dir_redmet, "^\\d{4}(TMP|RH)\\.xlsx?$", full.names = TRUE)

horaria <- rbindlist(c(
  lapply(archivos_anuales, function(f) { cat("Leyendo", basename(f), "\n"); leer_anual(f) }),
  lapply(archivos_excel,  function(f) { cat("Leyendo", basename(f), "\n")
    leer_excel(f, sub("^\\d{4}(TMP|RH)\\..*$", "\\1", basename(f))) })
))
horaria <- horaria[!id_station %in% EXCLUIR & !is.na(fecha)]
horaria[id_parameter == "RH" & value > 100, value := 100]

# Controles de calidad
stopifnot("Hay horas fuera de 1–24" = all(horaria$hora %in% 1:24))
dup <- horaria[, .N, by = .(fecha, hora, id_station, id_parameter)][N > 1, .N]
cat("Duplicados estación-hora:", dup, "\n")

# -----------------------------------------------------------------------------
# 2. Promedio diario por estación (mín. 18 horas válidas)
# -----------------------------------------------------------------------------
diaria <- horaria[, .(valor = mean(value, na.rm = TRUE), n_horas = sum(!is.na(value))),
                  by = .(fecha, id_station, id_parameter)]
diaria[n_horas < MIN_HORAS, valor := NA_real_]
meteo <- dcast(diaria, fecha + id_station ~ id_parameter, value.var = c("valor", "n_horas"))
setnames(meteo, c("valor_TMP", "valor_RH", "n_horas_TMP", "n_horas_RH"),
         c("temp", "humedad", "n_horas_temp", "n_horas_hum"), skip_absent = TRUE)
meteo <- meteo[fecha >= as.Date("2012-01-01")]
fwrite(meteo, file.path(DIR_PROC, "meteo_diaria_estacion.csv.gz"))
cat("Meteorología diaria:", format(min(meteo$fecha)), "a", format(max(meteo$fecha)), "\n")

# Cobertura por estación y año
cob <- meteo[, .(dias = .N, pct_temp = round(100 * mean(!is.na(temp)), 1),
                 pct_hum = round(100 * mean(!is.na(humedad)), 1)),
             by = .(id_station, anio = as.integer(format(fecha, "%Y")))]
fwrite(dcast(cob, id_station ~ anio, value.var = "pct_temp", fill = 0),
       file.path(DIR_DIAG, "diag_cobertura_meteo_estacion_anio.csv"))

resumen <- cob[, .(estaciones_con_datos = sum(pct_temp > 0),
                   estaciones_75pct = sum(pct_temp >= 75),
                   cobertura_media_temp = round(mean(pct_temp), 1),
                   cobertura_media_hum = round(mean(pct_hum), 1)), by = anio][order(anio)]
cat("\n=== COBERTURA DIARIA REDMET (días con >= ", MIN_HORAS, " h válidas) ===\n", sep = "")
print(resumen)

# -----------------------------------------------------------------------------
# 3. Gráficas
# -----------------------------------------------------------------------------
gA <- ggplot(cob, aes(factor(anio), reorder(id_station, -pct_temp), fill = pct_temp)) +
  geom_tile(colour = "white") +
  scale_fill_gradient(low = "grey95", high = "#1f4e79", limits = c(0, 100),
                      name = "% de días\nválidos") +
  labs(title = "Cobertura de temperatura en estaciones REDMET",
       subtitle = sprintf("Día válido: al menos %d de 24 horas con dato. CUT y VIF excluidas.", MIN_HORAS),
       x = NULL, y = NULL, caption = "Fuente: SIMAT, REDMET. Elaboración propia.") +
  theme_minimal(base_size = 10) + theme(panel.grid = element_blank())
ggsave(file.path(DIR_FIG, "04a_cobertura_redmet.png"), gA, width = 10, height = 7, dpi = 150)

men <- meteo[, .(`Temperatura media (°C)` = mean(temp, na.rm = TRUE),
                 `Humedad relativa media (%)` = mean(humedad, na.rm = TRUE)),
             by = .(mes = as.Date(format(fecha, "%Y-%m-01")))]
men <- melt(men, id.vars = "mes")
gB <- ggplot(men, aes(mes, value)) + geom_line(colour = "#1f4e79") +
  facet_wrap(~variable, ncol = 1, scales = "free_y") +
  scale_x_date(date_breaks = "1 year", date_labels = "%Y") +
  labs(title = "Temperatura y humedad en la CDMX (promedio mensual entre estaciones REDMET)",
       x = NULL, y = NULL, caption = "Fuente: SIMAT, REDMET. Elaboración propia.") +
  theme_minimal(base_size = 11) + theme(strip.text = element_text(face = "bold", hjust = 0))
ggsave(file.path(DIR_FIG, "04b_temp_humedad_mensual.png"), gB, width = 11, height = 5.5, dpi = 150)

cat("\nListo.\n")
