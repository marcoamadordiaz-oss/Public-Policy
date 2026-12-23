# Base analítica: niñas y niños de 1 a 11 años con micronutrimentos, ENSANUT 2024.
#
# Uso, desde la carpeta del proyecto: Rscript R/01_preparar_datos.R
# Entrada en data/raw/ (o la carpeta de la variable de entorno ENSANUT_RAW):
#   micronutrimentos.dta  ensasangre24_determinaciones_micronutrimentos
#   hogar.dta             hogar_ensanut2024_w_icb
#   integrantes.dta       integrantes_ensanut2024_w_icb
#   nse_hogar.dta         nse_hogar_ensanut_2024
# Además, data/privacion_municipal_2020.csv, que genera 00_privacion_municipal.R.
# Salida: data/procesado/ninos.rds

suppressPackageStartupMessages({
  library(haven)
  library(dplyr)
})

dir_raw <- Sys.getenv("ENSANUT_RAW", "data/raw")

leer <- function(base, columnas) {
  d <- read_dta(file.path(dir_raw, paste0(base, ".dta")),
                col_select = matches(paste0("^(", paste(columnas, collapse = "|"), ")$")))
  names(d) <- tolower(names(d))
  faltan <- setdiff(columnas, names(d))
  if (length(faltan) > 0) stop(base, " no tiene: ", paste(faltan, collapse = ", "))
  d
}

micro <- leer("micronutrimentos",
              c("folio_i", "folio_int", "entidad", "municipio", "h0302", "h0303",
                "ferritina", "protcreac", "estrato", "est_sel", "upm",
                "ponde_micro_1a11"))
# El umbral de inflamación depende de la unidad, así que se comprueba.
stopifnot(grepl("mg/dL", attr(micro$protcreac, "label"), fixed = TRUE))

hogar <- leer("hogar", c("folio_i", "h0104", "h0109", "h0112", "h0204", "h0701"))
nse <- leer("nse_hogar", c("folio_i", "indice1", "nse5f"))
lengua <- leer("integrantes", c("folio_i", "h0311")) |>
  zap_labels() |>
  group_by(folio_i) |>
  summarise(hogar_indigena = as.numeric(any(h0311 == 1, na.rm = TRUE)))
municipal <- read.csv("data/privacion_municipal_2020.csv",
                      colClasses = c(clave_mun = "character")) |>
  select(clave_mun, percentil_privacion)

norte <- c("02", "03", "05", "08", "10", "19", "26", "28")
sur <- c("04", "07", "12", "13", "20", "21", "23", "27", "29", "30", "31")

unir <- function(x, y, por) left_join(x, y, by = por, relationship = "many-to-one")

ninos <- micro |>
  filter(h0303 >= 1, h0303 <= 11, !is.na(ponde_micro_1a11)) |>
  mutate(clave_mun = paste0(entidad, municipio)) |>
  unir(hogar, "folio_i") |>
  unir(nse, "folio_i") |>
  unir(lengua, "folio_i") |>
  unir(municipal, "clave_mun") |>
  zap_labels() |>
  mutate(
    edad = h0303,
    grupo_edad = factor(if_else(edad <= 4, "1-4", "5-11")),
    sexo = factor(h0302, 1:2, c("Hombre", "Mujer")),
    area = factor(estrato, 1:3, c("Rural", "Urbano", "Metropolitano")),
    region = factor(case_when(entidad %in% norte ~ "Norte", entidad %in% sur ~ "Sur",
                              TRUE ~ "Centro"), c("Centro", "Norte", "Sur")),
    bienestar = indice1,
    quintil = factor(nse5f, 1:5),
    # h0204 es el tamaño del hogar; h0203 casi no tiene datos.
    hacinamiento = as.numeric(h0204 / h0104 > 2.5),
    agua_dentro = as.numeric(h0112 == 1),
    lena_carbon = if_else(is.na(h0109), NA_real_, as.numeric(h0109 %in% 1:2)),
    preocupacion_alimentos = case_when(h0701 == 1 ~ 1, h0701 == 2 ~ 0),

    # Deficiencia de hierro. PCR en mg/dL: 5 mg/L de la OMS son 0.5 mg/dL.
    inflamacion = protcreac > 0.5,
    corte = if_else(edad <= 4, 12, 15),
    corte_oms = if_else(inflamacion, if_else(edad <= 4, 30, 70), corte),
    dh_cruda = as.numeric(ferritina < corte),
    dh_oms = as.numeric(ferritina < corte_oms),
    dh_sin_inflamados = if_else(inflamacion, NA_real_, dh_cruda)
  )
stopifnot(nrow(ninos) == n_distinct(ninos$folio_i, ninos$folio_int),
          !anyNA(ninos$percentil_privacion))

# Corrección por regresión: descuenta de la ferritina la parte asociada con la PCR
# por encima de su primer decil. Sigue la lógica de BRINDA, pero solo con PCR, porque
# ENSANUT no mide la glucoproteína ácida.
con_datos <- !is.na(ninos$ferritina) & !is.na(ninos$protcreac)
ref <- quantile(log(ninos$protcreac[con_datos]), .10)
ajuste <- lm(log(ferritina) ~ log(protcreac), ninos[con_datos, ],
             weights = ponde_micro_1a11)
ninos <- ninos |>
  mutate(
    ferritina_corregida = exp(log(ferritina) - coef(ajuste)[[2]] *
                                pmax(log(protcreac) - ref, 0)),
    dh_regresion = as.numeric(ferritina_corregida < corte)
  )

dir.create("data/procesado", recursive = TRUE, showWarnings = FALSE)
saveRDS(ninos, "data/procesado/ninos.rds")
cat("Niños:", nrow(ninos), "| con ferritina:", sum(con_datos),
    "| con inflamación:", sum(ninos$inflamacion, na.rm = TRUE),
    "| municipios:", n_distinct(ninos$clave_mun),
    "| pendiente PCR:", round(coef(ajuste)[[2]], 3), "\n")
