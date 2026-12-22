# Catálogos

| Archivo | Contenido | Fuente |
|---|---|---|
| `clues_cdmx.csv` | Establecimientos de salud de la CDMX (CLUES, nombre, municipio, coordenadas) | Extracto de `ESTABLECIMIENTO_SALUD_202606.xlsx`, catálogo CLUES de la DGIS (junio 2026) |
| `estaciones_simat.csv` | Estaciones del SIMAT con coordenadas y altitud | Catálogo oficial de estaciones del SIMAT, en la versión que distribuye el paquete de R [`aire.zmvm`](https://github.com/diegovalle/aire.zmvm) (Diego Valle-Jones, licencia BSD-3) |
| `equivalencia_clues.csv` | Claves DFSSA → DFIMB (transición a IMSS-Bienestar) | Generado por `R/01_urgencias_extraer_armonizar.R` a partir de `clues_cdmx.csv`: mismo nombre, mismo municipio y coordenadas a menos de 500 m |
