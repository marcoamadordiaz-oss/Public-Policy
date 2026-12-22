# =============================================================================
# 02_urgencias_edad_conteos.R
# -----------------------------------------------------------------------------
# QUÉ HACE
#   1. Construye una edad en años homogénea (edad_anios) para 2012–2026.
#   2. Redefine los grupos: niños < 5 años, adultos > 65 años, edad desconocida.
#   3. Cuenta urgencias respiratorias por hospital-día (CLUES_std × fecha).
#   4. Cuantifica cuánto cambian los conteos 2022–2024 frente a una regla
#      ingenua que solo usa EDAD (EDAD < 5 / EDAD > 65, sin CVEEDAD).
#   5. Tabula, por hospital y año, en qué proporción de días hubo registros,
#      para decidir después qué hospitales y periodos entran al panel.
#
# POR QUÉ
#   - CVEEDAD indica la UNIDAD de EDAD y su catálogo cambia en 2020. El
#     diagnóstico (diag_cveedad_por_anio.csv) lo deja claro por los rangos:
#
#       Unidad      2012–2019   2020–2026     Rango de EDAD
#       horas           0           2           1–23
#       días            1           3           1–29
#       meses           2           4           1–11
#       años            3           5           1–130
#       desconocida     9           9           999
#
#     Ojo: el código 3 significa "años" antes de 2020 y "días" después. Por eso
#     la regla depende del archivo de origen (anio_archivo), no de la fecha.
#   - Horas, días y meses son bebés de menos de 1 año -> edad_anios = 0.
#   - EDAD = 999 es "no especificada": queda NA. Con la regla ingenua, esos
#     registros caen en "> 65" porque 999 > 65.
#   - Edades > 110 años en años: se tratan como error de captura (NA) y se
#     reportan cuántas son.
#   - El periodo se corta en 2026-07-31 porque RAMA llega hasta julio de 2026
#     y porque los últimos meses de 2026 muestran rezago de reporte (caída
#     artificial de hospitales con registros antes de la fecha de corte).
#   - Se excluyen registros con fecha anterior a 2012-01-01: el archivo 2012
#     usa año estadístico (26-dic-2011 a 25-dic-2012).
#   - Aquí NO se rellena con ceros ni se filtran hospitales: esa decisión
#     (panel balanceado vs. periodo activo de cada hospital) se toma con la
#     tabla de cobertura que genera este script.
#
# ENTRADA  data/intermedio/URG_RESP_CDMX_2012_2026.csv  (de 01_)
# SALIDAS
#   data/procesado/conteos_hospital_dia_2012_2026.csv.gz      (agregado, se sube)
#   output/diagnosticos/diag_correccion_edad_2022_2024.csv
#   output/diagnosticos/diag_edad_desconocida_hospital_anio.csv
#   output/diagnosticos/diag_cobertura_hospital_anio.csv
#   output/figuras/02a_urgencias_por_grupo_edad.png
#   output/figuras/02b_correccion_grupos_edad_2022_2024.png
#   output/figuras/02c_cobertura_hospitales.png
# =============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(ggplot2)
})

source(here::here("R", "config.R"))

# Los conteos cubren todo lo disponible (hasta jul-2026, último mes con RAMA y sin
# rezago de reporte); el modelo después se restringe a FECHA_FIN de config.R.
FECHA_FIN_URG <- as.Date("2026-07-31")
EDAD_MAX_OK <- 110

urg <- fread(file.path(DIR_INT, "URG_RESP_CDMX_2012_2026.csv"),
             colClasses = list(character = c("ID", "CLUES", "CLUES_std", "AFECPRIN")),
             encoding = "UTF-8")
# Se trabaja con "anio" en ASCII (misma razón que en 01_)
setnames(urg, grep("^a.{1,2}o$", names(urg), value = TRUE), "anio")
urg[, fechaalta := as.Date(fechaalta)]
cat("Registros leídos:", format(nrow(urg), big.mark = ","), "\n")

# -----------------------------------------------------------------------------
# 1. Edad en años homogénea
# -----------------------------------------------------------------------------
urg[, esquema := fifelse(anio_archivo <= 2019, "2012-2019", "2020-2026")]

urg[, edad_anios := NA_real_]
urg[esquema == "2012-2019" & CVEEDAD %in% 0:2, edad_anios := 0]
urg[esquema == "2012-2019" & CVEEDAD == 3,      edad_anios := EDAD]
urg[esquema == "2020-2026" & CVEEDAD %in% 2:4, edad_anios := 0]
urg[esquema == "2020-2026" & CVEEDAD == 5,      edad_anios := EDAD]

n_implausible <- urg[edad_anios > EDAD_MAX_OK, .N]
urg[edad_anios > EDAD_MAX_OK, edad_anios := NA]

# Códigos que no encajan en ninguna regla (deberían ser solo CVEEDAD = 9)
no_clasif <- urg[is.na(edad_anios), .N, by = .(esquema, CVEEDAD, edad_999 = EDAD == 999)]
cat("\nEdades > ", EDAD_MAX_OK, " años tratadas como NA: ", n_implausible, "\n", sep = "")
cat("Registros sin edad en años, por código:\n"); print(no_clasif[order(esquema, CVEEDAD)])

urg[, `:=`(
  nino          = !is.na(edad_anios) & edad_anios < 5,
  mayor         = !is.na(edad_anios) & edad_anios > 65,
  edad_desc     = is.na(edad_anios),
  # Regla anterior, solo para medir la corrección
  nino_ant      = EDAD < 5,
  mayor_ant     = EDAD > 65
)]

# -----------------------------------------------------------------------------
# 2. Impacto de la corrección sobre 2022–2024 (la muestra de los resultados actuales)
# -----------------------------------------------------------------------------
corr <- urg[anio %in% 2022:2024, .(
  ninos_regla_anterior   = sum(nino_ant,  na.rm = TRUE),
  ninos_corregido        = sum(nino),
  mayores_regla_anterior = sum(mayor_ant, na.rm = TRUE),
  mayores_corregido      = sum(mayor),
  edad_desconocida       = sum(edad_desc)
), by = anio][order(anio)]
corr <- rbind(corr, corr[, c(list(anio = NA_integer_), lapply(.SD, sum)), .SDcols = -"anio"])
corr[, `:=`(pct_cambio_ninos   = round(100 * (ninos_corregido   / ninos_regla_anterior   - 1), 1),
            pct_cambio_mayores = round(100 * (mayores_corregido / mayores_regla_anterior - 1), 1))]
cat("\n=== CORRECCIÓN DE GRUPOS DE EDAD, 2022–2024 (NA = total) ===\n"); print(corr)
fwrite(corr, file.path(DIR_DIAG, "diag_correccion_edad_2022_2024.csv"))

# Dónde se concentra la edad desconocida
desc_hosp <- urg[, .(n = .N, n_edad_desc = sum(edad_desc)), by = .(CLUES_std, anio)][
  n_edad_desc > 0][, pct_desc := round(100 * n_edad_desc / n, 1)][order(-n_edad_desc)]
fwrite(desc_hosp, file.path(DIR_DIAG, "diag_edad_desconocida_hospital_anio.csv"))
cat("\nHospital-año con más registros sin edad:\n"); print(head(desc_hosp, 10))

# -----------------------------------------------------------------------------
# 3. Conteos hospital-día 2012-01-01 a 2026-07-31
# -----------------------------------------------------------------------------
n_fuera <- urg[is.na(fechaalta) | fechaalta < FECHA_INI | fechaalta > FECHA_FIN_URG, .N]
cat("\nRegistros fuera de ", format(FECHA_INI), " – ", format(FECHA_FIN_URG), ": ",
    format(n_fuera, big.mark = ","), "\n", sep = "")
u <- urg[!is.na(fechaalta) & fechaalta >= FECHA_INI & fechaalta <= FECHA_FIN_URG]

conteos <- u[, .(n_total = .N, n_ninos = sum(nino), n_mayores = sum(mayor),
                 n_edad_desc = sum(edad_desc)),
             keyby = .(CLUES_std, fecha = fechaalta)]
stopifnot("Duplicados hospital-día" = !anyDuplicated(conteos, by = c("CLUES_std", "fecha")))
stopifnot("Los conteos no suman los registros" = sum(conteos$n_total) == nrow(u))
fwrite(conteos, file.path(DIR_PROC, "conteos_hospital_dia_2012_2026.csv.gz"))
cat("Hospital-días con al menos una urgencia:", format(nrow(conteos), big.mark = ","),
    "| hospitales:", uniqueN(conteos$CLUES_std), "\n")

# -----------------------------------------------------------------------------
# 4. Cobertura: % de días del año con al menos un registro, por hospital
#    (2026 se mide sobre ene–jul)
# -----------------------------------------------------------------------------
dias_anio <- data.table(anio = 2012:2026)[
  , dias := as.integer(pmin(as.Date(sprintf("%d-12-31", anio)), FECHA_FIN_URG) -
                         as.Date(sprintf("%d-01-01", anio)) + 1)]
cob <- conteos[, .(dias_con_registro = .N, urgencias = sum(n_total)),
               by = .(CLUES_std, anio = as.integer(format(fecha, "%Y")))]
cob <- dias_anio[cob, on = "anio"][, pct_dias := round(100 * dias_con_registro / dias, 1)]
cob_w <- dcast(cob, CLUES_std ~ anio, value.var = "pct_dias", fill = 0)
cols_anio <- setdiff(names(cob_w), "CLUES_std")
cob_w[, `:=`(anios_con_registro = rowSums(.SD > 0),
             anios_cob_40 = rowSums(.SD >= 40)), .SDcols = cols_anio]
setorder(cob_w, -anios_cob_40, -anios_con_registro)
fwrite(cob_w, file.path(DIR_DIAG, "diag_cobertura_hospital_anio.csv"))
cat("\nHospitales con >= 40% de días con registro en los", length(cols_anio), "años:",
    cob_w[anios_cob_40 == length(cols_anio), .N], "de", nrow(cob_w), "\n")

# -----------------------------------------------------------------------------
# 5. Gráficas
# -----------------------------------------------------------------------------
covid <- annotate("rect", xmin = as.Date("2020-03-01"), xmax = as.Date("2021-12-31"),
                  ymin = -Inf, ymax = Inf, alpha = 0.12, fill = "firebrick")

# A. Serie mensual por grupo de edad
men <- u[, .(`Total` = .N, `Niños < 5 años` = sum(nino),
             `Adultos > 65 años` = sum(mayor), `Edad desconocida` = sum(edad_desc)),
         by = .(mes = as.Date(format(fechaalta, "%Y-%m-01")))]
men_l <- melt(men, id.vars = "mes", variable.name = "grupo", value.name = "urgencias")
gA <- ggplot(men_l, aes(mes, urgencias)) + covid +
  geom_line(colour = "#1f4e79", linewidth = 0.5) +
  facet_wrap(~grupo, ncol = 1, scales = "free_y") +
  scale_x_date(date_breaks = "1 year", date_labels = "%Y") +
  scale_y_continuous(labels = scales::comma) +
  labs(title = "Urgencias respiratorias por grupo de edad, CDMX 2012–2026 (ene–jul)",
       subtitle = "Edad en años homologada con CVEEDAD. Sombreado: pandemia COVID-19.",
       x = NULL, y = "Urgencias por mes",
       caption = "Fuente: DGIS/SINAIS. Elaboración propia.") +
  theme_minimal(base_size = 11) +
  theme(strip.text = element_text(face = "bold", hjust = 0))
ggsave(file.path(DIR_FIG, "02a_urgencias_por_grupo_edad.png"),
       gA, width = 11, height = 8, dpi = 150)

# B. Cuánto cambia la definición de los grupos en 2022–2024
cb <- melt(corr[!is.na(anio)], id.vars = "anio",
           measure.vars = c("ninos_regla_anterior", "ninos_corregido",
                            "mayores_regla_anterior", "mayores_corregido"))
cb[, grupo := fifelse(grepl("^ninos", variable), "Niños < 5 años", "Adultos > 65 años")]
cb[, regla := fifelse(grepl("anterior", variable), "Regla anterior (solo EDAD)",
                      "Corregida (EDAD + CVEEDAD)")]
cb[, regla := factor(regla, levels = c("Regla anterior (solo EDAD)", "Corregida (EDAD + CVEEDAD)"))]
gB <- ggplot(cb, aes(factor(anio), value, fill = regla)) +
  geom_col(position = "dodge") +
  geom_text(aes(label = scales::comma(value)), position = position_dodge(0.9),
            vjust = -0.3, size = 3) +
  facet_wrap(~grupo, scales = "free_y") +
  scale_fill_manual(values = c("Regla anterior (solo EDAD)" = "grey65",
                               "Corregida (EDAD + CVEEDAD)" = "#1f4e79")) +
  scale_y_continuous(labels = scales::comma, expand = expansion(mult = c(0, 0.12))) +
  labs(title = "Corrección de los grupos de edad en la muestra 2022–2024",
       subtitle = "La regla anterior contaba EDAD = 999 (no especificada) como > 65 y omitía a bebés registrados en meses o días",
       x = NULL, y = "Urgencias respiratorias", fill = NULL) +
  theme_minimal(base_size = 11) + theme(legend.position = "bottom")
ggsave(file.path(DIR_FIG, "02b_correccion_grupos_edad_2022_2024.png"),
       gB, width = 10, height = 5.5, dpi = 150)

# C. Mapa de calor de cobertura por hospital y año
cob_l <- melt(cob_w, id.vars = c("CLUES_std", "anios_con_registro", "anios_cob_40"),
              variable.name = "anio", value.name = "pct_dias")
cob_l[, CLUES_std := factor(CLUES_std, levels = rev(cob_w$CLUES_std))]
gC <- ggplot(cob_l, aes(anio, CLUES_std, fill = pct_dias)) +
  geom_tile(colour = "white", linewidth = 0.2) +
  scale_fill_gradient(low = "grey95", high = "#1f4e79", limits = c(0, 100),
                      name = "% de días\ncon registro") +
  labs(title = "Cobertura de reporte por hospital, 2012–2026",
       subtitle = "Ordenados por número de años con al menos 40% de días con urgencias respiratorias",
       x = NULL, y = NULL) +
  theme_minimal(base_size = 10) +
  theme(axis.text.y = element_text(size = 5), panel.grid = element_blank())
ggsave(file.path(DIR_FIG, "02c_cobertura_hospitales.png"),
       gC, width = 9, height = max(6, 0.12 * nrow(cob_w)), dpi = 150, limitsize = FALSE)

cat("\nListo. Conteos en:", DIR_PROC, "\n")
