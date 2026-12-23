# Índice de privación municipal con el Censo de Población y Vivienda 2020 (INEGI).
# Resume ocho carencias en su primer componente principal, ponderado por población.
# No es el índice de marginación de CONAPO, aunque usa varias de sus dimensiones.
#
# Uso: Rscript R/00_privacion_municipal.R
# Entrada: data/raw/conjunto_de_datos_iter_00CSV20.csv, dentro de
# https://www.inegi.org.mx/contenidos/programas/ccpv/2020/datosabiertos/iter/iter_00_cpv2020_csv.zip
# Salida: data/privacion_municipal_2020.csv

suppressPackageStartupMessages(library(dplyr))

archivo <- file.path(Sys.getenv("ENSANUT_RAW", "data/raw"),
                     "conjunto_de_datos_iter_00CSV20.csv")
columnas <- c("ENTIDAD", "MUN", "LOC", "POBTOT", "P_15YMAS", "P15YM_AN", "GRAPROES",
              "TVIVPARHAB", "VPH_PISOTI", "VPH_S_ELEC", "VPH_AGUAFV", "VPH_NODREN",
              "VPH_REFRI", "PRO_OCUP_C")
nombres <- strsplit(sub("^\ufeff", "", readLines(archivo, n = 1, encoding = "UTF-8")), ",")[[1]]
stopifnot(all(columnas %in% nombres))
clases <- ifelse(nombres %in% columnas, "character", "NULL")
iter <- read.csv(archivo, colClasses = clases, header = FALSE, skip = 1,
                 col.names = nombres, encoding = "UTF-8")

carencias <- c("analfabetismo", "baja_escolaridad", "piso_tierra", "sin_electricidad",
               "sin_agua", "sin_drenaje", "sin_refrigerador", "hacinamiento")
municipios <- iter |>
  # Los totales municipales vienen como localidad 0.
  filter(as.integer(LOC) == 0, as.integer(MUN) > 0, as.integer(ENTIDAD) > 0) |>
  mutate(
    clave_mun = sprintf("%02d%03d", as.integer(ENTIDAD), as.integer(MUN)),
    across(-c(clave_mun, ENTIDAD, MUN, LOC), as.numeric)
  ) |>
  transmute(
    clave_mun, poblacion = POBTOT,
    analfabetismo = 100 * P15YM_AN / P_15YMAS,
    baja_escolaridad = -GRAPROES,
    piso_tierra = 100 * VPH_PISOTI / TVIVPARHAB,
    sin_electricidad = 100 * VPH_S_ELEC / TVIVPARHAB,
    sin_agua = 100 * VPH_AGUAFV / TVIVPARHAB,
    sin_drenaje = 100 * VPH_NODREN / TVIVPARHAB,
    sin_refrigerador = 100 * (1 - VPH_REFRI / TVIVPARHAB),
    hacinamiento = PRO_OCUP_C
  )
stopifnot(!anyNA(municipios), !anyDuplicated(municipios$clave_mun))

x <- as.matrix(municipios[carencias])
w <- municipios$poblacion / sum(municipios$poblacion)
pc <- eigen(cov.wt(x, wt = w, cor = TRUE)$cor)
z <- scale(x, center = colSums(w * x),
           scale = sqrt(colSums(w * sweep(x, 2, colSums(w * x))^2)))
carga <- pc$vectors[, 1] * sign(sum(pc$vectors[, 1]))
cat("Municipios:", nrow(municipios), "| varianza del primer componente:",
    round(100 * pc$values[1] / sum(pc$values), 1), "%\n")
print(setNames(round(carga, 2), carencias))

# Percentil nacional ponderado por población: 0 = menor privación, 1 = mayor.
municipios$privacion <- as.vector(z %*% carga)
municipios <- arrange(municipios, privacion) |>
  mutate(percentil_privacion = (cumsum(poblacion) - poblacion / 2) / sum(poblacion)) |>
  arrange(clave_mun)

dir.create("data", showWarnings = FALSE)
write.csv(mutate(municipios, across(where(is.double), \(v) round(v, 4))),
          "data/privacion_municipal_2020.csv", row.names = FALSE)
