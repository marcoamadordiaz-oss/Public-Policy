# Datos crudos (no incluidos en el repositorio)

Los datos originales pesan ~15 GB y contienen registros individuales, por lo que
no se suben. Para reconstruir todo desde cero, coloca los archivos así:

```
data/raw/
├── urgencias/   URGENCIAS_2012.csv … URGENCIAS_2026.txt   (un archivo por año)
├── rama/        2012PM25.xls … 2024PM25.xls
└── redmet/      meteorologia_2012.csv.gz … meteorologia_2024.csv.gz
```

## Urgencias — DGIS, Secretaría de Salud

* Fuente: Datos abiertos de la Dirección General de Información en Salud (DGIS),
  subsistema de urgencias. Archivos anuales `Urgencias_AAAA.zip` en
  `http://www.dgis.salud.gob.mx/descargas/datosabiertos/urgencias/`.
* Descomprime cada año y renombra el archivo de datos a `URGENCIAS_AAAA.<ext>`
  (se respeta la extensión original: `.csv`, `.CSV` o `.txt`).
* `R/00_diagnostico_formatos_urgencias.R` revisa separador, encabezado y columnas
  de cada archivo; `R/01_urgencias_extraer_armonizar.R` detecta el formato solo.

## RAMA y REDMET — SIMAT, Gobierno de la CDMX

* Fuente: Sistema de Monitoreo Atmosférico de la Ciudad de México,
  servidor de datos abiertos `http://datosabiertos.aire.cdmx.gob.mx:8080/opendata/`.
* `R/03_descargar_aire.R` descarga ambos. Si el servidor no responde, los mismos
  archivos están en http://www.aire.cdmx.gob.mx (sección Bases de datos).
* Al cierre del análisis (dic-2026) REDMET publicaba archivos anuales hasta 2024;
  por eso el modelo termina en 2024.

## Nota sobre 2022–2024

Los conteos incluidos en `data/procesado/` para 2022–2024 provienen de una
extracción previa de las mismas bases de la DGIS (filtrada a hospitales de la
CDMX y diagnósticos J00–J99). Para reconstruirlos con `01_` hay que descargar
`Urgencias_2022.zip`, `Urgencias_2023.zip` y `Urgencias_2024.zip` y renombrarlos
como se indica arriba.
