# =============================================================================
# config.R — rutas y parámetros comunes a todos los scripts
# -----------------------------------------------------------------------------
# Todas las rutas son relativas a la raíz del repositorio (se detecta con
# here::here(), que busca el archivo .here o el .Rproj). Así el proyecto corre
# igual en cualquier computadora sin editar rutas.
# =============================================================================

if (!requireNamespace("here", quietly = TRUE))
  stop("Falta el paquete 'here': install.packages('here')")

RAIZ <- here::here()

# Datos crudos (no se suben al repositorio; ver data/raw/LEEME.md)
DIR_URG_RAW <- file.path(RAIZ, "data", "raw", "urgencias")   # DGIS, urgencias 2012–2026
DIR_RAMA    <- file.path(RAIZ, "data", "raw", "rama")        # SIMAT-RAMA, PM2.5 horario
DIR_REDMET  <- file.path(RAIZ, "data", "raw", "redmet")      # SIMAT-REDMET, meteorología horaria

# Catálogos pequeños (sí se suben)
DIR_CAT     <- file.path(RAIZ, "data", "catalogos")

# Intermedios pesados o con registros individuales (no se suben)
DIR_INT     <- file.path(RAIZ, "data", "intermedio")

# Datos agregados que permiten correr el modelo sin descargar los crudos (sí se suben)
DIR_PROC    <- file.path(RAIZ, "data", "procesado")

# Resultados
DIR_FIG     <- file.path(RAIZ, "output", "figuras")
DIR_TAB     <- file.path(RAIZ, "output", "tablas")
DIR_DIAG    <- file.path(RAIZ, "output", "diagnosticos")

for (d in c(DIR_URG_RAW, DIR_RAMA, DIR_REDMET, DIR_CAT, DIR_INT, DIR_PROC,
            DIR_FIG, DIR_TAB, DIR_DIAG))
  dir.create(d, recursive = TRUE, showWarnings = FALSE)

# Periodo de análisis
ANIO_INI_URG <- 2012
ANIO_FIN_URG <- 2026          # bases de urgencias disponibles
FECHA_INI    <- as.Date("2012-01-01")
FECHA_FIN    <- as.Date("2024-12-31")   # último año con meteorología REDMET
COVID_INI    <- as.Date("2020-03-01")
COVID_FIN    <- as.Date("2021-12-31")

# Servidor de datos abiertos del SIMAT
URL_SIMAT <- "http://datosabiertos.aire.cdmx.gob.mx:8080/opendata"
