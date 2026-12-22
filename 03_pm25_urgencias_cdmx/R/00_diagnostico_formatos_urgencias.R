# =============================================================================
# 00_diagnostico_formatos_urgencias.R  (opcional)
# -----------------------------------------------------------------------------
# QUÉ HACE: Revisa (sin cargar completos) los archivos de urgencias 2012–2026
#   y reporta para cada uno: tamaño, codificación, delimitador, número y nombre
#   de columnas, y una muestra de las primeras filas.
# POR QUÉ: Los archivos vienen en formatos distintos (.csv, .CSV, .txt) y pesan
#   entre 0.5 y 1.8 GB. Antes de armar el panel 2012–2026 necesitamos saber
#   exactamente cómo cambia cada archivo (nombres de columnas, separador,
#   formato de fecha, codificación de CLUES y diagnóstico) para armonizarlos.
#   Leer solo 2,000 filas por archivo toma segundos y no satura la memoria.
#   Sus hallazgos están incorporados en 01_urgencias_extraer_armonizar.R; este
#   script sirve para revisar archivos nuevos (p. ej. si DGIS cambia el formato).
# SALIDA: output/diagnosticos/diagnostico_formatos.txt (+ .csv resumen y gráfica)
# =============================================================================

library(data.table)
source(here::here("R", "config.R"))

dir_urg <- DIR_URG_RAW
dir_out <- DIR_DIAG

archivos <- list.files(dir_urg, pattern = "^URGENCIAS_.*\\.(csv|CSV|txt|TXT)$",
                       full.names = TRUE)

log_file <- file.path(dir_out, "diagnostico_formatos.txt")
sink(log_file, split = TRUE)

resumen <- list()

for (f in archivos) {
  cat("\n==================================================================\n")
  cat("ARCHIVO:", basename(f), " | ", round(file.size(f) / 1e6, 1), "MB\n")

  # 1) Primeras líneas crudas (para ver separador, comillas y encabezado)
  con <- file(f, open = "rb")
  crudo <- readLines(con, n = 4, warn = FALSE)
  close(con)
  utf8_ok <- all(validUTF8(crudo))
  bom     <- startsWith(crudo[1], "\ufeff") ||
             identical(charToRaw(substr(crudo[1], 1, 1))[1], as.raw(0xEF))
  cat("UTF-8 válido en primeras líneas:", utf8_ok, " | BOM:", bom, "\n")

  seps  <- c(coma = ",", pipe = "|", tab = "\t", punto_coma = ";")
  conteo <- sapply(seps, function(s) lengths(regmatches(crudo[1],
                                     gregexpr(s, crudo[1], fixed = TRUE))))
  sep_det <- seps[which.max(conteo)]
  cat("Conteo de delimitadores en encabezado:",
      paste(names(conteo), conteo, sep = "=", collapse = "  "), "\n")
  cat("Delimitador probable:", names(sep_det), "\n")
  cat("Línea 1 (cruda):", substr(crudo[1], 1, 400), "\n")
  cat("Línea 2 (cruda):", substr(crudo[2], 1, 400), "\n")

  # 2) Muestra de 2,000 filas leída como texto (no se pierde ningún cero a la izquierda)
  enc <- if (utf8_ok) "UTF-8" else "Latin-1"
  m <- tryCatch(
    fread(f, nrows = 2000, sep = sep_det, colClasses = "character",
          encoding = enc, showProgress = FALSE),
    error = function(e) { cat("ERROR al leer:", conditionMessage(e), "\n"); NULL })
  if (is.null(m)) next

  cat("Columnas (", ncol(m), "):\n  ", paste(names(m), collapse = ", "), "\n")
  print(head(m, 3))

  # 3) Pistas sobre las variables clave que necesitamos armonizar
  nm <- toupper(names(m))
  pista <- function(patron) names(m)[grepl(patron, nm)]
  col_clues <- pista("CLUES")
  col_fecha <- pista("FECHA|FEC_")
  col_diag  <- pista("AFECPRIN|DIAG|CIE")
  col_edad  <- pista("^EDAD|CVEEDAD")
  col_ent   <- pista("ENT|EDO")
  cat("Posibles CLUES:", col_clues, "\n")
  cat("Posibles fechas:", col_fecha, "\n")
  for (cf in col_fecha) cat("   ", cf, "ejemplos:", head(unique(m[[cf]]), 4), "\n")
  cat("Posibles diagnóstico:", col_diag, "\n")
  for (cd in col_diag) cat("   ", cd, "ejemplos:", head(unique(m[[cd]]), 6), "\n")
  cat("Posibles edad:", col_edad, " | entidad:", col_ent, "\n")

  resumen[[basename(f)]] <- data.table(
    archivo = basename(f), MB = round(file.size(f) / 1e6), utf8 = utf8_ok,
    sep = names(sep_det), n_col = ncol(m),
    clues = paste(col_clues, collapse = ";"), fecha = paste(col_fecha, collapse = ";"),
    diag = paste(col_diag, collapse = ";"),  columnas = paste(names(m), collapse = ";"))
}

sink()

res <- rbindlist(resumen, fill = TRUE)
fwrite(res, file.path(dir_out, "diagnostico_formatos_resumen.csv"))

# Gráfica rápida: cómo cambia el número de columnas por archivo
library(ggplot2)
g <- ggplot(res, aes(x = archivo, y = n_col, fill = sep)) +
  geom_col() + geom_text(aes(label = n_col), vjust = -0.3, size = 3) +
  labs(title = "Estructura de los archivos de urgencias 2012–2026",
       subtitle = "Número de columnas y delimitador detectado por archivo",
       x = NULL, y = "Número de columnas", fill = "Delimitador") +
  theme_minimal() + theme(axis.text.x = element_text(angle = 45, hjust = 1))
ggsave(file.path(DIR_FIG, "00_diagnostico_columnas_por_archivo.png"), g,
       width = 9, height = 5, dpi = 150)

cat("\nListo. Revisa:", log_file, "\n")
