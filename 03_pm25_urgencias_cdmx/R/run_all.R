# =============================================================================
# run_all.R — corre todo el análisis en orden
# -----------------------------------------------------------------------------
# Con los datos de data/procesado/ (incluidos en el repositorio) basta con
# correr los pasos 3, 5 y 6: 03 baja RAMA (PM2.5), 05 arma el panel y 06 estima.
# Los pasos 1, 2 y 4 rehacen data/procesado/ desde los datos crudos de la DGIS
# y del SIMAT (≈ 1 hora y ~14 GB de descargas; ver data/raw/LEEME.md).
# =============================================================================

desde_crudos <- FALSE   # TRUE para reconstruir todo desde las bases originales

pasos <- c(
  if (desde_crudos) c("01_urgencias_extraer_armonizar.R",
                      "02_urgencias_edad_conteos.R"),
  "03_descargar_aire.R",
  if (desde_crudos) "04_meteorologia_diaria.R",
  "05_panel_hospital_dia.R",
  "06_modelo_poisson.R"
)

for (p in pasos) {
  cat("\n================ ", p, " ================\n")
  source(here::here("R", p), echo = FALSE, local = new.env())
}
