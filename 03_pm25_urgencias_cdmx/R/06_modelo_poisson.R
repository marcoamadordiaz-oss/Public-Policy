# =============================================================================
# 06_modelo_poisson.R
# -----------------------------------------------------------------------------
# Modelo principal: Poisson con efectos fijos, panel hospital-día 2012–2024.
#
#   n_{h,t} ~ Poisson( exp( β · PM2.5_MA5_{h,t}/10 + γ1·Temp_{h,t} + γ2·Hum_{h,t}
#                           + α_h + δ_{año×mes} + λ_{día de la semana} ) )
#
# DECISIONES DE ESPECIFICACIÓN
#   - Efectos fijos de AÑO × MES. Con 13 años, efectos de mes y año por separado
#     supondrían que la estacionalidad es igual todos los años y no absorberían
#     choques comunes de un mes concreto (cambios de registro, brotes de
#     influenza, transición a IMSS-Bienestar). Con año × mes, β se identifica
#     solo con la variación día a día dentro de cada mes y entre hospitales con
#     distinta exposición. R4 muestra el resultado con la versión menos exigente.
#   - Estimación por PPML (fepois): consistente si la media condicional está
#     bien especificada, aunque haya sobredispersión.
#   - Grupos de edad con la edad homologada por CVEEDAD (02_).
#   - Errores agrupados en dos dimensiones (hospital y fecha).
#   - Corrección por comparaciones múltiples BH y Holm sobre la familia de las
#     3 pruebas (total, niños, mayores), dentro de cada especificación.
#
# ESPECIFICACIONES
#   Principal : hospitales con >= 70% de días con registro, sin COVID.
#   R1        : panel balanceado (>= 40% de días en cada año), sin COVID.
#   R2        : principal incluyendo mar-2020 a dic-2021.
#   R3        : principal solo 2015–2023 (años con mejor cobertura de estaciones
#               de PM2.5 y meteorología; 2012–2014 tienen 13–14 estaciones y
#               2024 tiene 50% de cobertura de temperatura).
#   R4        : principal con los efectos fijos ANTERIORES (mes + año por
#               separado). Sirve para mostrar cuánto del efecto depende de la
#               variación entre meses que año × mes absorbe.
#
# INTERPRETACIÓN
#   exp(β) es la razón de tasas (IRR): cambio proporcional en urgencias diarias
#   esperadas por cada 10 µg/m³ adicionales de PM2.5 promedio en los últimos 5
#   días. Se reporta como % = 100·(exp(β) − 1). Es una asociación condicionada a
#   los efectos fijos y al clima; la lectura causal depende de que no haya otros
#   determinantes diarios de urgencias correlacionados con el PM2.5 dentro del
#   mes (por ejemplo, otros contaminantes como O3 o NO2, que no controlamos aquí).
#
# SALIDAS
#   output/tablas/resultados_poisson_2012_2024.csv
#   output/figuras/06_efecto_pm25_poisson.png
#   data/intermedio/modelos_poisson_2012_2024.rds   (objetos fixest; no se sube)
# =============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(fixest)
  library(ggplot2)
})

source(here::here("R", "config.R"))

panel <- fread(file.path(DIR_INT, "panel_hospital_dia_2012_2024.csv"))
panel[, fecha := as.Date(fecha)]
panel <- panel[!is.na(pm25_ma5_10) & !is.na(temp) & !is.na(humedad)]

grupos <- list(
  list(y = "n_total",   etiqueta = "Total",             filtro = quote(TRUE)),
  list(y = "n_ninos",   etiqueta = "Niños < 5 años",    filtro = quote(g_ninos == TRUE)),
  list(y = "n_mayores", etiqueta = "Adultos > 65 años", filtro = quote(g_mayores == TRUE))
)
specs <- list(
  "Principal"              = quote(m_principal == TRUE  & covid == FALSE),
  "R1: Panel balanceado"   = quote(m_balanceado == TRUE & covid == FALSE),
  "R2: Incluye COVID"      = quote(m_principal == TRUE),
  "R3: Solo 2015–2023"     = quote(m_principal == TRUE  & covid == FALSE & anio %in% 2015:2023),
  "R4: EF mes + año"       = quote(m_principal == TRUE  & covid == FALSE)
)
FE_PRINCIPAL <- "CLUES_std + anio_mes + dia_semana"
FE_ANTERIOR  <- "CLUES_std + mes + anio + dia_semana"

estimar <- function(d, y, fe = FE_PRINCIPAL) {
  fepois(as.formula(paste(y, "~ pm25_ma5_10 + temp + humedad |", fe)),
         data = d, vcov = ~CLUES_std + fecha)
}

modelos <- list(); filas <- list()
for (s in names(specs)) for (g in grupos) {
  d <- panel[eval(specs[[s]]) & eval(g$filtro)]
  m <- estimar(d, g$y, fe = if (startsWith(s, "R4")) FE_ANTERIOR else FE_PRINCIPAL)
  modelos[[paste(s, g$etiqueta, sep = " | ")]] <- m
  ct <- coeftable(m)["pm25_ma5_10", ]
  filas[[length(filas) + 1]] <- data.table(
    especificacion = s, grupo = g$etiqueta,
    beta = ct[["Estimate"]], ee = ct[["Std. Error"]], p = ct[["Pr(>|z|)"]],
    obs = nobs(m), hospitales = uniqueN(d[obs(m), CLUES_std]),
    dias = uniqueN(d[obs(m), fecha]),
    media_y = mean(d[obs(m)][[g$y]]))
  cat(sprintf("%-22s %-18s β = %7.4f (ee %.4f)  p = %.3f  N = %s\n", s, g$etiqueta,
              ct[["Estimate"]], ct[["Std. Error"]], ct[["Pr(>|z|)"]], format(nobs(m), big.mark = ",")))
}

res <- rbindlist(filas)
res[, `:=`(pct      = 100 * (exp(beta) - 1),
           pct_li   = 100 * (exp(beta - 1.96 * ee) - 1),
           pct_ls   = 100 * (exp(beta + 1.96 * ee) - 1),
           p_bh     = p.adjust(p, "BH"),
           p_holm   = p.adjust(p, "holm")), by = especificacion]
res[, urg_extra_dia_por_hosp := media_y * pct / 100]   # a la media del grupo
fwrite(res, file.path(DIR_TAB, "resultados_poisson_2012_2024.csv"))
saveRDS(modelos, file.path(DIR_INT, "modelos_poisson_2012_2024.rds"))

cat("\n=== EFECTO DE +10 µg/m³ EN PM2.5 (MA5) SOBRE URGENCIAS RESPIRATORIAS ===\n")
print(res[, .(especificacion, grupo, `%` = round(pct, 2),
              IC95 = sprintf("[%.2f, %.2f]", pct_li, pct_ls),
              p = round(p, 3), p_BH = round(p_bh, 3), p_Holm = round(p_holm, 3),
              hospitales, obs)])

cat("\nTabla del modelo principal:\n")
etable(modelos[grep("^Principal", names(modelos))], keep = "pm25|temp|humedad",
       headers = c("Total", "Niños < 5", "Mayores > 65"))

# -----------------------------------------------------------------------------
# Gráfica: % de cambio por +10 µg/m³, por grupo y especificación
# -----------------------------------------------------------------------------
res[, especificacion := factor(especificacion, levels = rev(names(specs)))]
res[, grupo := factor(grupo, levels = sapply(grupos, `[[`, "etiqueta"))]
res[, signif := fifelse(p_holm < 0.05, "p Holm < 0.05",
                fifelse(p < 0.05, "p < 0.05 sin corregir", "No significativo"))]
res[, signif := factor(signif, levels = c("p Holm < 0.05", "p < 0.05 sin corregir", "No significativo"))]

g <- ggplot(res, aes(pct, especificacion, colour = signif)) +
  geom_vline(xintercept = 0, linetype = "dashed", colour = "grey50") +
  geom_errorbarh(aes(xmin = pct_li, xmax = pct_ls), height = 0.2, linewidth = 0.7) +
  geom_point(aes(shape = especificacion == "Principal"), size = 3) +
  geom_text(aes(label = sprintf("%.2f%%", pct)), vjust = -1.1, size = 3, show.legend = FALSE) +
  facet_wrap(~grupo, nrow = 1) +
  scale_colour_manual(values = c("p Holm < 0.05" = "#1f4e79",
                                 "p < 0.05 sin corregir" = "#6a9fd4",
                                 "No significativo" = "grey55"), drop = FALSE) +
  scale_shape_manual(values = c(`TRUE` = 18, `FALSE` = 16), guide = "none") +
  labs(title = "Efecto de PM2.5 sobre urgencias respiratorias en hospitales públicos de la CDMX, 2012–2024",
       subtitle = "Cambio % en urgencias diarias por +10 µg/m³ de PM2.5 (promedio de 5 días), IC 95%.\nPoisson con EF de hospital, año × mes (R4: mes + año) y día de la semana.",
       x = "% de cambio en urgencias diarias", y = NULL, colour = NULL,
       caption = "Errores agrupados por hospital y fecha. Corrección Holm sobre los 3 grupos en cada especificación.\nFuente: DGIS/SINAIS, SIMAT (RAMA, REDMET). Elaboración propia.") +
  theme_minimal(base_size = 11) +
  theme(legend.position = "bottom", strip.text = element_text(face = "bold"),
        plot.title = element_text(face = "bold", size = 12))
ggsave(file.path(DIR_FIG, "06_efecto_pm25_poisson.png"), g, width = 12, height = 5.5, dpi = 150)

cat("\nListo. Resultados en:", DIR_TAB, "\n")
