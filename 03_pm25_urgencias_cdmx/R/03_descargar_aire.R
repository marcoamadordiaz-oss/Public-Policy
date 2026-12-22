# =============================================================================
# 03_descargar_aire.R
# -----------------------------------------------------------------------------
# QUÉ HACE
#   Descarga del servidor de datos abiertos del SIMAT (Sistema de Monitoreo
#   Atmosférico de la CDMX):
#     A. RAMA  — PM2.5 horario por estación, un Excel por año (AAAAPM25.xls).
#     B. REDMET — meteorología horaria (TMP, RH, WSP, WDR), un archivo anual.
#     C. REDMET en Excel (AAAATMP.xls, AAAARH.xls) para los años que no tienen
#        archivo anual (2025 en adelante, cuando se publiquen).
#
# POR QUÉ
#   - Son las mismas redes que miden la calidad del aire y el clima con que se
#     construye la exposición de cada hospital (05_panel_hospital_dia.R).
#   - Se baja directo del servidor de datos abiertos, que suele responder aunque
#     el portal web esté en mantenimiento.
#
# NOTAS
#   - Los archivos anuales de 2023–2024 vienen como .zip aunque terminen en
#     .csv.gz; 04_meteorologia_diaria.R los lee bien así.
#   - Si una descarga falla, se puede bajar a mano desde
#     http://www.aire.cdmx.gob.mx (Bases de datos) y dejar el archivo en
#     data/raw/rama/ o data/raw/redmet/ con el mismo nombre.
# =============================================================================

source(here::here("R", "config.R"))
options(timeout = 600)

bajar <- function(url, destino, min_bytes = 5e4) {
  if (file.exists(destino) && file.size(destino) > min_bytes) return(TRUE)
  ok <- tryCatch({ download.file(url, destino, mode = "wb", quiet = TRUE); TRUE },
                 error = function(e) FALSE, warning = function(w) FALSE)
  if (ok && file.exists(destino) && file.size(destino) > min_bytes) return(TRUE)
  if (file.exists(destino)) file.remove(destino)
  FALSE
}

# Extrae de un .zip solo los archivos cuyo nombre coincide con 'patron'
extraer <- function(zipf, patron, dir_dest) {
  n <- unzip(zipf, list = TRUE)$Name
  n <- n[grepl(patron, basename(n))]
  if (length(n)) unzip(zipf, files = n, exdir = dir_dest, junkpaths = TRUE)
  basename(n)
}

anios_aire <- ANIO_INI_URG:ANIO_FIN_URG
estado <- data.frame(anio = anios_aire, rama = FALSE, redmet = FALSE)

for (i in seq_along(anios_aire)) {
  a  <- anios_aire[i]
  yy <- sprintf("%02d", a %% 100)

  # --- A. RAMA PM2.5 (Excel dentro de un .zip anual) -------------------------
  xls <- file.path(DIR_RAMA, sprintf("%dPM25.xls", a))
  if (file.exists(xls)) {
    estado$rama[i] <- TRUE
  } else {
    z <- file.path(tempdir(), sprintf("%sRAMA.zip", yy))
    if (bajar(sprintf("%s/excel/RAMA/%sRAMA.zip", URL_SIMAT, yy), z))
      estado$rama[i] <- length(extraer(z, "PM25\\.xlsx?$", DIR_RAMA)) > 0
  }

  # --- B. REDMET archivo anual largo (.csv.gz) -------------------------------
  gz <- file.path(DIR_REDMET, sprintf("meteorologia_%d.csv.gz", a))
  estado$redmet[i] <- bajar(sprintf("%s/anuales_horarios_gz/meteorolog%%C3%%ADa_%d.csv.gz",
                                    URL_SIMAT, a), gz, min_bytes = 1e5)

  # --- C. REDMET en Excel, solo si no hubo archivo anual ---------------------
  if (!estado$redmet[i]) {
    z <- file.path(tempdir(), sprintf("%sREDMET.zip", yy))
    if (bajar(sprintf("%s/excel/REDMET/%sREDMET.zip", URL_SIMAT, yy), z))
      estado$redmet[i] <- length(extraer(z, "(TMP|RH)\\.xlsx?$", DIR_REDMET)) > 0
  }
  cat(sprintf("%d  RAMA: %-5s  REDMET: %s\n", a, estado$rama[i], estado$redmet[i]))
}

print(estado)
cat("\nAños sin RAMA:  ", paste(estado$anio[!estado$rama], collapse = ", "),
    "\nAños sin REDMET:", paste(estado$anio[!estado$redmet], collapse = ", "), "\n")
