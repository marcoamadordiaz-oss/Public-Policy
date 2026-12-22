# =============================================================================
# 01_urgencias_extraer_armonizar.R
# -----------------------------------------------------------------------------
# QUÉ HACE
#   1. Lee cada base nacional de urgencias de la DGIS (2012–2026) EN BLOQUES de
#      1 millón de filas y se queda solo con:
#        - hospitales de la CDMX (CLUES que empieza con "DF"), y
#        - diagnóstico principal respiratorio (AFECPRIN que empieza con "J").
#   2. Armoniza nombres, tipos y formatos a una sola estructura.
#   3. Asigna una clave de hospital estable en el tiempo (CLUES_std): las
#      unidades DFSSA que pasaron a IMSS-Bienestar (DFIMB) se unen con su clave
#      nueva usando el catálogo CLUES (mismo nombre y mismas coordenadas).
#   4. Guarda los registros filtrados (data/intermedio/, NO se suben) y
#      diagnósticos agregados (output/diagnosticos/).
#
# POR QUÉ ASÍ
#   - Los archivos pesan 0.5–1.8 GB; leerlos completos puede agotar la RAM.
#     En bloques, la memoria usada es constante (~1 bloque a la vez).
#   - Los formatos cambian entre años (ver 00_diagnostico_formatos_urgencias.R):
#       a) 2012–2014: separador ";" y SIN encabezado. Su orden de columnas
#          coincide con el de 2015 (verificado: V16 = AFECPRIN, V20 =
#          FECHAINGRESO, V22 = MES_ESTADISTICO), así que se usan esos nombres.
#       b) Separadores ";", "," o "|": se detectan en la primera línea.
#       c) Nombres que cambian: FECHAALTA/fechaalta, TIPOURGEN (2018),
#          MINTAREATE (2018), TIEMPO_ESTANCIA (2021), HORA_INGRESO (2021).
#       d) Formatos de fecha: "2012-10-25 00:00:00", "2016-11-24 00:00:00.000",
#          "2019-06-27". Se toman los primeros 10 caracteres.
#   - Todo se lee como texto para no perder ceros a la izquierda ("09", "002").
#   - NO se recodifica la edad aquí: CVEEDAD cambia de catálogo en 2020. Este
#     script tabula EDAD por CVEEDAD y año; la regla se aplica en 02_.
#
# ENTRADAS  data/raw/urgencias/URGENCIAS_<año>.(csv|txt)   (ver data/raw/LEEME.md)
#           data/catalogos/clues_cdmx.csv
# SALIDAS   data/intermedio/URG_RESP_CDMX_2012_2026.csv     (registros, no se sube)
#           output/diagnosticos/diag_*.csv
#           output/figuras/01_serie_mensual_urgencias_resp.png
#
# TIEMPO ESTIMADO: 2–5 min por archivo grande (≈ 40–60 min en total).
# =============================================================================

suppressPackageStartupMessages({
  library(readr)
  library(data.table)
  library(ggplot2)
})
source(here::here("R", "config.R"))

dir_urg <- DIR_URG_RAW

TAM_BLOQUE <- 1e6   # filas por bloque; bájalo a 5e5 si la RAM es < 8 GB

# -----------------------------------------------------------------------------
# 1. Especificación de cada archivo (detectada automáticamente)
# -----------------------------------------------------------------------------
nombres_2015 <- c("ID","CLUES","FOLIO","FECHAALTA","EDAD","CVEEDAD","SEXO",
                  "ENTRESIDENCIA","MUNRESIDENCIA","DERHAB","TIPOURGENCIA","MOTATE",
                  "TIPOCAMA","ENVIADOA","MP","AFECPRIN","IRA","PLANEDA","SOBRESEDA",
                  "FECHAINGRESO","HORASESTANCIA","MES_ESTADISTICO","HORAINIATE",
                  "MININIATE","HORATERATE","MINTERATE")

# Archivos disponibles: URGENCIAS_<año>.<ext>, un año por archivo
archivos <- list.files(dir_urg, pattern = "^URGENCIAS_\\d{4}\\.(csv|CSV|txt|TXT)$")
anios    <- as.integer(sub("^URGENCIAS_(\\d{4})\\..*$", "\\1", archivos))
stopifnot("No hay archivos de urgencias en data/raw/urgencias" = length(archivos) > 0)
faltan <- setdiff(ANIO_INI_URG:ANIO_FIN_URG, anios)
if (length(faltan)) warning("Faltan años de urgencias: ", paste(faltan, collapse = ", "))

# Separador y encabezado se detectan en la primera línea de cada archivo
detectar_formato <- function(f) {
  con <- file(f, "r"); l1 <- readLines(con, n = 1, warn = FALSE); close(con)
  seps <- c(";", ",", "|", "\t")
  n <- sapply(seps, function(x) lengths(regmatches(l1, gregexpr(x, l1, fixed = TRUE))))
  list(sep = seps[which.max(n)], header = grepl("CLUES", l1, ignore.case = TRUE))
}
specs <- lapply(seq_along(archivos), function(i) {
  fmt <- detectar_formato(file.path(dir_urg, archivos[i]))
  list(archivo = archivos[i], anio = anios[i], sep = fmt$sep, header = fmt$header)
})
specs <- specs[order(anios)]
for (sp in specs) cat(sprintf("%-22s sep = '%s'  encabezado = %s\n", sp$archivo, sp$sep, sp$header))

# Estructura final (+ anio_archivo, fecha_corte). "anio" se guarda en disco como "año".
cols_finales <- c("ID","CLUES","fechaalta","EDAD","CVEEDAD","SEXO","ENTRESIDENCIA",
                  "MUNRESIDENCIA","DERHAB","TIPOURGENCIA","MOTATE","TIPOCAMA",
                  "ENVIADOA","MP","AFECPRIN","IRA","PLANEDA","SOBRESEDA",
                  "fechaingreso","HORASESTANCIA","MES_ESTADISTICO","hora_ingreso",
                  "hora_alta","anio","TIEMPO_ESTANCIA","CLUES_std",
                  "anio_archivo","fecha_corte")

cols_enteras <- c("EDAD","CVEEDAD","SEXO","ENTRESIDENCIA","MUNRESIDENCIA",
                  "TIPOURGENCIA","MOTATE","TIPOCAMA","ENVIADOA","MP","IRA",
                  "MES_ESTADISTICO")

# -----------------------------------------------------------------------------
# 2. Clave de hospital estable: CLUES -> CLUES_std
#    Con la transición a IMSS-Bienestar, muchas unidades de la Secretaría de
#    Salud de la CDMX (DFSSA) recibieron una clave nueva (DFIMB). El catálogo
#    CLUES conserva ambas; se emparejan las que tienen el mismo nombre, el mismo
#    municipio y coordenadas a menos de 500 m (algunas difieren por metros).
#    Los hospitales federales (p. ej. Hospital General de México, INER)
#    conservan su clave DFSSA.
# -----------------------------------------------------------------------------
cat_clues <- fread(file.path(DIR_CAT, "clues_cdmx.csv"), colClasses = "character", encoding = "UTF-8")
llave <- c("NOMBRE DE LA UNIDAD", "CLAVE DEL MUNICIPIO")
equiv_clues <- merge(cat_clues[startsWith(CLUES, "DFSSA")], cat_clues[startsWith(CLUES, "DFIMB")],
                     by = llave, suffixes = c("", "_std"))
equiv_clues[, dist_m := 111320 * sqrt((as.numeric(LATITUD) - as.numeric(LATITUD_std))^2 +
                                      ((as.numeric(LONGITUD) - as.numeric(LONGITUD_std)) *
                                         cos(as.numeric(LATITUD) * pi / 180))^2)]
equiv_clues <- equiv_clues[is.na(dist_m) | dist_m <= 500, .(CLUES, CLUES_std)]
stopifnot("Equivalencia CLUES no es uno a uno" =
            !anyDuplicated(equiv_clues$CLUES) && !anyDuplicated(equiv_clues$CLUES_std))
cat("Equivalencias DFSSA -> DFIMB en el catálogo:", nrow(equiv_clues), "\n")
fwrite(equiv_clues, file.path(DIR_CAT, "equivalencia_clues.csv"))

# -----------------------------------------------------------------------------
# 3. Funciones auxiliares
# -----------------------------------------------------------------------------
limpiar <- function(x) { x <- trimws(x); x[x %in% c("", "NULL", "NA")] <- NA; x }
a_fecha <- function(x) as.Date(substr(limpiar(x), 1, 10))
hhmm    <- function(h, m) {
  h <- limpiar(h); m <- limpiar(m)
  ifelse(is.na(h) | is.na(m), NA_character_,
         sprintf("%02d:%02d", suppressWarnings(as.integer(h)),
                              suppressWarnings(as.integer(m))))
}

armonizar <- function(dt, anio_archivo) {
  setDT(dt)
  setnames(dt, toupper(names(dt)))
  # nombres que cambian entre años
  ren <- c(TIPOURGEN = "TIPOURGENCIA", MINTAREATE = "MINTERATE")
  for (v in names(ren)) if (v %in% names(dt)) setnames(dt, v, ren[[v]])

  out <- data.table(
    ID            = limpiar(dt$ID),
    CLUES         = toupper(limpiar(dt$CLUES)),
    fechaalta     = a_fecha(dt$FECHAALTA),
    fechaingreso  = a_fecha(dt$FECHAINGRESO),
    AFECPRIN      = toupper(limpiar(dt$AFECPRIN)),
    DERHAB        = limpiar(dt$DERHAB),
    PLANEDA       = limpiar(dt$PLANEDA),
    SOBRESEDA     = limpiar(dt$SOBRESEDA)
  )
  for (v in cols_enteras)
    out[, (v) := if (v %in% names(dt)) suppressWarnings(as.integer(limpiar(dt[[v]])))
                 else NA_integer_]

  # Estancia y horas: cada periodo las reporta distinto
  out[, HORASESTANCIA   := if ("HORASESTANCIA" %in% names(dt)) limpiar(dt$HORASESTANCIA) else NA_character_]
  out[, TIEMPO_ESTANCIA := if ("TIEMPO_ESTANCIA" %in% names(dt)) limpiar(dt$TIEMPO_ESTANCIA) else NA_character_]
  if ("HORA_INGRESO" %in% names(dt)) {          # 2020, 2021, 2025, 2026
    out[, hora_ingreso := limpiar(dt$HORA_INGRESO)]
    out[, hora_alta    := limpiar(dt$HORA_ALTA)]
  } else {                                       # 2012–2019: inicio/fin de atención
    out[, hora_ingreso := hhmm(dt$HORAINIATE, dt$MININIATE)]
    out[, hora_alta    := hhmm(dt$HORATERATE, dt$MINTERATE)]
  }
  out[, fecha_corte  := if ("FECHA_CORTE" %in% names(dt)) a_fecha(dt$FECHA_CORTE) else as.Date(NA)]
  out[, anio         := as.integer(format(fechaalta, "%Y"))]
  out[, anio_archivo := as.integer(anio_archivo)]

  # CLUES_std: clave IMSS-Bienestar si la unidad cambió; si no, la misma
  out[equiv_clues, on = "CLUES", CLUES_std := i.CLUES_std]
  out[is.na(CLUES_std), CLUES_std := CLUES]
  out[, ..cols_finales]
}

# -----------------------------------------------------------------------------
# 4. Lectura por bloques con filtro CDMX + J
# -----------------------------------------------------------------------------
procesar_archivo <- function(sp) {
  f <- file.path(dir_urg, sp$archivo)
  cat("\n>>", sp$archivo, format(Sys.time(), "%H:%M:%S"), "\n")

  acc <- new.env()
  acc$n_leidas <- 0; acc$n_df <- 0; acc$n_j_nacional <- 0
  acc$partes <- list(); acc$prefijos <- list(); acc$u07 <- list(); acc$cve <- list()

  cb <- function(x, pos) {
    setDT(x)
    if (!sp$header) setnames(x, nombres_2015[seq_len(ncol(x))])
    setnames(x, toupper(names(x)))
    clues <- toupper(trimws(x$CLUES))
    diag  <- toupper(trimws(x$AFECPRIN))
    es_df <- startsWith(clues, "DF")
    es_j  <- startsWith(diag, "J") & !is.na(diag)

    acc$n_leidas     <- acc$n_leidas + nrow(x)
    acc$n_df         <- acc$n_df + sum(es_df, na.rm = TRUE)
    acc$n_j_nacional <- acc$n_j_nacional + sum(es_j)
    acc$prefijos[[length(acc$prefijos) + 1]] <- data.table(pref = substr(clues[es_j], 1, 2))[, .N, by = pref]

    # COVID (U07.1 / U07.2) en hospitales CDMX: no entran como "J"
    u07 <- es_df & startsWith(diag, "U07") & !is.na(diag)
    if (any(u07))
      acc$u07[[length(acc$u07) + 1]] <-
        data.table(mes = substr(trimws(x$FECHAALTA[u07]), 1, 7))[, .N, by = mes]

    # Códigos de edad (todos los registros CDMX, no solo J) para fijar el catálogo
    if (any(es_df, na.rm = TRUE)) {
      e  <- suppressWarnings(as.integer(trimws(x$EDAD[es_df %in% TRUE])))
      ce <- suppressWarnings(as.integer(trimws(x$CVEEDAD[es_df %in% TRUE])))
      acc$cve[[length(acc$cve) + 1]] <- data.table(CVEEDAD = ce, EDAD = e)[
        , .(n = .N, edad_min = min(EDAD, na.rm = TRUE), edad_max = max(EDAD, na.rm = TRUE),
            n_999 = sum(EDAD == 999, na.rm = TRUE)), by = CVEEDAD]
    }

    keep <- es_df & es_j
    if (any(keep, na.rm = TRUE))
      acc$partes[[length(acc$partes) + 1]] <- x[keep %in% TRUE]
  }

  t0 <- Sys.time()
  read_delim_chunked(
    f, callback = SideEffectChunkCallback$new(cb), delim = sp$sep,
    chunk_size = TAM_BLOQUE, col_names = sp$header,
    col_types = cols(.default = col_character()), quote = "\"",
    trim_ws = TRUE, na = character(), progress = FALSE,
    locale = locale(encoding = "UTF-8"))

  crudo <- rbindlist(acc$partes, fill = TRUE)
  res   <- if (nrow(crudo)) armonizar(crudo, sp$anio) else NULL

  cat("   filas leídas:", format(acc$n_leidas, big.mark = ","),
      "| CDMX:", format(acc$n_df, big.mark = ","),
      "| CDMX respiratorias:", format(if (is.null(res)) 0 else nrow(res), big.mark = ","),
      "|", round(difftime(Sys.time(), t0, units = "mins"), 1), "min\n")

  agrega <- function(l, by) if (length(l)) rbindlist(l)[, lapply(.SD, sum), by = by] else NULL
  cve <- if (length(acc$cve)) rbindlist(acc$cve)[, .(n = sum(n), edad_min = min(edad_min),
                                                     edad_max = max(edad_max), n_999 = sum(n_999)),
                                                 by = CVEEDAD] else NULL
  list(
    datos    = res,
    conteo   = data.table(archivo = sp$archivo, anio_archivo = sp$anio,
                          filas_leidas = acc$n_leidas, filas_cdmx = acc$n_df,
                          filas_j_nacional = acc$n_j_nacional,
                          filas_cdmx_resp = if (is.null(res)) 0L else nrow(res),
                          fecha_min = if (is.null(res)) NA else min(res$fechaalta, na.rm = TRUE),
                          fecha_max = if (is.null(res)) NA else max(res$fechaalta, na.rm = TRUE),
                          pct_fecha_otro_anio = if (is.null(res)) NA else
                            round(100 * mean(res$anio != sp$anio, na.rm = TRUE), 2),
                          fecha_corte = if (is.null(res) || all(is.na(res$fecha_corte))) as.Date(NA)
                                        else max(res$fecha_corte, na.rm = TRUE)),
    prefijos = { p <- agrega(acc$prefijos, "pref"); if (!is.null(p)) p[, anio_archivo := sp$anio]; p },
    u07      = { u <- agrega(acc$u07, "mes");       if (!is.null(u)) u[, anio_archivo := sp$anio]; u },
    cve      = { if (!is.null(cve)) cve[, anio_archivo := sp$anio]; cve }
  )
}

resultados <- lapply(specs, procesar_archivo)

# -----------------------------------------------------------------------------
# 5. Combinar y guardar
# -----------------------------------------------------------------------------
urg <- rbindlist(lapply(resultados, `[[`, "datos"), use.names = TRUE, fill = TRUE)
setorder(urg, fechaalta, CLUES_std)

# Duplicados exactos que podrían venir de traslapes entre archivos
n_dup <- sum(duplicated(urg[, !c("anio_archivo")]))
cat("\nDuplicados exactos entre archivos:", n_dup, "\n")

# Registros individuales: se quedan en data/intermedio/ (no se suben)
fwrite(setnames(copy(urg), "anio", "a\u00f1o"),
       file.path(DIR_INT, "URG_RESP_CDMX_2012_2026.csv"))

conteos <- rbindlist(lapply(resultados, `[[`, "conteo"), fill = TRUE)
fwrite(conteos, file.path(DIR_DIAG, "diag_conteos_por_archivo.csv"))
# Diagnósticos agregados (se ordenan solo si hay filas)
juntar <- function(campo, orden) {
  d <- rbindlist(lapply(resultados, `[[`, campo), fill = TRUE)
  if (nrow(d)) setorderv(d, orden, order = ifelse(orden == "N", -1L, 1L))
  d
}
fwrite(juntar("cve", c("anio_archivo", "CVEEDAD")), file.path(DIR_DIAG, "diag_cveedad_por_anio.csv"))
fwrite(juntar("prefijos", c("anio_archivo", "N")),  file.path(DIR_DIAG, "diag_prefijos_clues_resp.csv"))
fwrite(juntar("u07", "mes"),                         file.path(DIR_DIAG, "diag_covid_U07_mensual.csv"))

clues_anio <- urg[, .N, by = .(CLUES_std, anio)]
fwrite(dcast(clues_anio, CLUES_std ~ anio, value.var = "N", fill = 0),
       file.path(DIR_DIAG, "diag_clues_por_anio.csv"))

print(conteos)

# -----------------------------------------------------------------------------
# 6. Gráfica: serie mensual de urgencias respiratorias y hospitales activos
#    Sirve para ver de un vistazo cortes de reporte, el efecto COVID y si la
#    serie es continua entre archivos con formatos distintos.
# -----------------------------------------------------------------------------
mensual <- urg[!is.na(fechaalta) & anio >= 2012,
               .(urgencias = .N, hospitales = uniqueN(CLUES_std)),
               by = .(mes = as.Date(format(fechaalta, "%Y-%m-01")))]
mensual_l <- melt(mensual, id.vars = "mes", variable.name = "serie", value.name = "valor")
mensual_l[, serie := factor(serie, levels = c("urgencias", "hospitales"),
                            labels = c("Urgencias respiratorias (J00–J99) por mes",
                                       "Hospitales CDMX con al menos un registro"))]

g <- ggplot(mensual_l, aes(mes, valor)) +
  annotate("rect", xmin = as.Date("2020-03-01"), xmax = as.Date("2021-12-31"),
           ymin = -Inf, ymax = Inf, alpha = 0.12, fill = "firebrick") +
  geom_line(colour = "#1f4e79", linewidth = 0.6) +
  facet_wrap(~serie, ncol = 1, scales = "free_y") +
  scale_x_date(date_breaks = "1 year", date_labels = "%Y") +
  labs(title = "Urgencias respiratorias en hospitales públicos de la CDMX, 2012–2026",
       subtitle = "Sombreado: pandemia COVID-19 (mar-2020 a dic-2021).",
       x = NULL, y = NULL, caption = "Fuente: DGIS/SINAIS, bases de urgencias. Elaboración propia.") +
  theme_minimal(base_size = 11) +
  theme(strip.text = element_text(face = "bold", hjust = 0))
ggsave(file.path(DIR_FIG, "01_serie_mensual_urgencias_resp.png"),
       g, width = 11, height = 6.5, dpi = 150)

cat("\nListo. Registros en:", DIR_INT, "| diagnósticos en:", DIR_DIAG, "\n")
