# Desigualdad social y territorial en la deficiencia de hierro, según la definición.
#
# Uso: Rscript R/02_desigualdad.R   (después de 01_preparar_datos.R).
# El cuaderno desigualdad_hierro.ipynb ejecuta este mismo guion y explica cada paso.
# Salidas: output/*.csv e img/*.png

suppressPackageStartupMessages({
  library(dplyr)
  library(survey)
  library(ggplot2)
})
options(survey.lonely.psu = "adjust")

ninos <- readRDS("data/procesado/ninos.rds")
definiciones <- c(dh_cruda = "Sin ajuste",
                  dh_sin_inflamados = "Sin niños con inflamación",
                  dh_regresion = "Corrección por regresión",
                  dh_oms = "Cortes de la OMS")

# Rango ponderado de 0 a 1 (ridit): posición relativa en la distribución.
rango <- function(x, w) {
  grupo <- match(x, sort(unique(x)))
  peso <- as.vector(tapply(w, grupo, sum))
  ((cumsum(peso) - peso / 2) / sum(peso))[grupo]
}
ninos <- ninos |>
  mutate(rango_bienestar = rango(bienestar, ponde_micro_1a11),
         rango_privacion = rango(percentil_privacion, ponde_micro_1a11),
         log_ferritina = log(ferritina_corregida))

stopifnot(!anyNA(ninos$rango_bienestar), !anyNA(ninos$rango_privacion))

diseno <- svydesign(ids = ~upm, strata = ~est_sel, weights = ~ponde_micro_1a11,
                    data = ninos, nest = TRUE)
gl <- degf(diseno)

# 1. Prevalencias ------------------------------------------------------------
prevalencia <- function(def, grupo) {
  usable <- subset(diseno, !is.na(get(def)) & !is.na(get(grupo)))
  r <- svyby(reformulate(def), reformulate(grupo), usable, svyciprop,
             vartype = "ci", method = "logit", df = gl)
  n <- table(usable$variables[[grupo]])
  data.frame(definicion = definiciones[[def]], grupo, categoria = as.character(r[[1]]),
             n = as.vector(n[as.character(r[[1]])]), prevalencia = 100 * r[[2]],
             ic_inf = 100 * r[[3]], ic_sup = 100 * r[[4]])
}
diseno <- update(diseno, nacional = "Nacional")
casos <- expand.grid(def = names(definiciones),
                     grupo = c("nacional", "grupo_edad", "sexo", "area", "region", "quintil"),
                     stringsAsFactors = FALSE)
prevalencias <- bind_rows(Map(prevalencia, casos$def, casos$grupo))

# 2. Índice de desigualdad de la pendiente ------------------------------------
# Diferencia, en puntos porcentuales, entre los extremos de la distribución.
ejes <- c(rango_bienestar = "Bienestar del hogar (mayor menos menor)",
          rango_privacion = "Privación del municipio (mayor menos menor)")
pendiente <- function(def, eje) {
  m <- svyglm(reformulate(c(eje, "edad", "sexo"), def), diseno)
  ic <- confint(m, eje, ddf = gl)
  data.frame(definicion = definiciones[[def]], eje = ejes[[eje]],
             diferencia_pp = 100 * coef(m)[[eje]], ic_inf = 100 * ic[1],
             ic_sup = 100 * ic[2], error_est = 100 * SE(m)[[eje]])
}
casos <- expand.grid(def = names(definiciones), eje = names(ejes), stringsAsFactors = FALSE)
pendientes <- bind_rows(Map(pendiente, casos$def, casos$eje)) |>
  # Diferencia real mínima que esta muestra detectaría con 80% de potencia.
  mutate(minimo_detectable_pp = (qt(.975, gl) + qt(.8, gl)) * error_est)

# 3. Modelos ------------------------------------------------------------------
# Determinantes estructurales y, después, intermedios (Solar e Irwin, OMS 2010).
estructurales <- c("edad", "sexo", "rango_bienestar", "hogar_indigena",
                   "rango_privacion", "area", "region")
intermedios <- c("agua_dentro", "hacinamiento", "lena_carbon", "preocupacion_alimentos")
modelo <- function(y, x, nombre) {
  fam <- if (y == "log_ferritina") gaussian() else quasipoisson()
  m <- svyglm(reformulate(x, y), diseno, family = fam)
  ic <- confint(m, ddf = gl)
  data.frame(desenlace = y, modelo = nombre, n = nobs(m), termino = names(coef(m)),
             razon = exp(coef(m)), ic_inf = exp(ic[, 1]), ic_sup = exp(ic[, 2])) |>
    filter(termino != "(Intercept)")
}
desenlaces <- c(names(definiciones), "log_ferritina")
modelos <- bind_rows(
  lapply(desenlaces, modelo, x = estructurales, nombre = "estructurales"),
  lapply(desenlaces, modelo, x = c(estructurales, intermedios), nombre = "más intermedios")
)

# Prueba conjunta del territorio (área, región y privación municipal).
territorio <- bind_rows(lapply(desenlaces, function(y) {
  fam <- if (y == "log_ferritina") gaussian() else quasipoisson()
  m <- svyglm(reformulate(estructurales, y), diseno, family = fam)
  data.frame(desenlace = y,
             p_territorio = regTermTest(m, ~ rango_privacion + area + region, df = gl)$p[1],
             p_area = regTermTest(m, ~area, df = gl)$p[1],
             p_bienestar = regTermTest(m, ~rango_bienestar, df = gl)$p[1])
}))

# 4. Dónde están los casos ----------------------------------------------------
# Compara la parte de los casos que vive en cada grupo con su parte de la población.
# Si coinciden, focalizar en ese grupo no alcanza a más casos que elegir al azar.
diseno <- update(diseno,
                 menores_5 = as.numeric(edad <= 4),
                 hogar_40_menor = as.numeric(rango_bienestar <= .4),
                 municipio_40_mayor_privacion = as.numeric(rango_privacion > .6),
                 rural = as.numeric(area == "Rural"))
grupos <- c(menores_5 = "1 a 4 años", hogar_40_menor = "40% en hogares con menor bienestar",
            municipio_40_mayor_privacion = "40% en municipios con mayor privación",
            rural = "Localidades rurales")
cobertura <- function(def, g) {
  medible <- subset(diseno, !is.na(get(def)))
  casos <- svyciprop(reformulate(g), subset(medible, get(def) == 1), method = "logit", df = gl)
  data.frame(definicion = definiciones[[def]], grupo = grupos[[g]],
             parte_poblacion = 100 * coef(svymean(reformulate(g), medible))[[1]],
             parte_casos = 100 * coef(casos)[[1]],
             ic_inf = 100 * confint(casos)[1], ic_sup = 100 * confint(casos)[2])
}
comb <- expand.grid(def = names(definiciones), g = names(grupos), stringsAsFactors = FALSE)
focalizacion <- bind_rows(Map(cobertura, comb$def, comb$g))

# 5. Tablas y figuras ---------------------------------------------------------
dir.create("output", showWarnings = FALSE)
dir.create("img", showWarnings = FALSE)
guardar <- function(x, archivo, dec) {
  write.csv(mutate(x, across(where(is.double), \(v) round(v, dec))),
            file.path("output", archivo), row.names = FALSE)
}
guardar(prevalencias, "prevalencias.csv", 1)
guardar(pendientes, "desigualdad_pendiente.csv", 1)
guardar(modelos, "modelos.csv", 2)
guardar(territorio, "pruebas_conjuntas.csv", 3)
guardar(focalizacion, "focalizacion.csv", 1)

tinta <- "#191919"; tinta2 <- "#666666"; azul <- "#257de0"; fondo <- "#ffffff"
tema <- theme_minimal(base_size = 12) +
  theme(plot.background = element_rect(fill = fondo, colour = NA),
        panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
        panel.grid.major.x = element_line(colour = "#e1e0d9", linewidth = .3),
        text = element_text(colour = tinta2), axis.text = element_text(colour = tinta2),
        plot.title = element_text(colour = tinta, face = "bold"),
        strip.text = element_text(colour = tinta, face = "bold", hjust = 0),
        plot.title.position = "plot", plot.caption = element_text(hjust = 0),
        plot.caption.position = "plot", panel.spacing = unit(1.4, "lines"))
fuente <- "Barras: IC de 95% con el diseño muestral. Fuente: elaboración propia con ENSANUT Continua 2024"
orden <- rev(unname(definiciones))

p1 <- prevalencias |>
  filter(grupo %in% c("nacional", "area")) |>
  mutate(definicion = factor(definicion, orden),
         categoria = factor(categoria, c("Nacional", "Rural", "Urbano", "Metropolitano"))) |>
  ggplot(aes(prevalencia, definicion)) +
  geom_errorbar(aes(xmin = ic_inf, xmax = ic_sup), orientation = "y", width = 0,
                colour = azul, linewidth = .7) +
  geom_point(colour = azul, size = 2.8) +
  geom_text(aes(label = sprintf("%.0f%%", prevalencia)), vjust = -1, size = 3.3,
            colour = tinta) +
  facet_wrap(~categoria, nrow = 1) +
  scale_x_continuous(limits = c(0, 45), labels = \(v) paste0(v, "%")) +
  labs(title = "La deficiencia de hierro cambia según cómo se trata la inflamación",
       subtitle = "Prevalencia en niñas y niños de 1 a 11 años, México 2024",
       x = NULL, y = NULL, caption = fuente) + tema
ggsave("img/prevalencia_por_definicion.png", p1, width = 10.5, height = 4, dpi = 200)

p2 <- pendientes |>
  mutate(definicion = factor(definicion, orden)) |>
  ggplot(aes(diferencia_pp, definicion)) +
  geom_vline(xintercept = 0, colour = tinta2, linewidth = .4) +
  geom_errorbar(aes(xmin = ic_inf, xmax = ic_sup), orientation = "y", width = 0,
                colour = azul, linewidth = .7) +
  geom_point(colour = azul, size = 2.8) +
  geom_text(aes(label = sprintf("%+.0f", diferencia_pp)), vjust = -1, size = 3.3,
            colour = tinta) +
  facet_wrap(~eje, nrow = 1) +
  labs(title = "La deficiencia no se concentra en los hogares ni en los municipios más pobres",
       subtitle = "Diferencia en la prevalencia entre los extremos, en puntos porcentuales; ajustada por edad y sexo",
       x = NULL, y = NULL, caption = fuente) + tema
ggsave("img/desigualdad_pendiente.png", p2, width = 10.5, height = 4, dpi = 200)

p3 <- focalizacion |>
  filter(definicion == "Cortes de la OMS") |>
  mutate(grupo = factor(grupo, rev(unname(grupos)))) |>
  ggplot(aes(y = grupo)) +
  geom_errorbar(aes(xmin = ic_inf, xmax = ic_sup), orientation = "y", width = 0,
                colour = azul, linewidth = .7) +
  geom_point(aes(parte_poblacion, shape = "Parte de la población infantil",
                 colour = "Parte de la población infantil"), size = 3.2) +
  geom_point(aes(parte_casos, shape = "Parte de los casos de deficiencia",
                 colour = "Parte de los casos de deficiencia"), size = 3) +
  scale_colour_manual(NULL, values = c("Parte de la población infantil" = tinta2,
                                       "Parte de los casos de deficiencia" = azul)) +
  scale_shape_manual(NULL, values = c("Parte de la población infantil" = 5,
                                      "Parte de los casos de deficiencia" = 16)) +
  scale_x_continuous(limits = c(0, 60), labels = \(v) paste0(v, "%")) +
  labs(title = "Los grupos pobres o rurales no reúnen más casos de los que indica su tamaño",
       subtitle = "Cada grupo: qué parte de la población y de los casos reúne (cortes de la OMS)",
       x = NULL, y = NULL, caption = fuente) + tema +
  theme(legend.position = "top", legend.justification = "left")
ggsave("img/focalizacion.png", p3, width = 10.5, height = 4.2, dpi = 200)
